/**
 * Copies the setup link for the iPhone app to the clipboard (Universal Clipboard carries it to the phone):
 *   callsign://setup?url=http://<this Mac's Tailscale name>:<port>&secret=<device secret>
 * The secret isn't printed.
 */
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
const link = `callsign://setup?url=${encodeURIComponent(url)}&secret=${encodeURIComponent(config.deviceSecret)}`;
const pb = Bun.spawn(["pbcopy"], { stdin: new TextEncoder().encode(link) });
await pb.exited;
console.log(`Setup link copied (daemon at ${url}). On the iPhone, open Callsign and tap Paste.`);
