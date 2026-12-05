# Callsign

Your agents, on the radio.

Callsign lets you work with Claude Code sessions on your Mac while you're away from it, by voice, through AirPods.
When a session finishes a turn, your AirPods read out a short line about that task ("The coffee reel render you
asked for is done. Only the upload is left. Shall I upload it?"). You answer out loud, and the answer goes back
into the same session, which carries on.

> **Status: archived, not maintained.** This was a personal experiment from November 2026. It worked end to end
> for one person's setup, with the gaps listed below. I'm no longer using it. It's published as a reference for
> anyone building something similar. Issues and pull requests won't be answered.

## How it works

```text
 Out, phone in pocket                        Home, Mac (always on)
 ────────────────────                        ─────────────────────
 "Give Callsign an instruction"      ──────► the daemon starts a Claude Code session (through Orca)
 AirPods: "Got it. Starting …"       ◄────── acknowledged as soon as the session takes it
                                             …the session works…
 AirPods: "… is done. Shall I …?"    ◄────── the Stop hook reports the turn; the daemon sends an APNs push
 "Yes, upload it."                   ──────► the reply wakes that same session and it carries on
```

- **Claude Code hooks** report every session's turns to a small daemon on the Mac. While you're away, sessions are
  told to end each reply with two extra lines, `Task:` (a short name for the task) and `Voice:` (one or two
  sentences written to be heard, not read).
- **The daemon** (Bun + TypeScript, SQLite) keeps an event log and sends the voice line to the iPhone as an APNs
  push. It listens only on your Tailscale network, and every request needs the paired device's secret.
- **The iPhone app** (SwiftUI) turns each push into a message *from the task*, using a Notification Service
  Extension and Communication Notifications. That way iOS's Announce Notifications reads it aloud on AirPods with
  the task as the sender.
- **Replies** go back in through Claude Code's own `Stop` hook. It waits in the background (`asyncRewake`), and
  when a spoken reply arrives it wakes the idle session with the reply as its next input. New sessions are started
  through Orca, so they also show up as tabs at the desk.

The full design (why each piece is there, what was tried, the risks) is in [docs/PLAN.md](docs/PLAN.md).

## What worked, and what didn't

Tested on an iPhone Air (iOS 26) with AirPods, against a Mac mini running Claude Code inside Orca.

| Check | Result |
|---|---|
| A push read aloud on AirPods, phone locked, as a message from the task | ✅ Works. Took three fixes: the message needs the listener as its recipient or iOS won't donate it; no `apns-collapse-id` (a collapsed push replaces the last one silently); and the screen must be off |
| A spoken reply wakes the idle session it was meant for | ✅ Works, in terminal sessions and in Orca chats |
| An instruction from the phone starts a new session in Orca | ✅ Works on the Mac side |
| Answering with Siri's "Reply: …" after an announcement | ❌ Siri sends it to Messages instead, even with an Intents extension and alternative app names. The fallback ("Siri, answer Callsign" → "What's your answer?") is built but was never confirmed on the phone |
| Speech recognized in the app (Korean or English) instead of Siri | Built into the app's Voice screen; only lightly used |
| Starting from the Action Button, the full round trip on cellular | Not tested |

The main lesson: getting a third-party app's notification **announced** on AirPods is possible, but getting Siri
to **reply** to it hands-free is not, at least on iOS 26. Without that, the loop still needs a tap or a Siri phrase
that names the app.

## Requirements

- A Mac that stays on, with [Bun](https://bun.sh) and [Claude Code](https://claude.com/claude-code).
  Orca is needed only for starting new sessions from the phone.
- [Tailscale](https://tailscale.com) on the Mac and the iPhone.
- An iPhone, Xcode, [XcodeGen](https://github.com/yonaskolb/XcodeGen), and a paid Apple Developer account (for the
  push key and Communication Notifications).

## Setup

All of it is in [docs/SETUP.md](docs/SETUP.md). In short:

```bash
bun install
bun run service:install   # runs the daemon under launchd; writes ~/.callsign/config.json
bun run hooks:install     # adds Callsign's hooks to ~/.claude/settings.json (with a backup)
bun run pair              # shows a QR code to pair the iPhone app
```

Then add your APNs key to `~/.callsign/config.json` and build the iPhone app from `ios/` with XcodeGen.

**Removing it:** `bun run hooks:uninstall` takes Callsign's hooks out of `~/.claude/settings.json`, keeping your
other hooks. `bun run service:uninstall` stops the daemon. Then delete `~/.callsign/`.

## Layout

```text
daemon/   The Mac side: hook endpoint, event log, voice lines, APNs, the phone's API, Orca launcher
hooks/    callsign-hook.sh, the script Claude Code runs for each hook event
ios/      The iPhone app, its Notification Service Extension and its Siri Intents extension (XcodeGen project.yml)
docs/     PLAN.md (design) and SETUP.md (install steps and the on-phone checks)
```

```bash
bun run typecheck
bun run test
```

## License

[MIT](LICENSE)
