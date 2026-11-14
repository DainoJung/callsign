import { expect, test } from "bun:test";
import { generateKeyPairSync, verify } from "node:crypto";
import { mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { ApnsPusher, apnsPayload } from "../src/apns";

test("payload: mutable for the extension, time-sensitive for failures, thread per task", () => {
  const p = apnsPayload({ title: "Coffee reel render", body: "Done. Upload it?", threadId: "s1", timeSensitive: true, data: { sessionId: "s1" } }) as any;
  expect(p.aps["mutable-content"]).toBe(1);
  expect(p.aps["interruption-level"]).toBe("time-sensitive");
  expect(p.aps["thread-id"]).toBe("s1");
  expect(p.aps.alert).toEqual({ title: "Coffee reel render", body: "Done. Upload it?" });
  expect(p.callsign).toEqual({ sessionId: "s1" });
});

test("provider token is an ES256 JWT Apple can verify, reused within the hour", () => {
  const { privateKey, publicKey } = generateKeyPairSync("ec", { namedCurve: "prime256v1" });
  const dir = mkdtempSync(join(tmpdir(), "apns-"));
  const keyPath = join(dir, "AuthKey_TEST.p8");
  writeFileSync(keyPath, privateKey.export({ type: "pkcs8", format: "pem" }));
  const pusher = new ApnsPusher({ teamId: "TEAM123456", keyId: "KEY1234567", keyPath, bundleId: "x.callsign", env: "sandbox" }) as any;
  const jwt: string = pusher.token(1_800_000_000_000);
  const [h, c, s] = jwt.split(".");
  expect(JSON.parse(Buffer.from(h!, "base64url").toString())).toEqual({ alg: "ES256", kid: "KEY1234567" });
  expect(JSON.parse(Buffer.from(c!, "base64url").toString())).toEqual({ iss: "TEAM123456", iat: 1_800_000_000 });
  expect(verify("sha256", Buffer.from(`${h}.${c}`), { key: publicKey, dsaEncoding: "ieee-p1363" }, Buffer.from(s!, "base64url"))).toBe(true);
  expect(pusher.token(1_800_000_000_000 + 10 * 60_000)).toBe(jwt);
  expect(pusher.token(1_800_000_000_000 + 50 * 60_000)).not.toBe(jwt);
});
