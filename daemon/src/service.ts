/**
 * Runs the daemon as a launchd agent, so it starts with the Mac and restarts if it stops.
 * The daemon is bundled into ~/.callsign/daemon.js first: a launchd agent can't read ~/Desktop (macOS privacy), and
 * a bundle keeps the running daemon apart from edits in the repo. Run it again after changing the daemon.
 *   bun run service:install     bun run service:uninstall
 */
import { existsSync, mkdirSync, rmSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { callsignHome } from "./config";

const LABEL = "dev.callsign.daemon";
const plistPath = join(homedir(), "Library", "LaunchAgents", `${LABEL}.plist`);
const uid = process.getuid?.() ?? 501;

export function plist(bun: string, main: string, logDir: string, path: string): string {
  const esc = (s: string) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;");
  return `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>${LABEL}</string>
  <key>ProgramArguments</key><array><string>${esc(bun)}</string><string>${esc(main)}</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>EnvironmentVariables</key><dict><key>PATH</key><string>${esc(path)}</string></dict>
  <key>StandardOutPath</key><string>${esc(join(logDir, "daemon.log"))}</string>
  <key>StandardErrorPath</key><string>${esc(join(logDir, "daemon.log"))}</string>
</dict>
</plist>
`;
}

if (import.meta.main) {
  await Bun.spawn(["launchctl", "bootout", `gui/${uid}/${LABEL}`], { stderr: "ignore" }).exited;
  if (process.argv.includes("--uninstall")) {
    rmSync(plistPath, { force: true });
    console.log("Callsign daemon stopped and removed from launchd.");
  } else {
    const out = join(callsignHome(), "daemon.js");
    mkdirSync(callsignHome(), { recursive: true });
    const built = await Bun.build({ entrypoints: [resolve(import.meta.dir, "main.ts")], target: "bun" });
    if (!built.success) throw new Error(built.logs.join("\n"));
    writeFileSync(out, await built.outputs[0]!.text());
    const bun = existsSync("/opt/homebrew/bin/bun") ? "/opt/homebrew/bin/bun" : process.execPath;
    const path = ["/Applications/Orca.app/Contents/Resources/bin", dirname(process.execPath), "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"].join(":");
    mkdirSync(dirname(plistPath), { recursive: true });
    writeFileSync(plistPath, plist(bun, out, callsignHome(), path));
    const code = await Bun.spawn(["launchctl", "bootstrap", `gui/${uid}`, plistPath]).exited;
    console.log(code === 0 ? `Callsign daemon running (logs: ${join(callsignHome(), "daemon.log")}).` : "launchctl couldn't start it; see above.");
  }
}
