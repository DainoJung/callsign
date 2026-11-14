# Callsign: plan

**Callsign** lets you run your agents from your AirPods. You say what you want while you're out. The Mac mini at home
does the work and tells you through your AirPods when it's done, in plain words about *that* task: "The reel render
you asked for is done. Only the upload is left. Shall I upload it?" You answer out loud and the phone stays in your
pocket.

### The round trip (the whole product in one picture)

```text
 Out, phone in pocket                        Home, Mac mini (always on)
 ────────────────────                        ──────────────────────────
 1. Hold AirPods → "Tell Callsign: render
    the coffee reel in Omni"          ──────► 2. A Claude Code session in Orca takes it
 3. AirPods: "Got it. Starting the coffee
    reel render on the Mac mini."     ◄────── (acknowledged as soon as the session takes it)
                                              4. …works for minutes or hours…
 5. AirPods: "The coffee reel render you
    asked for is done. Only the upload is
    left. Shall I upload it?"         ◄────── 6. Session ends its turn with a voice line
 7. "Reply: yes, upload it."          ──────► 8. The answer goes into that same session
 9. AirPods: "Uploaded. The post is
    waiting for you in Omni."         ◄────── 10. Done
```

Every step from 1 to 9 happens without touching the phone. If a step needs the screen, the plan has failed at that
step.

- **Tagline:** Your agents, on the radio.
- **Status:** The daemon is built and tested (2026-11-14). The iPhone app is written but not built yet (needs Xcode).
  Next: build the app and run the Phase 0 checks on the iPhone (SETUP.md).
- **Scope now:** A personal tool for one person. It may be open-sourced later (MIT), so keep it clean, but don't build
  for strangers yet.

Revision history: this replaces the first draft, "VoxAgent". Push-to-talk is gone, the core loop is now
*announce → spoken reply*, and the transport and session layer is cut down to Tailscale plus Orca.

---

## 1. The setup it's built for

| Piece | What it is |
|---|---|
| Home | A Mac mini, always on, running Claude Code sessions inside **Orca** (worktrees and terminals) |
| Out | An **iPhone Air** (iPhone 17 generation, iOS 26, with the Action Button) and **AirPods** |
| Account | An Apple Developer account (already have one), so APNs keys and on-device builds are possible |
| Work | Mostly planning and "vibe coding". Dain doesn't read diffs; they read the agent's report ("done X, you need to do Y") and answer it |

## 2. The problem

Agents work in the background, but to know what they're doing I still have to take out the phone, open an app, find
the session, read, and type. What I want:

1. **Hear it.** When a session finishes, fails, or needs me, it tells me through the AirPods without my touching the
   phone.
2. **Answer it.** I reply by voice ("yes, upload it", "no, make it shorter") and the answer reaches *that* session.
3. **Start things.** I can give a new instruction by voice, to an existing session or to a new one.

Of the three, (1) and (2) matter most.

## 3. What already exists, and the gap

Researched 2026-11-14.

| Tool | Does | Doesn't |
|---|---|---|
| Claude Code Remote Control (official) | Continue or start sessions from the Claude app; push when a task is done or needs a decision | No voice loop; many reports of pushes not arriving on iOS |
| Happy (`slopus/happy`, ~25k stars) | Open-source mobile client, end-to-end encrypted relay, APNs push, voice inside the app | An app you open and look at; no "locked phone, announced, spoken reply" loop found |
| airpod-responder | Mac daemon that speaks only at decision points and takes the answer from AirPods | Only works with the AirPods on the Mac, not away from home |
| Earshot, VoiceMode | Spoken replies for Claude Code | Local to the Mac |
| Voice-Command-AI | Phone voice control of agents | Very early (1 star), iOS app not out |

**The gap Callsign fills:** with the phone locked in a pocket, an agent speaks into the AirPods and you answer by voice.
Callsign doesn't rebuild remote control, sync or a chat UI; those exist.

Idea borrowed: airpod-responder's rule for *when* to speak (§6).

## 4. How it works for the user

### Loop 1: Listen and reply (the core)

1. A session in Orca finishes a turn, fails, or asks for permission.
2. The Mac sends a push to the iPhone as a **communication notification**. The "sender" is the session's
   **callsign**: the task's short name in Dain's own words, such as *Coffee reel render*, never a code like `Omni-2`.
3. iOS **Announce Notifications** reads it through the AirPods: *"Coffee reel render: The coffee reel render you
   asked for is done. Only the upload is left. Shall I upload it?"*
4. Dain says *"Reply: yes, upload it."* Siri hands the text to Callsign through the SiriKit message intent
   (`INSendMessageIntent`).
5. Callsign sends it to the Mac mini, which types it into that session's Orca terminal.
6. The session confirms in its next voice line.

Because each task is a separate sender, Siri's own reply targeting does the routing. No "which session?" step.

### Loop 2: New instruction

- **AirPods press-and-hold → Siri** (its default action) → *"Tell Callsign to ask Omni-2 to …"* or *"Callsign, new
  session in omni: …"*. This uses App Intents / App Shortcuts. It's the only way to start from an AirPods press: iOS
  lets no third-party app bind the stem directly.
- **Action Button** on the iPhone Air → the same intent, as a backup when Siri isn't practical.
- A new session starts through `orca agent launch` in the chosen worktree.
- **Acknowledgement:** as soon as the session accepts the instruction, the AirPods say so, naming the task ("Got
  it. Starting the coffee reel render on the Mac mini."). If the Mac mini can't be reached or the session doesn't
  take it within 30 seconds, the AirPods say that too ("The Mac mini didn't answer. Your instruction is saved and
  will be sent when it's back."). Silence never means "probably fine".

### Loop 3: Approvals

- A permission prompt in a session is announced like any other message, with the action in one line.
- **Low-risk** (reads, local edits that the session's permissions allow): a spoken "yes" or "no" is enough.
- **High-risk** (deleting, deploying, sending external messages, spending money, credentials): voice never approves.
  The announcement says "open Callsign to approve", and the app shows the full request with an Approve button behind
  Face ID.
- **No answer:** the session keeps waiting (nothing is approved by default). Callsign re-announces once after 15
  minutes, then the request waits in the inbox.

## 5. The voice line: answers built to be heard

Agent output is written for the screen. For the ear, each turn ends with two lines made for speech:

```
Task: Coffee reel render
Voice: The coffee reel render you asked for is done. Only the upload is left. Shall I upload it?
```

Korean mode:

```
Task: 커피 릴스 렌더
Voice: 시켜두신 커피 릴스 렌더 작업 끝났어요. 이제 올리는 것만 남았는데, 올려도 될까요?
```

The voice line has to make sense to someone who has been walking for an hour and forgot what they asked for. So it
follows this order:

1. **Which task**, in the words Dain used when asking ("the coffee reel render you asked for"). Never a session
   number, a branch or a file name.
2. **What happened** (done, failed, stuck, needs a decision).
3. **What's left**, if anything.
4. **The question**, if Dain has to decide. One question at a time, answerable in a few words ("Shall I upload
   it?" rather than "Which of these three options…").

Other rules: at most 3 short sentences and about 40 words. Polite and conversational, the way an assistant would say
it out loud. No paths, code, numbers that only make sense on screen, or markdown.

- **`Task:`** is the task's short name. It becomes the announcement's sender (the callsign) and what Siri replies to.
  The session writes it on its first turn and changes it only when the task changes. For instructions given by voice,
  the daemon seeds it from Dain's own words.
- Added through an instruction in Claude Code (global `CLAUDE.md` or an output style), so no extra model call and no
  extra cost.
- The daemon speaks only this line. If a turn has none, a fallback takes the first sentences of the reply. An optional
  cheap summarizer (Haiku) is off by default because it spends.
- Language follows the setting (§9).

## 6. When it speaks

Quiet by default. Too many announcements and it gets switched off.

| Event | Spoken? |
|---|---|
| Turn finished with a question or a next step for Dain | Yes |
| Task finished (no question) | Yes, short |
| Failed or stuck | Yes, marked urgent |
| Permission needed | Yes; for high-risk, "open the app" |
| Routine progress, tool calls | No |
| Several events within a minute | Merged into one announcement |

Quiet hours and Focus modes are respected; what isn't spoken still lands in the inbox.

## 7. Architecture

```text
 OUT                                         HOME (Mac mini)
 AirPods ─ Bluetooth ─ iPhone Air            Orca ── Claude Code sessions (terminals)
                        │                     │  hooks: Stop / Notification / permission
   Callsign app         │                     ▼
   - registers push     │   Tailscale     callsign daemon (Bun + TypeScript, launchd)
   - Notification       │◄──────────────► - event log (SQLite, IDs, idempotent)
     Service Ext.       │   HTTPS         - callsign ↔ session ↔ Orca terminal map
     (sets sender =     │                 - voice-line extraction, speak policy (§6)
     callsign)          │                 - APNs sender (.p8 key, HTTP/2)
   - Intents: reply,    │                 - orca terminal send / agent launch
     new instruction    │                       │
   - inbox, approvals   ◄──── APNs ─────────────┘
```

Rules carried over from the first draft, still true:

- **Push never depends on an open connection.** The daemon writes each event to its log, then sends it through APNs.
  The app catches up from the log when it opens.
- Code, files and agents stay on the Mac. The phone only carries short text.

Choices for a personal tool:

- **Transport: Tailscale.** The daemon listens only on the tailnet. No public endpoint, no relay, no pairing protocol.
  The app holds one device token in the iOS Keychain.
- **APNs straight from the daemon** with Dain's own key. No push server.
- **Daemon runtime: Bun + TypeScript**, the same stack as Omni.

## 8. Getting replies into sessions, and starting new ones

**Replies go in through Claude Code's own hooks, not through Orca.** (Changed 2026-11-14: Dain's sessions run as Orca
*chats*, and Orca's CLI can type only into terminals.)

- Callsign's **Stop hook runs with `asyncRewake`**: when a turn ends, it reports the turn, then waits in the
  background without blocking the session. When Dain's spoken reply arrives, the hook prints it and exits with code 2,
  and Claude Code wakes the idle session with it ("The user replied by voice: yes, upload it"). Checked on the Mac mini
  on 2026-11-14 in a terminal session; still to check inside an Orca chat (V5).
- This works the same in Orca chats, Orca terminals and plain terminals, because it's Claude Code itself.
- If Dain types at the desk first (`UserPromptSubmit`), the waiting hook steps aside and a spoken reply still queued
  for that session is dropped. A reply that finds nobody listening waits 10 minutes, then Dain hears that it didn't
  get through.
- The `SessionStart` hook hands each session the voice-line instruction (§5), so nothing has to be added to
  `CLAUDE.md`.

**New sessions start through Orca**, so they show up as tabs at the desk:
`orca agent launch --agent claude --worktree path:<project folder> --prompt "<instruction>"`.

A session's callsign is its `Task:` name (§5), not the worktree or a number. A voice instruction seeds it from Dain's
own words until the session writes its own.

## 9. Language

- **Default: English** for speech recognition, voice lines and Siri phrases.
- **Korean** is the preferred option and is switched on in settings. That needs Siri set to Korean, voice lines asked
  for in Korean, and App Shortcut phrases localized in Korean.
- Phase 0 tests both. If Korean Siri replies or announcements don't work well, English stays the default.

## 10. Safety (personal scope)

- Reachable only on the tailnet; every request carries the device token; a revoked token is refused.
- High-risk approvals need the app plus Face ID, never voice (§4).
- Every announcement, reply and approval is written to the event log, which is the audit trail.
- Secrets: the APNs key and the device secret stay in `~/.callsign/` (mode 600); the phone keeps the secret in the iOS
  Keychain. Neither goes in the repo.
- Spoken text never includes secrets or full file contents; voice lines are short by design.

## 11. Phase 0: validate on the iPhone first

These checks run with the real daemon and app (both built on 2026-11-14), since the pieces they need are small.
How to run each one is in SETUP.md §5.

| # | Test | Passes when | If it fails |
|---|---|---|---|
| V1 | A communication notification from APNs, phone locked, AirPods in, Announce on | It's read aloud with the callsign as sender, in English and in Korean | Try the time-sensitive interruption level; if still silent, look at Siri reading the inbox on request ("Callsign, what's new?") |
| V2 | "Reply: …" to that announcement | The app's intent handler receives the text and the right sender | Fall back to Loop 2 phrasing ("Tell Callsign to answer Omni-2 …") |
| V3 | AirPods press-and-hold → Siri → App Shortcut with free text | The text reaches the app, in English and in Korean | Action Button as the main entry point |
| V4 | Action Button → the same intent | Works from the lock screen | Lock-screen widget |
| V5 | A spoken reply wakes an idle session through the `asyncRewake` Stop hook | The session carries on with the reply. **Passed in a terminal session (2026-11-14); Orca chat still to check** | `orca terminal send` for terminal sessions; `claude -p --resume` for the rest |
| V6 | A Claude Code hook → daemon → APNs, end to end, phone on cellular | Announcement arrives within about 10 seconds | Check the APNs response codes and the tailnet |

**Exit:** V1, V2, V5 and V6 pass. Then the core loop is real.

## 12. MVP

**In:**
- The daemon: hooks in, event log, callsign map, voice line plus speak policy, APNs out, replies in through the Stop
  hook, new sessions through Orca.
- The iOS app: push registration, Notification Service Extension (sender = callsign), reply intent, new-instruction
  App Shortcut, Action Button, an inbox, approval screen with Face ID, settings (language, quiet hours, callsigns).
- The voice-line instruction for Claude Code.
- One adapter: Claude Code inside Orca.

**Out (for now):**
- Push-to-talk and Apple's PushToTalk framework: they can't start from AirPods, so they don't give hands-free.
- Remote desktop, diff viewing, a chat UI (Remote Control and Happy do these).
- Relays, pairing, multi-user, App Store release.
- Other agent runtimes (Codex and others) and an always-listening mic.

**MVP is done when:** the round trip at the top of this plan works, phone locked, on cellular. Dain gives an
instruction by voice while out and hears it acknowledged. The Mac mini at home does the work, and the AirPods say
which task finished and what's left. Dain answers by voice and the same session carries on. No touch on the phone at
any point. Then Dain uses it on real work for a week.

## 13. Roadmap

1. **Phase 0:** validate V1–V6 (§11).
2. **Phase 1, the core loop:** hooks → announce → reply → Orca. Voice lines. Inbox.
3. **Phase 2, starting work:** Siri and the Action Button for new instructions, new sessions through Orca, callsign
   management.
4. **Phase 3, approvals:** the permission-hook flow, risk levels, Face ID.
5. **Phase 4, polish from a week of use:** speak policy tuning, merging events, quiet hours, Korean.
6. **Later, if it proves itself:** open-source it; add an adapter interface (Codex and others) and an optional relay
   for people without Tailscale.

## 14. Risks

| Risk | Mitigation |
|---|---|
| Siri won't reply to a third-party app's announced notification on iOS 26 (sources are partly from 2019) | V2 tests it first; fallback phrasing through App Shortcuts |
| Korean Siri handles free text poorly | English default; Korean as an option |
| Too many announcements and Dain turns it off | Quiet-by-default policy, merging, a one-line voice format |
| A misheard reply goes to an agent | Siri reads the reply back before sending (leave "Reply without confirmation" off); high-risk never by voice |
| Orca's terminal handles or CLI change | Keep all Orca calls in one module; V5 is the regression test |
| The Mac mini is offline | The app shows the daemon's last heartbeat; a UPS if it matters |
| An App Store build gets rejected for using messaging features for an AI agent | Not a concern while it's personal; noted for open-sourcing |

## 15. Open questions

- Which permission prompts count as high-risk? Start from the list in §4 and adjust after a week.
- Should completed tasks with no question be spoken at all, or only sent to the inbox? Decide after a week of use.
- Should a long-running session give a spoken "still going" heartbeat? Off for now.

## Sources

- Apple Developer Forums, how PushToTalk can start a transmission: https://developer.apple.com/forums/thread/856176
- AirPods controls in iOS 26: https://9to5mac.com/2026/03/19/airpods-pro-now-have-10-hidden-controls-in-ios-26-heres-the-full-list/
- Announce Notifications with Siri: https://support.apple.com/102536
- SiriKit messaging: https://developer.apple.com/documentation/sirikit/messaging.md
- WWDC26, App Intents for Siri: https://developer.apple.com/videos/play/wwdc2026/343/
- Claude Code: start a session from the phone: https://pasqualepillitteri.it/en/news/12249/claude-code-start-session-from-phone
- Happy: https://github.com/slopus/happy
- airpod-responder: https://github.com/tristanheilman/airpod-responder
- Earshot: https://github.com/epavanello/earshot
