/**
 * Phase 0, V1: sends one announcement to every registered iPhone, as if a task had finished.
 *   bun run push:test            English
 *   bun run push:test -- --ko    Korean
 */
import { join } from "node:path";
import { ApnsPusher } from "./apns";
import { callsignHome, loadConfig } from "./config";
import { Store } from "./store";

const home = callsignHome();
const config = loadConfig(home);
if (!config.apns) {
  console.error("APNs isn't configured in ~/.callsign/config.json. See SETUP.md.");
  process.exit(1);
}
const store = new Store(join(home, "callsign.db"));
const devices = store.devices();
if (!devices.length) {
  console.error("No iPhone registered yet. Open the Callsign app once with the daemon running.");
  process.exit(1);
}
const ko = process.argv.includes("--ko");
const pusher = new ApnsPusher(config.apns);
for (const token of devices) {
  const r = await pusher.send(token, {
    title: ko ? "커피 릴스 렌더" : "Coffee reel render",
    body: ko
      ? "시켜두신 커피 릴스 렌더 작업 끝났어요. 이제 올리는 것만 남았는데, 올려도 될까요?"
      : "The coffee reel render you asked for is done. Only the upload is left. Shall I upload it?",
    threadId: "callsign-push-test",
    data: { eventId: 0, sessionId: "callsign-push-test", kind: "question", task: ko ? "커피 릴스 렌더" : "Coffee reel render" },
  });
  console.log(token.slice(0, 8) + "…", r.ok ? "sent" : `failed ${r.status} ${r.reason ?? ""}`);
}
process.exit(0);
