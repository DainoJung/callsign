import { afterAll, describe, expect, test } from "bun:test";
import { resolve } from "node:path";
import { makeApp } from "./helpers";

const SCRIPT = resolve(import.meta.dir, "../../hooks/callsign-hook.sh");
const t = makeApp();
const server = Bun.serve({ port: 0, hostname: "127.0.0.1", idleTimeout: 0, fetch: (req, srv) => t.app.handle(req, srv.requestIP(req)?.address ?? "") });
afterAll(() => server.stop(true));

function run(mode: string, payload: object, port = server.port, session: Record<string, string> = { CLAUDE_CODE_SESSION_ATTENDED: "1" }) {
  const env: Record<string, string | undefined> = { ...process.env, CALLSIGN_PORT: String(port), ORCA_TAB_ID: "tab-9", ...session };
  for (const k of ["CLAUDE_CODE_CHILD_SESSION", "CLAUDE_CODE_ENTRYPOINT", "CLAUDE_CODE_SESSION_ATTENDED", "ORCA_STRUCTURED_SESSION"]) if (!(k in session)) delete env[k];
  return Bun.spawn(["sh", SCRIPT, mode], {
    stdin: new TextEncoder().encode(JSON.stringify(payload)),
    stdout: "pipe",
    stderr: "pipe",
    env,
  });
}

describe("the hook script against the real daemon", () => {
  test("SessionStart prints the daemon's instruction for Claude Code while away", async () => {
    t.store.away = true;
    const p = run("event", { hook_event_name: "SessionStart", session_id: "h1", cwd: "/tmp/x" });
    const out = JSON.parse(await new Response(p.stdout).text());
    expect(await p.exited).toBe(0);
    expect(out.hookSpecificOutput.additionalContext).toContain("Voice:");
    expect(t.store.getSession("h1")!.orcaTab).toBe("tab-9");
  });

  test("stop mode waits, and a spoken reply wakes the session: stderr carries it, exit code 2", async () => {
    const stopPayload = { hook_event_name: "Stop", session_id: "h1", cwd: "/tmp/x", last_assistant_message: "Task: Coffee reel render\nVoice: Upload it?" };
    const e = run("event", stopPayload);
    expect((await new Response(e.stdout).text()).trim()).toBe("{}");
    const p = run("stop", stopPayload);
    for (let i = 0; i < 100 && !t.app.hasWaiter("h1"); i++) await Bun.sleep(20);
    expect(t.app.hasWaiter("h1")).toBe(true);
    const r = await t.api("POST", "/v1/reply", { sessionId: "h1", text: "yes, upload it" });
    expect((await r.json()).status).toBe("delivered");
    expect(await p.exited).toBe(2);
    expect((await new Response(p.stderr).text()).startsWith("The user replied by voice: yes, upload it\n")).toBe(true);
  });

  test("stop mode exits quietly when the session moves on", async () => {
    const p = run("stop", { hook_event_name: "Stop", session_id: "h2", last_assistant_message: "Voice: hi" });
    for (let i = 0; i < 100 && !t.app.hasWaiter("h2"); i++) await Bun.sleep(20);
    await t.hook({ hook_event_name: "UserPromptSubmit", session_id: "h2" });
    expect(await p.exited).toBe(0);
  });

  test("headless and child sessions don't wait (claude -p would hang waiting for the hook); Orca chats do", async () => {
    const payload = { hook_event_name: "Stop", session_id: "h4", last_assistant_message: "Voice: hi" };
    expect(await run("stop", payload, server.port, {}).exited).toBe(0);
    expect(await run("stop", payload, server.port, { CLAUDE_CODE_ENTRYPOINT: "orca", CLAUDE_CODE_CHILD_SESSION: "1" }).exited).toBe(0);
    expect(t.app.hasWaiter("h4")).toBe(false);
    const chat = run("stop", payload, server.port, { CLAUDE_CODE_ENTRYPOINT: "orca", CLAUDE_CODE_SESSION_ATTENDED: "0" });
    for (let i = 0; i < 100 && !t.app.hasWaiter("h4"); i++) await Bun.sleep(20);
    expect(t.app.hasWaiter("h4")).toBe(true);
    await t.hook({ hook_event_name: "SessionEnd", session_id: "h4" });
    expect(await chat.exited).toBe(0);
  });

  test("an Orca chat waits even though its hooks see the child-session flag (as they do on the Mac mini)", async () => {
    const payload = { hook_event_name: "Stop", session_id: "h5", last_assistant_message: "Voice: hi" };
    const chat = run("stop", payload, server.port, {
      ORCA_STRUCTURED_SESSION: "1", CLAUDE_CODE_ENTRYPOINT: "orca", CLAUDE_CODE_CHILD_SESSION: "1", CLAUDE_CODE_SESSION_ATTENDED: "0",
    });
    for (let i = 0; i < 100 && !t.app.hasWaiter("h5"); i++) await Bun.sleep(20);
    expect(t.app.hasWaiter("h5")).toBe(true);
    await t.hook({ hook_event_name: "SessionEnd", session_id: "h5" });
    expect(await chat.exited).toBe(0);
  });

  test("with the daemon down nothing breaks: {} and exit 0", async () => {
    const e = run("event", { hook_event_name: "SessionStart", session_id: "h3" }, 1);
    expect((await new Response(e.stdout).text()).trim()).toBe("{}");
    expect(await e.exited).toBe(0);
    const s = run("stop", { hook_event_name: "Stop", session_id: "h3" }, 1);
    expect(await s.exited).toBe(0);
  });
});
