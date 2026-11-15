/**
 * Phase 0, V1: sends one announcement to every registered iPhone, as if a task had finished.
 *   bun run push:test            English
 *   bun run push:test -- --ko    Korean
 *   bun run push:test -- --ts    as a Time Sensitive notification (Announce reads those even when it skips the rest)
 */
import { join } from "node:path";
import { ApnsPusher } from "./apns";
import { PUSH_TEST_SESSION } from "./app";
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
/** What to do about the APNs refusals a first setup runs into. */
const HINTS: Record<string, string> = {
  BadEnvironmentKeyInToken:
    "The push key is limited to the other APNs environment. Apps run from Xcode need Sandbox: make a key with " +
    "\"Sandbox & Production\" (SETUP.md §2) and point keyId/keyPath at it.",
  BadDeviceToken: 'The device token belongs to the other environment. Apps run from Xcode need "env": "sandbox".',
  InvalidProviderToken: "Apple doesn't accept the key: check keyId, teamId and the .p8 file in config.json.",
  DeviceTokenNotForTopic: "bundleId in config.json doesn't match the app's bundle id.",
  TopicDisallowed: "bundleId in config.json doesn't match the app's bundle id.",
};
const ko = process.argv.includes("--ko");
const timeSensitive = process.argv.includes("--ts");
const pusher = new ApnsPusher(config.apns);
for (const token of devices) {
  const r = await pusher.send(token, {
    title: ko ? "커피 릴스 렌더" : "Coffee reel render",
    body: ko
      ? "시켜두신 커피 릴스 렌더 작업 끝났어요. 이제 올리는 것만 남았는데, 올려도 될까요?"
      : "The coffee reel render you asked for is done. Only the upload is left. Shall I upload it?",
    threadId: PUSH_TEST_SESSION,
    timeSensitive,
    data: { eventId: 0, sessionId: PUSH_TEST_SESSION, kind: "question", task: ko ? "커피 릴스 렌더" : "Coffee reel render" },
  });
  console.log(token.slice(0, 8) + "…", r.ok ? "sent" : `failed ${r.status} ${r.reason ?? ""}`);
  if (!r.ok && r.reason && HINTS[r.reason]) console.log("  " + HINTS[r.reason]);
  if (r.ok) store.lastAnnounced = PUSH_TEST_SESSION;
}
process.exit(0);
