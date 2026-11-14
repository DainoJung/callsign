import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import type { PushMessage, PushResult, Pusher } from "../src/apns";
import { Callsign, type Deps } from "../src/app";
import { defaultConfig, type Config } from "../src/config";
import type { Launcher } from "../src/orca";
import { Store } from "../src/store";

export class FakePusher implements Pusher {
  sent: { token: string; msg: PushMessage }[] = [];
  result: PushResult = { ok: true, status: 200 };
  async send(token: string, msg: PushMessage) {
    this.sent.push({ token, msg });
    return this.result;
  }
}

export class FakeLauncher implements Launcher {
  calls: { folder: string; prompt: string }[] = [];
  result = { ok: true, detail: "terminal" };
  delayMs = 0;
  async launch(folder: string, prompt: string) {
    this.calls.push({ folder, prompt });
    if (this.delayMs) await Bun.sleep(this.delayMs);
    return this.result;
  }
}

export const TOKEN = "a".repeat(64);

export function makeApp(over: Partial<Config> = {}, timers?: Deps["timers"]) {
  const dir = mkdtempSync(join(tmpdir(), "callsign-test-"));
  const config: Config = { ...defaultConfig(), deviceSecret: "secret", replyWaitSeconds: 0.2, ...over };
  const store = new Store(join(dir, "db.sqlite"));
  const pusher = new FakePusher();
  const launcher = new FakeLauncher();
  const app = new Callsign({ config, store, pusher, launcher, timers });
  const hook = (payload: object, headers: Record<string, string> = {}) =>
    app.handle(new Request("http://x/hook/event", { method: "POST", body: JSON.stringify(payload), headers }), "127.0.0.1");
  const api = (method: string, path: string, body?: object, ip = "100.75.1.2", auth = "Bearer secret") =>
    app.handle(
      new Request(`http://x${path}`, {
        method,
        body: body ? JSON.stringify(body) : undefined,
        headers: { authorization: auth, "content-type": "application/json" },
      }),
      ip,
    );
  const wait = (session: string, timeout = 2, turn = "") =>
    app.handle(new Request(`http://x/hook/wait?session=${session}&timeout=${timeout}&turn=${turn}`), "127.0.0.1");
  return { app, store, pusher, launcher, config, hook, api, wait, dir };
}
