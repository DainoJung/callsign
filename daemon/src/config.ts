import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { randomBytes } from "node:crypto";

export type Language = "en" | "ko";

export interface ApnsConfig {
  teamId: string;
  keyId: string;
  /** Path to the AuthKey_XXXX.p8 file. Never committed. */
  keyPath: string;
  bundleId: string;
  /** "sandbox" for builds run from Xcode, "production" for TestFlight/App Store. */
  env: "sandbox" | "production";
}

export interface Config {
  port: number;
  /** Bearer token the iPhone sends. Generated on first run. */
  deviceSecret: string;
  language: Language;
  /** Project name → folder, for "start a new session in <project>". */
  projects: Record<string, string>;
  defaultProject?: string;
  /** Seconds a reply waits for its session before the phone is told it wasn't delivered. */
  replyWaitSeconds: number;
  apns?: ApnsConfig;
}

export function callsignHome(): string {
  return process.env.CALLSIGN_HOME ?? join(homedir(), ".callsign");
}

export function defaultConfig(): Config {
  return {
    port: 7717,
    deviceSecret: randomBytes(24).toString("base64url"),
    language: "en",
    projects: {},
    replyWaitSeconds: 20,
  };
}

/** Reads ~/.callsign/config.json, creating it (with a fresh device secret) on first run. */
export function loadConfig(home = callsignHome()): Config {
  const path = join(home, "config.json");
  if (!existsSync(path)) {
    mkdirSync(home, { recursive: true, mode: 0o700 });
    const fresh = defaultConfig();
    writeFileSync(path, JSON.stringify(fresh, null, 2) + "\n", { mode: 0o600 });
    return fresh;
  }
  const raw = JSON.parse(readFileSync(path, "utf8"));
  return { ...defaultConfig(), ...raw };
}
