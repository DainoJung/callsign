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
- APNs: key `H657BTGXX9` (team `J877X8VU39`) is in `~/.callsign/` on the Mac mini and set in
  `~/.callsign/config.json`; the daemon loads it. Bundle id `dev.dain.callsign`. Not yet checked against Apple: the
  first real push (V1) will tell.
- iPhone app: built on the MacBook and installed on the iPhone (2026-11-14). The App ID has Push, Siri, Communication
  Notifications and Time Sensitive. The notification extension carries no entitlements of its own: Apple gives
  Communication Notifications only to the app.
- Paired: the iPhone app is connected to the Mac mini's daemon (2026-11-14, by the QR code `bun run pair` shows).
- Next: the iPhone settings (SETUP.md §4), then the Phase 0 checks (§5) on the Mac mini, starting with V1
  (`bun run push:test`) and V2. Still unchecked: a reply waking a session inside an Orca
  chat (V5).

To rebuild the app later: on the MacBook, in `ios/`, `xcodegen && open Callsign.xcodeproj` and Run (`Local.xcconfig`
is already there). Don't run `service:install` or `hooks:install` on the MacBook.

## Checks

```bash
bun run typecheck
bun run test
```
