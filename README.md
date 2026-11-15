# Callsign

Your agents, on the radio.

Tell your home Mac mini what to do while you're out. When the work is done, it tells you through your AirPods ("The
coffee reel render you asked for is done. Only the upload is left. Shall I upload it?"), and you answer by voice
without taking the phone out of your pocket.

- [PLAN.md](PLAN.md): what it is and why, the design, Phase 0 checks.
- [SETUP.md](SETUP.md): installing the daemon, the push key, the iPhone app, and the iPhone settings.

## What's here

- `daemon/`: the Mac side (Bun + TypeScript). Takes Claude Code's hook events, keeps the event log, pushes
  announcements through APNs, takes spoken replies and instructions from the phone over Tailscale.
- `hooks/callsign-hook.sh`: the hook Claude Code runs. Its Stop mode waits in the background (`asyncRewake`) and wakes
  the session with a spoken reply.
- `ios/`: the iPhone app (SwiftUI, XcodeGen). The Notification Service Extension makes each push a message from the
  task, so AirPods announce it and Siri's "Reply" goes back to it.

## Where things stand (2026-11-14)

- Done: the daemon runs on the Mac mini (launchd) and Claude Code's hooks are installed. A real session's turn is
  recorded, and a reply sent to it wakes it (checked in a terminal session).
- APNs: key `X4MNG4LP4S` (Sandbox, topic specific to `dev.dain.callsign`, team `J877X8VU39`) is in `~/.callsign/` on
  the Mac mini and set in `~/.callsign/config.json`. Apple accepts it: `bun run push:test` reached the iPhone
  (2026-11-14). The first key, `H657BTGXX9`, was Production only and is gone.
- iPhone app: built on the MacBook and installed on the iPhone (2026-11-14). The App ID has Push, Siri, Communication
  Notifications and Time Sensitive. The notification extension carries no entitlements of its own: Apple gives
  Communication Notifications only to the app.
- Paired: the iPhone app is connected to the Mac mini's daemon (2026-11-14, by the QR code `bun run pair` shows).
- iPhone settings (SETUP.md §4): done except the Action Button; the leave/arrive automations need to be automations,
  not a plain shortcut.
- V1 passed (2026-11-14): a push arrives as a message from the task (orange radio-waves avatar) and the AirPods read
  it aloud with the screen off. It took three fixes: the message needs the listener as its recipient or iOS won't
  donate it; no apns-collapse-id (a collapsed push replaces the last one silently); and the screen must be off.
- V3, Mac mini half, passed (2026-11-14): an instruction (`POST /v1/instruct`) opens a Claude session in an Orca chat,
  which asks its question within seconds.
- V5 passed (2026-11-14): a reply to a session in an Orca chat is delivered at once and wakes it. Orca chats' hooks see
  `CLAUDE_CODE_CHILD_SESSION=1`, so the Stop hook now goes by `ORCA_STRUCTURED_SESSION` instead.
- V2 open: Siri sends "Reply: …" after an announcement, and "Send a message with Callsign", to Messages, even with an
  Intents extension, alternative app names and a restart. The fallback is built: "Siri, answer Callsign" → "What's
  your answer?" → goes to the task read aloud last. Not yet seen working on the phone.
- Still to do on the phone: V2 (the fallback), V3's Siri half ("Give Callsign an instruction"), V4 (Action Button),
  V6 (cellular, locked, by voice); the leave/arrive automations; Time Sensitive on for Callsign.
- Debugging the phone side: `brew install libimobiledevice`, plug the iPhone into the MacBook, `idevicesyslog` while
  sending `bun run push:test`; look for "Successfully donated interaction" and "should alert". Still unchecked: a reply waking a session inside an Orca
  chat (V5).

To rebuild the app later: on the MacBook, in `ios/`, `xcodegen && open Callsign.xcodeproj` and Run (`Local.xcconfig`
is already there). Don't run `service:install` or `hooks:install` on the MacBook.

## Checks

```bash
bun run typecheck
bun run test
```
