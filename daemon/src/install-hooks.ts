/**
 * Adds Callsign's hooks to ~/.claude/settings.json (or removes them with --uninstall), keeping every other hook,
 * and leaves a backup next to it. Every Claude Code session started afterwards reports to the daemon.
 */
import { chmodSync, copyFileSync, existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join, resolve } from "node:path";
import { callsignHome } from "./config";

const MARK = "callsign-hook.sh";

export function withCallsignHooks(settings: any, hookPath: string, install: boolean): any {
  const out = structuredClone(settings ?? {});
  out.hooks ??= {};
  const ours = (mode: string, extra: object = {}) => ({ type: "command", command: `${hookPath} ${mode}`, ...extra });
  const wanted: Record<string, object[]> = {
    SessionStart: [ours("event", { timeout: 10 })],
    UserPromptSubmit: [ours("event", { timeout: 10 })],
    // The first reports the turn (and, while away, may ask for the voice lines); the second waits for a spoken reply.
    Stop: [ours("event", { timeout: 10 }), ours("stop", { asyncRewake: true })],
    StopFailure: [ours("event", { timeout: 10 })],
    Notification: [ours("event", { timeout: 10 })],
    SessionEnd: [ours("event", { timeout: 5 })],
  };
  for (const event of Object.keys(wanted)) {
    const groups: any[] = (out.hooks[event] ?? [])
      .map((g: any) => ({ ...g, hooks: (g.hooks ?? []).filter((h: any) => !String(h.command ?? "").includes(MARK)) }))
      .filter((g: any) => g.hooks.length > 0);
    if (install) groups.push({ hooks: wanted[event] });
    if (groups.length) out.hooks[event] = groups;
    else delete out.hooks[event];
  }
  return out;
}

if (import.meta.main) {
  const install = !process.argv.includes("--uninstall");
  const path = process.env.CLAUDE_SETTINGS ?? join(homedir(), ".claude", "settings.json");
  // A copy outside ~/Desktop, so sessions run from anywhere can read it.
  const hookPath = join(callsignHome(), "bin", "callsign-hook.sh");
  mkdirSync(join(callsignHome(), "bin"), { recursive: true });
  copyFileSync(resolve(import.meta.dir, "../../hooks/callsign-hook.sh"), hookPath);
  chmodSync(hookPath, 0o755);
  const current = existsSync(path) ? JSON.parse(readFileSync(path, "utf8")) : {};
  if (existsSync(path)) copyFileSync(path, `${path}.callsign-backup`);
  writeFileSync(path, JSON.stringify(withCallsignHooks(current, hookPath, install), null, 2) + "\n");
  console.log(`${install ? "Installed" : "Removed"} Callsign hooks in ${path} (backup: ${path}.callsign-backup).`);
  if (install) console.log("Sessions started from now on report to Callsign; restart running ones to include them.");
}
