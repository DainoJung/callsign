import { describe, expect, test } from "bun:test";
import { isTailnet, PUSH_TEST_SESSION } from "../src/app";
import { makeApp, TOKEN } from "./helpers";

const stop = (session: string, message: string, cwd = "/Users/dain/Desktop/omni") => ({
  hook_event_name: "Stop", session_id: session, cwd, last_assistant_message: message,
});

describe("hooks", () => {
  test("at the desk, sessions are recorded but their replies don't change", async () => {
    const { hook, store } = makeApp();
    const start = await (await hook({ hook_event_name: "SessionStart", session_id: "s1", cwd: "/x" })).json();
    expect(start).toEqual({});
    const prompt = await (await hook({ hook_event_name: "UserPromptSubmit", session_id: "s1", prompt: "hi" })).json();
    expect(prompt).toEqual({});
    const stopped = await (await hook(stop("s1", "Plain answer without voice lines."))).json();
    expect(stopped).toEqual({});
    expect(store.getSession("s1")).not.toBeNull();
  });

  test("away, SessionStart gives the session the voice-line instruction and records it", async () => {
    const { hook, store } = makeApp({ projects: { omni: "/Users/dain/Desktop/omni" } });
    store.away = true;
    const res = await hook({ hook_event_name: "SessionStart", session_id: "s1", cwd: "/Users/dain/Desktop/omni/apps" }, { "x-orca-tab": "tab1" });
    const out = await res.json();
    expect(out.hookSpecificOutput.hookEventName).toBe("SessionStart");
    expect(out.hookSpecificOutput.additionalContext).toContain("Voice:");
    const s = store.getSession("s1")!;
    expect(s.project).toBe("omni");
    expect(s.orcaTab).toBe("tab1");
  });

  test("a finished turn is announced with the task as the title, only when away", async () => {
    const { hook, store, pusher } = makeApp();
    store.addDevice(TOKEN);
    await hook(stop("s1", "Done.\nTask: Coffee reel render\nVoice: The coffee reel render is done. Shall I upload it?"));
    expect(pusher.sent).toHaveLength(0);
    expect(store.eventsSince(0)[0]!.pushStatus).toBe("skipped:at-desk");

    store.away = true;
    await hook(stop("s1", "Task: Coffee reel render\nVoice: Uploaded. The post is waiting in Omni."));
    expect(pusher.sent).toHaveLength(1);
    const { msg } = pusher.sent[0]!;
    expect(msg.title).toBe("Coffee reel render");
    expect(msg.body).toBe("Uploaded. The post is waiting in Omni.");
    expect(msg.threadId).toBe("s1");
    expect(store.eventsSince(0)[0]!.kind).toBe("turn");
  });

  test("away, a turn without voice lines is asked once for just the two lines, and nothing is announced yet", async () => {
    const { hook, store, pusher } = makeApp();
    store.addDevice(TOKEN);
    store.away = true;
    const out = await (await hook(stop("s1", "I fixed the bug and tests pass."))).json();
    expect(out.decision).toBe("block");
    expect(out.reason).toContain("Voice:");
    expect(pusher.sent).toHaveLength(0);
    // The second stop in a row (stop_hook_active) is never blocked: it falls back to the first sentences.
    const again = await (await hook({ ...stop("s1", "Still no lines."), stop_hook_active: true })).json();
    expect(again).toEqual({});
    expect(pusher.sent[0]!.msg.body).toBe("Still no lines.");
    // The session was asked for the lines, so it isn't given the full instruction again at its next prompt.
    const prompt = await (await hook({ hook_event_name: "UserPromptSubmit", session_id: "s1", prompt: "go on" })).json();
    expect(prompt).toEqual({});
  });

  test("away, the instruction is given once; back at the desk, the session is told once to drop the lines", async () => {
    const { hook, store } = makeApp();
    const prompt = (text: string) => hook({ hook_event_name: "UserPromptSubmit", session_id: "s1", prompt: text }).then((r) => r.json());
    await hook({ hook_event_name: "SessionStart", session_id: "s1", cwd: "/x" });
    store.away = true;
    expect((await prompt("one")).hookSpecificOutput.additionalContext).toContain("Voice:");
    expect(await prompt("two")).toEqual({});
    store.away = false;
    expect((await prompt("three")).hookSpecificOutput.additionalContext).toContain("Callsign is off");
    expect(await prompt("four")).toEqual({});
    // A session that never had the instruction hears nothing about it.
    expect(await (await hook({ hook_event_name: "UserPromptSubmit", session_id: "s2", prompt: "hi" })).json()).toEqual({});
  });

  test("a voice line ending in a question is a question; the task name sticks across turns", async () => {
    const { hook, store } = makeApp();
    await hook(stop("s1", "Task: Coffee reel render\nVoice: Done. Upload it?"));
    await hook(stop("s1", "Voice: Uploaded."));
    const [second, first] = store.eventsSince(0);
    expect(first!.kind).toBe("question");
    expect(second!.title).toBe("Coffee reel render");
  });

  test("a turn without voice lines falls back to its first sentences", async () => {
    const { hook, store } = makeApp();
    await hook(stop("s1", "I fixed the bug. Tests pass. Here are details nobody needs."));
    expect(store.eventsSince(0)[0]!.body).toBe("I fixed the bug. Tests pass.");
  });

  test("a permission prompt is announced as time-sensitive", async () => {
    const { hook, store, pusher } = makeApp();
    store.addDevice(TOKEN);
    store.away = true;
    await hook({ hook_event_name: "Notification", session_id: "s1", notification_type: "permission_prompt", message: "Claude needs your permission to use Bash" });
    expect(pusher.sent[0]!.msg.timeSensitive).toBe(true);
    expect(store.getSession("s1")!.state).toBe("needs_permission");
  });

  test("idle notifications are not announced twice", async () => {
    const { hook, store } = makeApp();
    await hook({ hook_event_name: "Notification", session_id: "s1", notification_type: "idle_prompt", message: "waiting" });
    expect(store.eventsSince(0)).toHaveLength(0);
  });

  test("hooks only answer on loopback", async () => {
    const { app } = makeApp();
    const res = await app.handle(new Request("http://x/hook/event", { method: "POST", body: "{}" }), "100.75.1.2");
    expect(res.status).toBe(403);
  });

  test("a dead device token is dropped", async () => {
    const { hook, store, pusher } = makeApp();
    store.addDevice(TOKEN);
    store.away = true;
    pusher.result = { ok: false, status: 410, reason: "Unregistered" };
    await hook(stop("s1", "Voice: Done."));
    expect(store.devices()).toHaveLength(0);
  });
});

describe("spoken replies", () => {
  test("a reply reaches the session that is waiting, prefixed so the agent knows it was spoken", async () => {
    const { hook, api, wait, store } = makeApp();
    await hook(stop("s1", "Task: Coffee reel render\nVoice: Done. Upload it?"));
    const waiting = wait("s1");
    await Bun.sleep(10);
    const r = await api("POST", "/v1/reply", { sessionId: "s1", text: "yes, upload it" });
    expect(await r.json()).toMatchObject({ status: "delivered" });
    const w = await waiting;
    expect(w.status).toBe(200);
    const text = await w.text();
    expect(text.startsWith("The user replied by voice: yes, upload it\n")).toBe(true);
    expect(text).toContain("Voice:");
    // It asked for the lines, so the next typed prompt at the desk says to drop them.
    expect(store.isVoiced("s1")).toBe(true);
  });

  test("a reply sent just before the session starts listening is picked up when it does", async () => {
    const { hook, api, wait } = makeApp({ replyWaitSeconds: 1 });
    await hook(stop("s1", "Voice: Upload it?"));
    const replying = api("POST", "/v1/reply", { sessionId: "s1", text: "yes" });
    await Bun.sleep(50);
    const w = await wait("s1");
    expect((await w.text()).startsWith("The user replied by voice: yes\n")).toBe(true);
    expect(await (await replying).json()).toMatchObject({ status: "delivered" });
  });

  test("a reply to the push test goes in the inbox, with no session behind it", async () => {
    const { api, store } = makeApp();
    const r = await api("POST", "/v1/reply", { sessionId: PUSH_TEST_SESSION, text: "yes upload it" });
    expect(await r.json()).toMatchObject({ status: "delivered" });
    expect(store.eventsSince(0).at(-1)?.body).toBe("↩︎ yes upload it");
  });

  test("an answer that names no task goes to the task read aloud last", async () => {
    const { hook, api, wait, store } = makeApp();
    store.addDevice(TOKEN);
    await api("PUT", "/v1/away", { away: true });
    await hook(stop("s1", "Task: Coffee reel render\nVoice: Done. Upload it?"));
    const waiting = wait("s1");
    await Bun.sleep(10);
    const r = await api("POST", "/v1/reply", { text: "yes, upload it" });
    expect(await r.json()).toEqual({ status: "delivered", task: "Coffee reel render" });
    expect((await (await waiting).text()).startsWith("The user replied by voice: yes, upload it\n")).toBe(true);
  });

  test("an answer with nothing read aloud yet says so", async () => {
    const { api } = makeApp();
    const r = await api("POST", "/v1/reply", { text: "yes" });
    expect(r.status).toBe(404);
    expect((await r.json()).error).toContain("Nothing has been read");
  });

  test("with nobody listening the reply is queued, then Dain hears it didn't get through", async () => {
    const { hook, api, store, pusher } = makeApp({}, { lostReplyAfterMs: 50 });
    store.addDevice(TOKEN);
    await hook(stop("s1", "Task: Coffee reel render\nVoice: Upload it?"));
    const r = await api("POST", "/v1/reply", { sessionId: "s1", text: "yes" });
    expect(await r.json()).toMatchObject({ status: "queued" });
    await Bun.sleep(120);
    const last = pusher.sent.at(-1)!.msg;
    expect(last.body).toContain("didn't get through");
    expect(last.body).toContain("Coffee reel render");
  });

  test("typing at the desk cancels a queued spoken reply and releases the waiter", async () => {
    const { hook, api, wait, store } = makeApp();
    await hook(stop("s1", "Voice: Upload it?"));
    const waiting = wait("s1");
    await Bun.sleep(10);
    await hook({ hook_event_name: "UserPromptSubmit", session_id: "s1", prompt: "no, wait" });
    expect((await waiting).status).toBe(410);
    await api("POST", "/v1/reply", { sessionId: "s1", text: "yes" });
    await hook({ hook_event_name: "UserPromptSubmit", session_id: "s1", prompt: "something else" });
    expect(store.takePendingReply("s1")).toBeNull();
  });

  test("a new turn's waiter replaces the old one, and the old one can't come back", async () => {
    const { wait } = makeApp();
    const old = wait("s1", 2, "turn-a");
    await Bun.sleep(10);
    const fresh = wait("s1", 0.1, "turn-b");
    expect((await old).status).toBe(410);
    expect((await fresh).status).toBe(204);
    expect((await wait("s1", 0.1, "turn-a")).status).toBe(410);
    expect((await wait("s1", 0.05, "turn-b")).status).toBe(204);
  });

  test("a waiter with nothing to deliver times out with 204 so the hook polls again", async () => {
    const { wait } = makeApp();
    expect((await wait("s1", 0.05)).status).toBe(204);
  });

  test("unknown task or empty text is refused", async () => {
    const { api, hook } = makeApp();
    expect((await api("POST", "/v1/reply", { sessionId: "nope", text: "x" })).status).toBe(404);
    await hook(stop("s1", "Voice: hi"));
    expect((await api("POST", "/v1/reply", { sessionId: "s1", text: "  " })).status).toBe(400);
  });
});

describe("new instructions", () => {
  test("starts a session in the project through Orca, says so, and names the task from Dain's words", async () => {
    const { api, launcher, hook, store } = makeApp({ projects: { omni: "/Users/dain/Desktop/omni" }, defaultProject: "omni" });
    const r = await api("POST", "/v1/instruct", { text: "render the coffee reel" });
    const body = await r.json();
    expect(r.status).toBe(200);
    expect(body.speech).toBe('Got it. Starting "Render the coffee reel" on the Mac mini.');
    expect(launcher.calls[0]).toEqual({ folder: "/Users/dain/Desktop/omni", prompt: "render the coffee reel" });
    await hook({ hook_event_name: "SessionStart", session_id: "new", cwd: "/Users/dain/Desktop/omni" });
    expect(store.getSession("new")!.task).toBe("Render the coffee reel");
  });

  test("a spoken instruction tells the agent it was transcribed, but the task name is the words alone", async () => {
    const { api, launcher } = makeApp({ projects: { omni: "/o" }, defaultProject: "omni" });
    const body = await (await api("POST", "/v1/instruct", { text: "say hello in French and tap", spoken: true })).json();
    expect(body.task).toBe("Say hello in French");
    expect(launcher.calls[0]!.prompt.startsWith("say hello in French and tap\n\n(It was spoken")).toBe(true);
    expect(launcher.calls[0]!.prompt).toContain("misheard");
  });

  test("Korean setting speaks Korean", async () => {
    const { api } = makeApp({ projects: { omni: "/o" }, defaultProject: "omni", language: "ko" });
    const body = await (await api("POST", "/v1/instruct", { text: "커피 릴스 렌더해줘" })).json();
    expect(body.speech).toContain("시작할게요");
  });

  test("no project known: a spoken explanation, nothing launched", async () => {
    const { api, launcher } = makeApp();
    const r = await api("POST", "/v1/instruct", { text: "do something" });
    expect(r.status).toBe(400);
    expect((await r.json()).speech).toContain("project");
    expect(launcher.calls).toHaveLength(0);
  });

  test("a slow launch answers at once and announces the result later", async () => {
    const { api, launcher, pusher, store } = makeApp({ projects: { omni: "/o" }, defaultProject: "omni" }, { launchSpeechMs: 20 });
    store.addDevice(TOKEN);
    launcher.delayMs = 80;
    const r = await api("POST", "/v1/instruct", { text: "render it" });
    expect(r.status).toBe(202);
    expect(pusher.sent).toHaveLength(0);
    await Bun.sleep(120);
    expect(pusher.sent[0]!.msg.body).toContain("Starting");
  });

  test("a failed launch is said plainly", async () => {
    const { api, launcher } = makeApp({ projects: { omni: "/o" }, defaultProject: "omni" });
    launcher.result = { ok: false, detail: "no worktree" };
    const r = await api("POST", "/v1/instruct", { text: "render it" });
    expect(r.status).toBe(502);
    expect((await r.json()).speech).toContain("couldn't start");
  });
});

describe("phone API", () => {
  test("needs the bearer token and the tailnet", async () => {
    const { api } = makeApp();
    expect((await api("GET", "/v1/health", undefined, "100.75.1.2", "Bearer wrong")).status).toBe(401);
    expect((await api("GET", "/v1/health", undefined, "203.0.113.5")).status).toBe(403);
    expect((await api("GET", "/v1/health")).status).toBe(200);
  });

  test("registers a device, toggles away, lists sessions and the inbox", async () => {
    const { api, hook, store } = makeApp();
    expect((await api("POST", "/v1/devices", { token: TOKEN })).status).toBe(200);
    expect((await api("POST", "/v1/devices", { token: "not-hex" })).status).toBe(400);
    expect(store.devices()).toEqual([TOKEN]);
    expect(await (await api("PUT", "/v1/away", { away: true })).json()).toEqual({ away: true });
    await hook(stop("s1", "Task: Coffee reel render\nVoice: Done."));
    const sessions = (await (await api("GET", "/v1/sessions")).json()).sessions;
    expect(sessions[0]).toMatchObject({ id: "s1", task: "Coffee reel render", state: "waiting", listening: false });
    const events = (await (await api("GET", "/v1/events?since=0")).json()).events;
    expect(events[0]).toMatchObject({ title: "Coffee reel render", body: "Done." });
  });

  test("tailnet ranges", () => {
    expect(isTailnet("100.75.102.31")).toBe(true);
    expect(isTailnet("::ffff:100.64.0.1")).toBe(true);
    expect(isTailnet("100.128.0.1")).toBe(false);
    expect(isTailnet("192.168.0.2")).toBe(false);
    expect(isTailnet("fd7a:115c:a1e0::1")).toBe(true);
  });
});
