import { timingSafeEqual } from "node:crypto";
import { basename } from "node:path";
import type { Config } from "./config";
import type { Launcher } from "./orca";
import type { Pusher } from "./apns";
import { say } from "./messages";
import { Store, type Event, type Session } from "./store";
import { fallbackVoice, parseVoiceLines, taskNameFrom, voiceInstruction, voiceOffNote, voiceOnlyRequest } from "./voice";
import type { Language } from "./config";

export const REPLY_PREFIX = "The user replied by voice:";

/** The made-up task `bun run push:test` speaks as. */
export const PUSH_TEST_SESSION = "callsign-push-test";

/** What wakes the session: the spoken reply, and a reminder that the answer will be heard too. */
export function replyText(text: string, lang: Language): string {
  const how = lang === "ko" ? "Korean" : "English";
  return `${REPLY_PREFIX} ${text}\n(${SPOKEN_NOTE} The user is away and will hear your answer: end it with the Task: and Voice: lines, the Voice line in ${how}.)`;
}

/** Spoken words come through speech recognition: the agent should read past slips ("and tap" for "and stop"). */
export const SPOKEN_NOTE = "It was spoken and transcribed by speech recognition, so read past misheard words.";

type WaitOutcome = { kind: "reply"; text: string } | { kind: "superseded" } | { kind: "timeout" };

interface Waiter {
  resolve: (o: WaitOutcome) => void;
}

export interface Deps {
  config: Config;
  store: Store;
  pusher: Pusher;
  launcher: Launcher;
  /** Overridable for tests. */
  timers?: { lostReplyAfterMs?: number; launchSpeechMs?: number };
}

/**
 * The daemon. Hooks from Claude Code sessions come in on loopback (/hook/*); the iPhone comes in over the tailnet
 * with its bearer token (/v1/*).
 */
export class Callsign {
  private waiters = new Map<string, Set<Waiter>>();
  private replyArrived = new Map<string, Set<() => void>>();
  private seenTurns = new Map<string, Set<string>>();
  private currentTurn = new Map<string, string>();

  constructor(private d: Deps) {}

  private get lang() {
    return this.d.config.language;
  }

  async handle(req: Request, ip: string): Promise<Response> {
    const url = new URL(req.url);
    try {
      if (url.pathname.startsWith("/hook/")) {
        if (!isLoopback(ip)) return json({ error: "loopback only" }, 403);
        if (url.pathname === "/hook/event" && req.method === "POST") return json(await this.onHook(req));
        if (url.pathname === "/hook/wait" && req.method === "GET") return this.onWait(url);
        return json({ error: "not found" }, 404);
      }
      if (url.pathname.startsWith("/v1/")) {
        if (!isLoopback(ip) && !isTailnet(ip)) return json({ error: "tailnet only" }, 403);
        if (!this.authorized(req)) return json({ error: "unauthorized" }, 401);
        return await this.onApi(req, url);
      }
      return json({ error: "not found" }, 404);
    } catch (err) {
      console.error("[callsign]", err);
      return json({ error: "internal" }, 500);
    }
  }

  private authorized(req: Request): boolean {
    const got = Buffer.from((req.headers.get("authorization") ?? "").replace(/^Bearer\s+/i, ""));
    const want = Buffer.from(this.d.config.deviceSecret);
    return got.length === want.length && timingSafeEqual(got, want);
  }

  // ── Hooks ───────────────────────────────────────────────────────────────────

  /** One Claude Code hook event. Returns what the hook script prints back to Claude Code. */
  async onHook(req: Request): Promise<Record<string, unknown>> {
    const p = (await req.json()) as Record<string, any>;
    const sessionId = String(p.session_id ?? "");
    if (!sessionId) return {};
    const orca = { orcaPane: req.headers.get("x-orca-pane") || undefined, orcaTab: req.headers.get("x-orca-tab") || undefined };
    const cwd = typeof p.cwd === "string" ? p.cwd : undefined;
    const store = this.d.store;

    switch (p.hook_event_name) {
      case "SessionStart": {
        const seed = cwd ? store.takeSeed(cwd) : null;
        const prev = store.getSession(sessionId);
        store.upsertSession(sessionId, {
          cwd, project: cwd ? this.projectOf(cwd) : undefined, ...orca, state: "working",
          task: seed ?? prev?.task ?? undefined,
        });
        // At the desk nothing changes in the session's replies; the voice lines are asked for only while away.
        // A start after compaction or a resume gets the instruction again (the summary may have dropped it).
        return this.voiceContext("SessionStart", sessionId, true);
      }
      case "UserPromptSubmit": {
        // Typed at the desk: the session is busy again, so a spoken answer to its old question no longer applies.
        store.upsertSession(sessionId, { cwd, ...orca, state: "working" });
        store.cancelPendingReplies(sessionId);
        this.endWaiters(sessionId);
        return this.voiceContext("UserPromptSubmit", sessionId, false);
      }
      case "Stop": {
        const message = String(p.last_assistant_message ?? "");
        const lines = parseVoiceLines(message);
        // Away, and the turn has no voice line (the session started at the desk, before the instruction applied):
        // ask for just the two lines, once. That costs one tiny extra turn, only while away.
        if (store.away && !lines.voice && !p.stop_hook_active && message.trim()) {
          store.setVoiced(sessionId, true);
          return { decision: "block", reason: voiceOnlyRequest(this.lang) };
        }
        const prev = store.getSession(sessionId);
        const session = store.upsertSession(sessionId, {
          cwd, project: prev?.project ?? (cwd ? this.projectOf(cwd) : undefined), ...orca,
          task: lines.task ?? prev?.task ?? undefined,
          lastVoice: lines.voice ?? undefined,
          state: "waiting",
        });
        const body = lines.voice ?? fallbackVoice(message);
        if (!body) return {};
        const kind = /[?？]\s*$/.test(body) ? "question" : "turn";
        await this.announce(session, kind, body);
        return {};
      }
      case "StopFailure": {
        const session = store.upsertSession(sessionId, { cwd, ...orca, state: "waiting" });
        await this.announce(session, "failed", say.failed(this.lang));
        return {};
      }
      case "Notification": {
        const type = String(p.notification_type ?? "");
        if (type === "permission_prompt" || type === "agent_needs_input" || type === "elicitation_dialog") {
          const session = store.upsertSession(sessionId, { cwd, ...orca, state: "needs_permission" });
          await this.announce(session, "permission", say.permission(this.lang, String(p.message ?? "").slice(0, 160)));
        }
        return {};
      }
      case "SessionEnd": {
        store.upsertSession(sessionId, { state: "ended" });
        store.cancelPendingReplies(sessionId);
        this.endWaiters(sessionId);
        return {};
      }
      default:
        return {};
    }
  }

  /**
   * Long poll from a session's Stop hook (run with asyncRewake, so the session itself isn't blocked).
   * 200 + text: a spoken reply arrived; the hook wakes the session with it. 204: nothing yet, poll again.
   * 410: this waiter is no longer needed (the session moved on); the hook exits quietly.
   */
  private async onWait(url: URL): Promise<Response> {
    const sessionId = url.searchParams.get("session") ?? "";
    const turn = url.searchParams.get("turn") ?? "";
    const timeoutMs = Math.min(Number(url.searchParams.get("timeout") ?? 300), 600) * 1000;
    if (!sessionId) return json({ error: "session required" }, 400);

    // Each Stop hook process has its own turn id. The first time a turn id is seen it's the newest turn, and it
    // replaces the waiters of older turns; an older turn coming back to poll again is told to leave.
    if (turn) {
      const seen = this.seenTurns.get(sessionId) ?? new Set<string>();
      if (!seen.has(turn)) {
        seen.add(turn);
        this.seenTurns.set(sessionId, seen);
        this.currentTurn.set(sessionId, turn);
        this.endWaiters(sessionId);
      } else if (this.currentTurn.get(sessionId) !== turn) {
        return new Response(null, { status: 410 });
      }
    }

    const pending = this.d.store.takePendingReply(sessionId);
    if (pending) {
      this.d.store.setVoiced(sessionId, true);
      return new Response(replyText(pending.text, this.lang), { status: 200 });
    }

    const outcome = await new Promise<WaitOutcome>((resolve) => {
      const w: Waiter = { resolve };
      const set = this.waiters.get(sessionId) ?? new Set();
      set.add(w);
      this.waiters.set(sessionId, set);
      const t = setTimeout(() => finish({ kind: "timeout" }), timeoutMs);
      function finish(o: WaitOutcome) {
        clearTimeout(t);
        set.delete(w);
        resolve(o);
      }
      w.resolve = finish;
      this.notify(this.replyArrived, sessionId);
    });
    if (outcome.kind === "reply") {
      this.d.store.setVoiced(sessionId, true);
      return new Response(replyText(outcome.text, this.lang), { status: 200 });
    }
    if (outcome.kind === "superseded") return new Response(null, { status: 410 });
    return new Response(null, { status: 204 });
  }

  /**
   * The voice lines cost tokens in every reply, so a session carries the instruction only while away: it is given
   * once (not at every prompt), and a session that has it is told once to stop when away is turned off.
   */
  private voiceContext(event: string, sessionId: string, fresh: boolean): Record<string, unknown> {
    const store = this.d.store;
    const voiced = store.isVoiced(sessionId);
    let text: string | null = null;
    if (store.away && (fresh || !voiced)) text = voiceInstruction(this.lang);
    else if (!store.away && voiced) text = voiceOffNote();
    if (!text) return {};
    store.setVoiced(sessionId, store.away);
    return { hookSpecificOutput: { hookEventName: event, additionalContext: text } };
  }

  private endWaiters(sessionId: string): void {
    for (const w of [...(this.waiters.get(sessionId) ?? [])]) w.resolve({ kind: "superseded" });
  }

  hasWaiter(sessionId: string): boolean {
    return (this.waiters.get(sessionId)?.size ?? 0) > 0;
  }

  /** Hands a pending reply to a waiting session, if one is listening. */
  private tryDeliver(sessionId: string): boolean {
    const set = this.waiters.get(sessionId);
    if (!set?.size) return false;
    const reply = this.d.store.takePendingReply(sessionId);
    if (!reply) return false;
    const newest = [...set].at(-1)!;
    newest.resolve({ kind: "reply", text: reply.text });
    return true;
  }

  private notify(map: Map<string, Set<() => void>>, key: string) {
    for (const fn of [...(map.get(key) ?? [])]) fn();
  }

  // ── Announcements ──────────────────────────────────────────────────────────

  private titleOf(s: Session): string {
    return s.task ?? say.untitled(this.lang, s.project);
  }

  /** Writes the event (the inbox) and, when it should be heard, pushes it to the phone. */
  async announce(session: Session | null, kind: Event["kind"], body: string, title?: string): Promise<Event> {
    const store = this.d.store;
    const event = store.addEvent({
      sessionId: session?.id ?? null, kind, title: title ?? (session ? this.titleOf(session) : "Callsign"), body,
    });
    // Agent events are spoken only when the user is away; answers to what the user just did from the phone always are.
    const fromPhone = kind === "ack" || kind === "notice";
    if (!store.away && !fromPhone) {
      store.setPushStatus(event.id, "skipped:at-desk");
      return event;
    }
    const devices = store.devices();
    if (!devices.length) {
      store.setPushStatus(event.id, "skipped:no-device");
      return event;
    }
    const results = await Promise.all(
      devices.map(async (token) => {
        const r = await this.d.pusher.send(token, {
          title: event.title,
          body,
          threadId: session?.id,
          timeSensitive: kind === "failed" || kind === "permission",
          data: { eventId: event.id, sessionId: session?.id ?? null, kind, task: event.title },
        });
        if (r.status === 410 || r.reason === "BadDeviceToken" || r.reason === "Unregistered") store.removeDevice(token);
        return r;
      }),
    );
    store.setPushStatus(event.id, results.map((r) => (r.ok ? "sent" : `failed:${r.status}:${r.reason ?? ""}`)).join(","));
    if (session && !fromPhone && results.some((r) => r.ok)) store.lastAnnounced = session.id;
    return event;
  }

  // ── Phone API ──────────────────────────────────────────────────────────────

  private async onApi(req: Request, url: URL): Promise<Response> {
    const store = this.d.store;
    const route = `${req.method} ${url.pathname}`;
    switch (route) {
      case "GET /v1/health":
        return json({ ok: true, away: store.away, language: this.lang, devices: store.devices().length });
      case "POST /v1/devices": {
        const { token } = (await req.json()) as { token?: string };
        if (!token || !/^[0-9a-f]{32,200}$/i.test(token)) return json({ error: "bad token" }, 400);
        store.addDevice(token.toLowerCase());
        return json({ ok: true });
      }
      case "GET /v1/away":
        return json({ away: store.away });
      case "PUT /v1/away": {
        const { away } = (await req.json()) as { away?: boolean };
        store.away = !!away;
        return json({ away: store.away });
      }
      case "GET /v1/events":
        return json({ events: store.eventsSince(Number(url.searchParams.get("since") ?? 0), Number(url.searchParams.get("limit") ?? 100)) });
      case "GET /v1/sessions":
        return json({
          sessions: store.liveSessions().map((s) => ({
            id: s.id, task: this.titleOf(s), project: s.project, state: s.state, lastVoice: s.lastVoice,
            createdAt: s.createdAt, updatedAt: s.updatedAt, listening: this.hasWaiter(s.id),
          })),
        });
      case "GET /v1/projects":
        return json({ projects: Object.keys(this.d.config.projects), defaultProject: this.d.config.defaultProject ?? null });
      case "POST /v1/reply":
        return this.onReply(req);
      case "POST /v1/instruct":
        return this.onInstruct(req);
      default:
        return json({ error: "not found" }, 404);
    }
  }

  /**
   * A spoken reply ("Reply: yes, upload it") to one task. Delivered at once if its session is listening; otherwise it
   * waits a little (the session may be finishing its turn), then stays queued for ten minutes before the user is told it
   * didn't get through.
   */
  private async onReply(req: Request): Promise<Response> {
    const body = (await req.json()) as { sessionId?: string; text?: string };
    const store = this.d.store;
    // No task named ("Siri, answer Callsign"): the answer goes to the task that was read aloud last.
    const sessionId = body.sessionId ?? store.lastAnnounced ?? undefined;
    const text = body.text;
    console.log(`[callsign] reply for ${sessionId ?? "?"}: ${text ?? ""}`);
    if (!sessionId) return json({ error: "Nothing has been read to you yet, so there's nothing to answer." }, 404);
    // `bun run push:test` speaks as a task no session stands behind: its reply only goes in the inbox (Phase 0, V2).
    if (sessionId === PUSH_TEST_SESSION && text?.trim()) {
      store.addEvent({ sessionId: null, kind: "notice", title: "Push test", body: `↩︎ ${text.trim()}` });
      return json({ status: "delivered", task: "Coffee reel render" });
    }
    const session = store.getSession(sessionId);
    if (!session) return json({ error: "unknown task" }, 404);
    if (!text?.trim()) return json({ error: "empty reply" }, 400);
    const task = this.titleOf(session);

    const reply = store.addReply(session.id, text.trim());
    store.addEvent({ sessionId: session.id, kind: "notice", title: task, body: `↩︎ ${reply.text}` });
    if (this.tryDeliver(session.id)) return json({ status: "delivered", task });

    const waitMs = this.d.config.replyWaitSeconds * 1000;
    const delivered = await new Promise<boolean>((resolve) => {
      const set = this.replyArrived.get(session.id) ?? new Set();
      const check = () => {
        if (this.tryDeliver(session.id) || store.replyState(reply.id) !== "pending") done();
      };
      const t = setTimeout(done, waitMs);
      function done() {
        clearTimeout(t);
        set.delete(check);
        resolve(store.replyState(reply.id) === "delivered");
      }
      set.add(check);
      this.replyArrived.set(session.id, set);
    });
    if (delivered) return json({ status: "delivered", task });

    setTimeout(() => {
      if (store.replyState(reply.id) === "pending") {
        store.cancelPendingReplies(session.id);
        void this.announce(session, "notice", say.replyLost(this.lang, this.titleOf(session)));
      }
    }, this.d.timers?.lostReplyAfterMs ?? 10 * 60_000);
    return json({ status: "queued", task });
  }

  /** A new instruction by voice: starts a session in the project through Orca and says it started. */
  private async onInstruct(req: Request): Promise<Response> {
    const { text, project, spoken } = (await req.json()) as { text?: string; project?: string; spoken?: boolean };
    if (!text?.trim()) return json({ error: "empty instruction" }, 400);
    const name = project ? this.matchProject(project) : this.d.config.defaultProject;
    const folder = name ? this.d.config.projects[name] : undefined;
    if (!folder) return json({ status: "no-project", speech: say.noProject(this.lang) }, 400);

    const task = taskNameFrom(text);
    this.d.store.seedTask(folder, task);
    // The task name comes from the words alone; the agent also hears that they were spoken.
    const prompt = spoken ? `${text.trim()}\n\n(${SPOKEN_NOTE})` : text.trim();
    const launching = this.d.launcher.launch(folder, prompt);
    const quick = await Promise.race([
      launching,
      new Promise<null>((r) => setTimeout(() => r(null), this.d.timers?.launchSpeechMs ?? 8000)),
    ]);
    if (quick) {
      const speech = quick.ok ? say.ack(this.lang, task) : say.launchFailed(this.lang, task);
      this.d.store.addEvent({ sessionId: null, kind: quick.ok ? "ack" : "notice", title: task, body: speech });
      return json({ status: quick.ok ? "started" : "failed", task, speech, detail: quick.detail }, quick.ok ? 200 : 502);
    }
    // Slow launch: Siri answers now, and the AirPods hear how it went once Orca replies.
    void launching.then((r) =>
      this.announce(null, r.ok ? "ack" : "notice", r.ok ? say.ack(this.lang, task) : say.launchFailed(this.lang, task), task),
    );
    return json({ status: "starting", task, speech: say.ack(this.lang, task) }, 202);
  }

  private projectOf(cwd: string): string {
    for (const [name, path] of Object.entries(this.d.config.projects)) {
      if (cwd === path || cwd.startsWith(path.endsWith("/") ? path : path + "/")) return name;
    }
    return basename(cwd);
  }

  private matchProject(spoken: string): string | undefined {
    const s = spoken.trim().toLowerCase();
    return Object.keys(this.d.config.projects).find((n) => n.toLowerCase() === s);
  }
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });
}

export function isLoopback(ip: string): boolean {
  return ip === "127.0.0.1" || ip === "::1" || ip === "::ffff:127.0.0.1";
}

/** Tailscale's ranges: 100.64.0.0/10 and fd7a:115c:a1e0::/48. */
export function isTailnet(ip: string): boolean {
  const v4 = ip.replace(/^::ffff:/, "");
  const m = /^100\.(\d+)\.\d+\.\d+$/.exec(v4);
  if (m) {
    const b = Number(m[1]);
    return b >= 64 && b <= 127;
  }
  return ip.toLowerCase().startsWith("fd7a:115c:a1e0:");
}
