import { Database } from "bun:sqlite";

export type SessionState = "working" | "waiting" | "needs_permission" | "ended";
export type EventKind = "turn" | "question" | "failed" | "permission" | "ack" | "notice";

export interface Session {
  id: string;
  task: string | null;
  cwd: string | null;
  project: string | null;
  orcaPane: string | null;
  orcaTab: string | null;
  lastVoice: string | null;
  state: SessionState;
  createdAt: number;
  updatedAt: number;
}

export interface Event {
  id: number;
  sessionId: string | null;
  kind: EventKind;
  title: string;
  body: string;
  createdAt: number;
  pushStatus: string | null;
}

export interface Reply {
  id: number;
  sessionId: string;
  text: string;
  state: "pending" | "delivered" | "cancelled" | "expired";
  createdAt: number;
}

/** Everything durable: sessions, the event log (the inbox and the audit trail), replies, devices, settings. */
export class Store {
  readonly db: Database;

  constructor(path: string) {
    this.db = new Database(path, { create: true });
    this.db.exec("PRAGMA journal_mode = WAL");
    this.db.exec(`
      CREATE TABLE IF NOT EXISTS sessions (
        id TEXT PRIMARY KEY, task TEXT, cwd TEXT, project TEXT, orca_pane TEXT, orca_tab TEXT,
        last_voice TEXT, state TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL
      );
      CREATE TABLE IF NOT EXISTS events (
        id INTEGER PRIMARY KEY AUTOINCREMENT, session_id TEXT, kind TEXT NOT NULL, title TEXT NOT NULL,
        body TEXT NOT NULL, created_at INTEGER NOT NULL, push_status TEXT
      );
      CREATE TABLE IF NOT EXISTS replies (
        id INTEGER PRIMARY KEY AUTOINCREMENT, session_id TEXT NOT NULL, text TEXT NOT NULL,
        state TEXT NOT NULL, created_at INTEGER NOT NULL, delivered_at INTEGER
      );
      CREATE TABLE IF NOT EXISTS devices (token TEXT PRIMARY KEY, created_at INTEGER NOT NULL);
      CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY, value TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS seeds (cwd TEXT PRIMARY KEY, task TEXT NOT NULL, created_at INTEGER NOT NULL);
      CREATE TABLE IF NOT EXISTS voiced (session_id TEXT PRIMARY KEY);
    `);
  }

  // Sessions

  upsertSession(id: string, fields: Partial<Omit<Session, "id" | "createdAt" | "updatedAt">>, now = Date.now()): Session {
    const existing = this.getSession(id);
    const merged: Session = {
      id,
      task: null, cwd: null, project: null, orcaPane: null, orcaTab: null, lastVoice: null, state: "working",
      createdAt: now,
      ...existing,
      ...Object.fromEntries(Object.entries(fields).filter(([, v]) => v !== undefined)),
      updatedAt: now,
    };
    this.db
      .query(
        `INSERT INTO sessions (id, task, cwd, project, orca_pane, orca_tab, last_voice, state, created_at, updated_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
         ON CONFLICT(id) DO UPDATE SET task=excluded.task, cwd=excluded.cwd, project=excluded.project,
           orca_pane=excluded.orca_pane, orca_tab=excluded.orca_tab, last_voice=excluded.last_voice,
           state=excluded.state, updated_at=excluded.updated_at`,
      )
      .run(merged.id, merged.task, merged.cwd, merged.project, merged.orcaPane, merged.orcaTab, merged.lastVoice,
        merged.state, merged.createdAt, merged.updatedAt);
    return merged;
  }

  getSession(id: string): Session | null {
    const row = this.db.query("SELECT * FROM sessions WHERE id = ?").get(id) as Record<string, unknown> | null;
    return row ? toSession(row) : null;
  }

  /** Sessions not ended and active in the last day, newest first. */
  liveSessions(now = Date.now()): Session[] {
    return (this.db
      .query("SELECT * FROM sessions WHERE state != 'ended' AND updated_at > ? ORDER BY updated_at DESC")
      .all(now - 24 * 3600_000) as Record<string, unknown>[]).map(toSession);
  }

  // Voiced: sessions told to end their replies with Task:/Voice: lines. The instruction stays in their context, so
  // they keep writing the lines until told to stop; this is how the daemon knows whom to tell.

  isVoiced(sessionId: string): boolean {
    return !!this.db.query("SELECT 1 FROM voiced WHERE session_id = ?").get(sessionId);
  }

  setVoiced(sessionId: string, on: boolean): void {
    if (on) this.db.query("INSERT OR IGNORE INTO voiced (session_id) VALUES (?)").run(sessionId);
    else this.db.query("DELETE FROM voiced WHERE session_id = ?").run(sessionId);
  }

  // Seeds: a task name from a voice instruction, waiting for the session it starts.

  seedTask(cwd: string, task: string, now = Date.now()): void {
    this.db.query("INSERT OR REPLACE INTO seeds (cwd, task, created_at) VALUES (?, ?, ?)").run(cwd, task, now);
  }

  takeSeed(cwd: string, now = Date.now()): string | null {
    const row = this.db.query("SELECT task, created_at FROM seeds WHERE cwd = ?").get(cwd) as
      | { task: string; created_at: number }
      | null;
    if (!row) return null;
    this.db.query("DELETE FROM seeds WHERE cwd = ?").run(cwd);
    return now - row.created_at < 5 * 60_000 ? row.task : null;
  }

  // Events

  addEvent(e: { sessionId: string | null; kind: EventKind; title: string; body: string }, now = Date.now()): Event {
    const res = this.db
      .query("INSERT INTO events (session_id, kind, title, body, created_at) VALUES (?, ?, ?, ?, ?)")
      .run(e.sessionId, e.kind, e.title, e.body, now);
    return { id: Number(res.lastInsertRowid), ...e, createdAt: now, pushStatus: null };
  }

  setPushStatus(eventId: number, status: string): void {
    this.db.query("UPDATE events SET push_status = ? WHERE id = ?").run(status, eventId);
  }

  eventsSince(since: number, limit = 100): Event[] {
    return (this.db
      .query("SELECT * FROM events WHERE id > ? ORDER BY id DESC LIMIT ?")
      .all(since, limit) as Record<string, unknown>[]).map((r) => ({
      id: r.id as number,
      sessionId: r.session_id as string | null,
      kind: r.kind as EventKind,
      title: r.title as string,
      body: r.body as string,
      createdAt: r.created_at as number,
      pushStatus: r.push_status as string | null,
    }));
  }

  lastEvent(sessionId: string): Event | null {
    return this.eventsForSession(sessionId, 1)[0] ?? null;
  }

  eventsForSession(sessionId: string, limit: number): Event[] {
    return (this.db
      .query("SELECT * FROM events WHERE session_id = ? ORDER BY id DESC LIMIT ?")
      .all(sessionId, limit) as Record<string, unknown>[]).map((r) => ({
      id: r.id as number,
      sessionId: r.session_id as string | null,
      kind: r.kind as EventKind,
      title: r.title as string,
      body: r.body as string,
      createdAt: r.created_at as number,
      pushStatus: r.push_status as string | null,
    }));
  }

  // Replies

  addReply(sessionId: string, text: string, now = Date.now()): Reply {
    const res = this.db
      .query("INSERT INTO replies (session_id, text, state, created_at) VALUES (?, ?, 'pending', ?)")
      .run(sessionId, text, now);
    return { id: Number(res.lastInsertRowid), sessionId, text, state: "pending", createdAt: now };
  }

  /** The oldest pending reply for a session that is still fresh (10 minutes); older ones expire. */
  takePendingReply(sessionId: string, now = Date.now()): Reply | null {
    this.db
      .query("UPDATE replies SET state = 'expired' WHERE state = 'pending' AND created_at < ?")
      .run(now - 10 * 60_000);
    const row = this.db
      .query("SELECT * FROM replies WHERE session_id = ? AND state = 'pending' ORDER BY id LIMIT 1")
      .get(sessionId) as Record<string, unknown> | null;
    if (!row) return null;
    this.db.query("UPDATE replies SET state = 'delivered', delivered_at = ? WHERE id = ?").run(now, row.id as number);
    return { id: row.id as number, sessionId, text: row.text as string, state: "delivered", createdAt: row.created_at as number };
  }

  replyState(id: number): Reply["state"] | null {
    const row = this.db.query("SELECT state FROM replies WHERE id = ?").get(id) as { state: Reply["state"] } | null;
    return row?.state ?? null;
  }

  cancelPendingReplies(sessionId: string): number {
    return this.db
      .query("UPDATE replies SET state = 'cancelled' WHERE session_id = ? AND state = 'pending'")
      .run(sessionId).changes;
  }

  // Devices

  addDevice(token: string, now = Date.now()): void {
    this.db.query("INSERT OR IGNORE INTO devices (token, created_at) VALUES (?, ?)").run(token, now);
  }

  removeDevice(token: string): void {
    this.db.query("DELETE FROM devices WHERE token = ?").run(token);
  }

  devices(): string[] {
    return (this.db.query("SELECT token FROM devices").all() as { token: string }[]).map((r) => r.token);
  }

  // Settings

  /** The session whose update was read aloud last: where "Siri, answer Callsign" sends its answer. */
  get lastAnnounced(): string | null {
    const row = this.db.query("SELECT value FROM settings WHERE key = 'lastAnnounced'").get() as { value: string } | null;
    return row?.value ?? null;
  }

  set lastAnnounced(sessionId: string | null) {
    if (sessionId) this.db.query("INSERT OR REPLACE INTO settings (key, value) VALUES ('lastAnnounced', ?)").run(sessionId);
    else this.db.query("DELETE FROM settings WHERE key = 'lastAnnounced'").run();
  }

  get away(): boolean {
    const row = this.db.query("SELECT value FROM settings WHERE key = 'away'").get() as { value: string } | null;
    return row?.value === "1";
  }

  set away(on: boolean) {
    this.db.query("INSERT OR REPLACE INTO settings (key, value) VALUES ('away', ?)").run(on ? "1" : "0");
  }
}

function toSession(r: Record<string, unknown>): Session {
  return {
    id: r.id as string,
    task: r.task as string | null,
    cwd: r.cwd as string | null,
    project: r.project as string | null,
    orcaPane: r.orca_pane as string | null,
    orcaTab: r.orca_tab as string | null,
    lastVoice: r.last_voice as string | null,
    state: r.state as SessionState,
    createdAt: r.created_at as number,
    updatedAt: r.updated_at as number,
  };
}
