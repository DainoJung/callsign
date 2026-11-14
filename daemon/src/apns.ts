import { connect, constants, type ClientHttp2Session } from "node:http2";
import { createPrivateKey, sign, type KeyObject } from "node:crypto";
import { readFileSync } from "node:fs";
import type { ApnsConfig } from "./config";

export interface PushMessage {
  title: string;
  body: string;
  /**
   * Groups a task's notifications in Notification Center. Deliberately not an apns-collapse-id: a collapsed push
   * replaces the earlier notification silently, so it neither alerts nor gets announced.
   */
  threadId?: string;
  timeSensitive?: boolean;
  data: Record<string, unknown>;
}

export interface PushResult {
  ok: boolean;
  status: number;
  reason?: string;
}

export interface Pusher {
  send(deviceToken: string, msg: PushMessage): Promise<PushResult>;
}

/** The APNs payload. `mutable-content` lets the app's Notification Service Extension turn it into a communication notification (sender = the task). */
export function apnsPayload(msg: PushMessage): Record<string, unknown> {
  return {
    aps: {
      alert: { title: msg.title, body: msg.body },
      sound: "default",
      "mutable-content": 1,
      "interruption-level": msg.timeSensitive ? "time-sensitive" : "active",
      ...(msg.threadId ? { "thread-id": msg.threadId } : {}),
    },
    callsign: msg.data,
  };
}

/** Sends straight to Apple with a token-based (.p8) key over HTTP/2. */
export class ApnsPusher implements Pusher {
  private key: KeyObject;
  private jwt: { token: string; at: number } | null = null;
  private session: ClientHttp2Session | null = null;

  constructor(private cfg: ApnsConfig) {
    this.key = createPrivateKey(readFileSync(cfg.keyPath, "utf8"));
  }

  private host(): string {
    return this.cfg.env === "production" ? "https://api.push.apple.com" : "https://api.sandbox.push.apple.com";
  }

  /** Apple accepts a provider token for up to an hour and refuses refreshes more often than every 20 minutes. */
  private token(now = Date.now()): string {
    if (this.jwt && now - this.jwt.at < 45 * 60_000) return this.jwt.token;
    const enc = (o: object) => Buffer.from(JSON.stringify(o)).toString("base64url");
    const unsigned = `${enc({ alg: "ES256", kid: this.cfg.keyId })}.${enc({ iss: this.cfg.teamId, iat: Math.floor(now / 1000) })}`;
    const sig = sign("sha256", Buffer.from(unsigned), { key: this.key, dsaEncoding: "ieee-p1363" });
    this.jwt = { token: `${unsigned}.${sig.toString("base64url")}`, at: now };
    return this.jwt.token;
  }

  private conn(): ClientHttp2Session {
    if (!this.session || this.session.closed || this.session.destroyed) {
      this.session = connect(this.host());
      this.session.on("error", () => (this.session = null));
      this.session.on("goaway", () => (this.session = null));
    }
    return this.session;
  }

  send(deviceToken: string, msg: PushMessage): Promise<PushResult> {
    const body = JSON.stringify(apnsPayload(msg));
    return new Promise((resolve) => {
      let req;
      try {
        req = this.conn().request({
          [constants.HTTP2_HEADER_METHOD]: "POST",
          [constants.HTTP2_HEADER_PATH]: `/3/device/${deviceToken}`,
          authorization: `bearer ${this.token()}`,
          "apns-topic": this.cfg.bundleId,
          "apns-push-type": "alert",
          "apns-priority": "10",
          "content-type": "application/json",
        });
      } catch (err) {
        resolve({ ok: false, status: 0, reason: String(err) });
        return;
      }
      let status = 0;
      let data = "";
      req.setTimeout(15_000, () => req.close(constants.NGHTTP2_CANCEL));
      req.on("response", (h) => (status = Number(h[constants.HTTP2_HEADER_STATUS])));
      req.on("data", (c) => (data += c));
      req.on("end", () => {
        let reason: string | undefined;
        try {
          reason = data ? JSON.parse(data).reason : undefined;
        } catch {}
        resolve({ ok: status === 200, status, reason });
      });
      req.on("error", (err) => resolve({ ok: false, status, reason: String(err) }));
      req.end(body);
    });
  }
}

/** Used when APNs isn't configured yet: events still land in the inbox. */
export class NoPusher implements Pusher {
  async send(): Promise<PushResult> {
    return { ok: false, status: 0, reason: "apns-not-configured" };
  }
}
