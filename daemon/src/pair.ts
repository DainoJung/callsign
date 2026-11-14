/**
 * Shows the setup link for the iPhone app as a QR code (scan it with the iPhone camera) and also copies it to the
 * clipboard (Universal Clipboard can carry it to the phone, but only when this Mac is near the phone and signed in
 * to the same Apple ID; over Screen Sharing or SSH it doesn't reach the phone):
 *   callsign://setup?host=<this Mac's Tailscale name>&port=<port>&secret=<device secret>
 * No http:// URL inside it: iOS pulled the nested URL out of the old ?url= form and pasted only that.
 * The secret isn't printed as text, only inside the QR code.
 */
import { renderUnicodeCompact } from "uqr";
import { loadConfig } from "./config";

const TAILSCALE = "/Applications/Tailscale.app/Contents/MacOS/Tailscale";

async function tailnetHost(): Promise<string> {
  try {
    const proc = Bun.spawn([TAILSCALE, "status", "--json"], { stdout: "pipe", stderr: "ignore" });
    const status = JSON.parse(await new Response(proc.stdout).text());
    const dns = String(status.Self?.DNSName ?? "").replace(/\.$/, "");
    if (dns) return dns;
    const ip = (status.Self?.TailscaleIPs ?? []).find((a: string) => a.startsWith("100."));
    if (ip) return ip;
  } catch {}
  throw new Error("Couldn't read this Mac's Tailscale address. Is Tailscale running?");
}

const config = loadConfig();
const host = await tailnetHost();
const url = `http://${host}:${config.port}`;
const link = `callsign://setup?host=${encodeURIComponent(host)}&port=${config.port}&secret=${encodeURIComponent(config.deviceSecret)}`;
const pb = Bun.spawn(["pbcopy"], { stdin: new TextEncoder().encode(link) });
await pb.exited;
// uqr draws the light modules as block glyphs; force white glyphs on black so it scans in light and dark terminals.
const qr = renderUnicodeCompact(link, { border: 2 })
  .split("\n")
  .map((row) => `\x1b[97;40m${row}\x1b[0m`)
  .join("\n");
console.log(qr);
console.log(`Daemon at ${url}.`);
console.log("On the iPhone: point the Camera at the code and tap the Callsign link that appears.");
console.log("(The link is also on this Mac's clipboard; if it reached the phone, Paste in Callsign works too.)");
