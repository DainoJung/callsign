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
- Next: build the app onto the iPhone **on the MacBook** (the Mac mini has no Xcode), then pair and run the Phase 0
  checks on the Mac mini. Still unchecked: a reply waking a session inside an Orca chat (V5).

### Handoff: the MacBook (app build)

The MacBook only builds and installs the iPhone app. The daemon, the push key and the database stay on the Mac mini,
and the app talks to the Mac mini over Tailscale. Don't run `service:install` or `hooks:install` on the MacBook.

1. `git clone` this repo, then in `ios/`: `cp Local.xcconfig.example Local.xcconfig` and set team `J877X8VU39`,
   bundle id `dev.dain.callsign`.
2. `brew install xcodegen && xcodegen && open Callsign.xcodeproj`, then SETUP.md §3 steps 2–3 (sign in, pick the
   iPhone, Run, allow notifications and Siri).
3. Code fixes needed to get the build through: commit and push them from the MacBook.

Then, back on the Mac mini: `git pull`, `bun run pair` (SETUP.md §3 step 4), the iPhone settings (§4), and the Phase 0
checks (§5), starting with V1 (`bun run push:test`) and V2.

## Checks

```bash
bun run typecheck
bun run test
```
