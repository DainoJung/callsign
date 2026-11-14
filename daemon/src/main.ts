import { join } from "node:path";
import { ApnsPusher, NoPusher, type Pusher } from "./apns";
import { Callsign } from "./app";
import { callsignHome, loadConfig } from "./config";
import { OrcaLauncher } from "./orca";
import { Store } from "./store";

const home = callsignHome();
const config = loadConfig(home);
const store = new Store(join(home, "callsign.db"));

let pusher: Pusher = new NoPusher();
if (config.apns) {
  try {
    pusher = new ApnsPusher(config.apns);
  } catch (err) {
    console.error(`[callsign] APNs key couldn't be read (${config.apns.keyPath}); events go to the inbox only.`, err);
  }
} else {
  console.warn("[callsign] APNs isn't configured yet; events go to the inbox only. See SETUP.md.");
}

const app = new Callsign({ config, store, pusher, launcher: new OrcaLauncher() });

const server = Bun.serve({
  port: config.port,
  hostname: "0.0.0.0",
  idleTimeout: 0, // long polls from waiting sessions
  fetch: (req, srv) => app.handle(req, srv.requestIP(req)?.address ?? ""),
});

console.log(`[callsign] listening on :${server.port} (hooks on loopback, the phone over the tailnet), away=${store.away}`);
