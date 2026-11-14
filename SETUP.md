# Setting up Callsign

Two halves: the daemon on the Mac mini (ready) and the iPhone app (built with Xcode). Steps marked **by hand** need you
at a screen; the rest are commands.

## 1. The daemon on the Mac mini

```bash
cd ~/Desktop/callsign
bun install
bun run test                # offline, about 2 s
bun run service:install     # bundles the daemon into ~/.callsign/daemon.js and runs it now and at every login
                            # (launchd; it can't read ~/Desktop directly). Run it again after changing the daemon.
                            # Logs: ~/.callsign/daemon.log
```

First start writes `~/.callsign/config.json`. Edit it to add your projects and, after step 2, APNs:

```json
{
  "port": 7717,
  "deviceSecret": "(generated, leave it)",
  "language": "en",
  "projects": { "omni": "/Users/dain/Desktop/omni" },
  "defaultProject": "omni",
  "replyWaitSeconds": 20,
  "apns": {
    "teamId": "ABCDE12345",
    "keyId": "KEY1234567",
    "keyPath": "/Users/dain/.callsign/AuthKey_KEY1234567.p8",
    "bundleId": "com.yourname.callsign",
    "env": "sandbox"
  }
}
```

`"language": "ko"` makes voice lines and Callsign's own sentences Korean. Restart after editing:
`launchctl kickstart -k gui/$(id -u)/dev.callsign.daemon`.

Then connect Claude Code:

```bash
bun run hooks:install       # adds Callsign's hooks to ~/.claude/settings.json (backup kept beside it)
```

It copies the hook to `~/.callsign/bin/` and points the hooks there. From then on, every new Claude Code session
(Orca chat or terminal) reports to Callsign. Replies change only while Away is on: then they end with `Task:` and
`Voice:` lines. Headless runs (`claude -p`) and sessions started by another session report but never wait for a reply. Sessions already running pick it up when restarted. `bun run hooks:uninstall` takes it all
out again.

## 2. Apple Developer: the push key (by hand, once)

1. developer.apple.com → Certificates, IDs & Profiles → **Keys** → **+** → name it "Callsign APNs", tick **Apple Push
   Notifications service (APNs)** and Configure: Environment **Sandbox**, Key Restriction **Topic specific** with the
   app's bundle id. Continue, Register. An app run from Xcode gets its pushes through Sandbox (a Production-only key
   fails with `BadEnvironmentKeyInToken`). Topic specific keys don't count against the team's small limit of team
   scoped keys, but Apple offers them only per environment: TestFlight or App Store builds will need a second,
   Production key.
2. **Download** the `.p8` file (Apple lets you download it only once) and move it to `~/.callsign/`.
3. Note the **Key ID** (on that page) and your **Team ID** (Account → Membership details). Put both, the key path and
   your bundle id into `~/.callsign/config.json` as above.

## 3. The iPhone app (by hand: Xcode and the phone)

1. Install **Xcode** from the App Store (large download), open it once to finish installing, then:
   ```bash
   sudo xcode-select -s /Applications/Xcode.app
   brew install xcodegen
   cd ~/Desktop/callsign/ios
   cp Local.xcconfig.example Local.xcconfig   # put in your Team ID and bundle id
   xcodegen
   open Callsign.xcodeproj
   ```
2. In Xcode, sign in with your Apple ID (Settings → Accounts). Plug in the iPhone (or pair it over Wi-Fi), pick it as
   the run destination, press **Run**. Xcode creates the App ID with Push, Siri, Communication Notifications and
   Time Sensitive turned on. If it complains about a capability, add it under the target's Signing & Capabilities.
3. On the iPhone, allow notifications and Siri when asked.
4. On the Mac: `bun run pair`. It shows a QR code: scan it with the iPhone Camera and tap the Callsign link. (It also
   copies the link; Paste in Callsign works only if Universal Clipboard brought it to the phone, which it doesn't over
   Screen Sharing or SSH.)

## 4. iPhone settings for hands-free (by hand, once)

- Settings → Notifications → **Announce Notifications**: on; under it, **Callsign**: on. Headphones: on.
- Settings → Apps → Callsign → **Siri**: allow.
- Settings → **Action Button** → Shortcut → Callsign → **Give an instruction**.
- Shortcuts → Automation → **When I leave** (home) → Callsign **Set away** (Away on); and **When I arrive** → Away off.
  Until then, the Away switch is on the Tasks screen.
- Tailscale on the iPhone stays connected (VPN on).

## 5. Phase 0 checks (PLAN.md §11)

| # | Do | Expect |
|---|---|---|
| V1 | Phone locked, AirPods in: `bun run push:test` (and `bun run push:test -- --ko`) | AirPods read "Coffee reel render: The coffee reel render you asked for is done…" |
| V2 | After it, say "Reply, yes upload it" | The daemon log shows the reply; the inbox shows "↩︎ yes upload it" |
| V3 | Hold the AirPods stem → "Give Callsign an instruction" → say one | Siri says "Got it. Starting …"; a new tab opens in Orca |
| V4 | Action Button | Same as V3 |
| V5 | Away on; in a Claude Code session in an **Orca chat**, ask anything; reply from the app's Tasks screen | The session wakes and carries on with your reply |
| V6 | Same as V5 on cellular, phone locked, answering by voice | The whole round trip, no touch |

Installed on the Mac mini on 2026-11-14: the daemon (launchd) and the hooks. Already checked there: a Stop hook run with `asyncRewake` wakes an idle Claude Code session
(terminal) with the reply, which is how spoken replies get in. Still to check: the same inside an Orca chat (V5).
