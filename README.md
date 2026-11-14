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

## Checks

```bash
bun run typecheck
bun run test
```
