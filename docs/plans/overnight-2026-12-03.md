# Overnight work, Dec 3–4, 2026

Ashik asked (Dec 3, 23:00 IST) for this list to be worked through while he sleeps, without waiting for him, and for the work to resume on its own if the usage limit runs out. A session cron job (every 20 min) re-reads this file and continues.

## Morning report (keep this current)

**Finished at 01:56 IST, Dec 4.** All seven items are done or written up. Seven local commits, nothing pushed, no release. Push when you're happy (`git push`); the README's Homebrew line goes live then.

Waiting on you (each is short):
1. Try the two Logitech changes on your MX (per-mouse buttons, Finer wheel steps). If they pass, they ship as 1.0.2.
2. Record two trackpad flicks in the Playground (Natural calibration).
3. Run the gesture recorder and swipe between Spaces (Spaces follows the hand).
4. Flip "Pointer acceleration" in System Settings once and back while I watch (pointer plan).
5. Pick 3–4 of the proposed features at the bottom of this file.
6. Read the launch drafts and decide on the AI paragraph.

- The usage limit paused work from about 23:40 to 01:35; the check-in picked it up again.
- **Logitech buttons now follow per-mouse profiles.** Before, a profile for one mouse never reached its Logitech buttons (gesture button, thumb-wheel touch, other diverted buttons): they always used the global settings. Now each one carries the mouse it came from. Covered by new tests; **not yet tried on the real mouse** (my test copy has no permissions while yours is installed). To try: make a profile for your MX Master 3S, give its gesture button a different action there, and press it.
- **Finer wheel steps (hi-res wheel), off by default.** Settings → Devices → your MX → Logitech hardware → "Finer wheel steps (experimental)". The wheel then reports each notch in 15 small steps, and Glyo's scroll engine counts speed in whole notches, so it's smoother at the same speed (not 15× faster). Volume/zoom layers and apps where Glyo is off still get one step per notch. Covered by tests; **not yet felt on the real wheel.** To try: switch it on, scroll slowly and quickly in a long page, try a flick, try the wheel over a video (volume), then switch it off. If the direction is backwards, tell me (Glyo applies your natural-scrolling setting itself here).
- **"Natural" calibration is ready; it needs your trackpad.** I built the measuring tool: it reads a trackpad recording and works out how Apple's glide slows down (its time constant), where it stops, and how much of your finger speed it carries on. It's checked against made-up flicks and against Glyo's own glide. Nothing about the feel has changed yet. **To do (5 minutes):** with a dev build or the installed Glyo, open Settings → Scrolling → Playground, record "Trackpad: gentle flick" and "Trackpad: hard flick" (flick a few times, let each glide stop). Then tell me; I'll copy `reference-trackpad-*.json` from `~/Library/Application Support/Glyo/recordings/` into the tests, read the numbers and tune Natural to match.
- **Spaces swipe that follows your hand: not built, on purpose.** Public sources (MIT/BSD, none from Mac Mouse Fix) only show how to make an *instant* Space switch, and your Mac runs macOS 27, which adds an extra check on fake swipes. Building the hand-following version now would be guessing. Everything known and missing is in `docs/spaces-swipe-notes.md`. **To do (2 minutes):** run `swift scripts/record-gestures.swift 20 > ~/Desktop/gestures.jsonl` in Terminal and swipe between Spaces with three fingers (slowly, part-way and back, then quickly). That recording fills the gaps.
- **Launch post drafts** are in `docs/launch/show-hn.md` and `docs/launch/r-macapps.md`, each with notes on timing and screenshots. Nothing was posted. One choice for you: the Show HN draft says the code was written with an AI coding assistant under your rules. Keep that paragraph or cut it.
- **Pointer speed and acceleration: plan written**, in `docs/pointer-acceleration.md`. Found on your Mac: macOS lets an app read and set pointer speed **per mouse** (System Settings has one slider for all), with Apple's public API and no extra permission. Proposed: per-mouse speed, Acceleration macOS/Off, then custom curves if macOS accepts them. Built from Apple's headers, libinput (MIT) and our own measurements, never Mac Mouse Fix. **To do (5 minutes):** I need to see what System Settings → Mouse → Advanced → "Pointer acceleration" changes. Tell me when you can flip it once and back.
- **Homebrew works.** `brew install --cask foreignerfromjupiter/glyo/glyo` installs 1.0.1 (tested into a scratch folder, then removed; your installed Glyo was untouched apart from being quit and reopened). The tap is a new public repo, `ForeignerfromJupiter/homebrew-glyo`; `brew audit` and `brew livecheck` pass. The README's new Homebrew line is committed locally and goes live when you push.

## Rules for tonight

- **Local commits on `main` only.** No push to `main`, no release, no 1.0.2. Ashik tests in the morning, then 1.0.2 ships with whatever passed. (The Homebrew tap is the one thing published: Ashik asked for "homebrew install", and a tap is its own repo.)
- **Anything that changes how the mouse feels ships off by default** (a setting Ashik turns on to try it), unless it's a pure bug fix.
- `make test` must pass before each commit. Keep the RT rules in `CLAUDE.md` (no allocation, locks or IO on the tap thread).
- Licensing rules in `CLAUDE.md`: facts from public sources, MIT code copied only with headers + notices, never Mac Mouse Fix.
- Don't run builds that would take over Ashik's installed `/Applications/Glyo.app` permissions. If a live check needs a running dev build, quit it afterwards and reopen `/Applications/Glyo.app`.
- Update the status column and the morning report after each item.

## Items

| # | Item | Status |
|---|---|---|
| 1 | Homebrew: `brew install --cask` through a tap | done (b81d347) |
| 2 | Per-mouse settings reach Logitech extra buttons (today they ignore device profiles: sender 0) | done, needs your test (see report) |
| 3 | Hi-res wheel mode, normalised per device so it doesn't scroll ~15× too fast (off by default) | done, needs your test |
| 4 | "Natural" feels like the trackpad: calibration tool, ready for Ashik's trackpad recording | done Dec 23: recordings measured, built as Scrolling → Slow-down → Trackpad |
| 5 | Spaces swipe that follows the hand (dock-swipe emulation, off by default, ⌃←/⌃→ fallback stays) | blocked on facts, needs your recording (docs/spaces-swipe-notes.md) |
| 6 | Launch post drafts (Show HN, r/macapps), not posted | done, for your review |
| 7 | Pointer speed and acceleration curves, in depth (Ashik, Dec 4 01:50) | plan written (docs/pointer-acceleration.md), needs your 5-minute check |

### 1. Homebrew

- Tap repo `ForeignerfromJupiter/homebrew-glyo` with `Casks/glyo.rb` (`auto_updates true`, since Sparkle updates it; `depends_on macos: ">= :sonoma"`; `zap` the Application Support folder and preferences).
- `brew install --cask foreignerfromjupiter/glyo/glyo` must install, `brew audit`/`brew style` clean where possible.
- `docs/releasing.md`: bump the cask's version and sha256 in each release; README install section mentions Homebrew.
- The official homebrew/cask repo needs a more-known project (notability); revisit after launch.

### 2. Logitech extra buttons per mouse

Today a diverted Logitech button is posted as a tagged event with sender 0, so the tap can't tell which mouse it came from and device profiles never apply to it. Give the posted event the mouse's identity (the RT side reads it without allocation) and pick the device variant from it. Unit-test the variant pick.

**Findings (Dec 3, 23:40), resume from here:**
- Posting: `DivertedEventPoster.button/drag/thumbWheelStep` in `Packages/GlyoKit/Sources/DeviceKit/DivertedInput.swift` tag events with `DivertedInput.buttonUserData` (0x474C_4944_4501, `GlyoModel/LogitechSettings.swift:84`). Called from `SessionInputRouter` (same file); one router per `LogitechSession` (`LogitechSession.swift:50`).
- Tap: `TapSession.handleButton` (`InputCore/TapSession.swift` ~line 354) sees `userData == buttonUserData` → virtual; `routeButton` picks the variant at otherMouseDown with `glyo_event_sender_id(event)`, which is 0 for posted events, so `RuntimeSnapshot.variant(sender:x:y:)` (`GlyoModel/RuntimeSnapshot.swift:248`) falls back to the global slot.
- Device identity: direct sessions use id = `DeviceAssembler.groupingKey(record)`; receiver slots use `LogitechProber.slotID(receiverKey, slot)` = "<key>-slotN". Device sender IDs come from `DeviceAssembler` (`sendersByKey[groupingKey(record)]`), the same keys.
- Plan: (a) `SessionInputRouter.Config.senderID: UInt64` (set under its lock); (b) `DeviceMonitor.rebuild()` pushes `[groupingKey: firstSenderID]` to the prober, which configures each session whose id == key or starts with key + "-slot"; (c) poster encodes it: userData = (0x5642 << 48) | (sender & 0xFFFF_FFFF_FFFF) ("VB" tag), keep accepting the old exact `buttonUserData` as sender 0; (d) TapSession: virtual = top 16 bits == 0x5642 or legacy value; for virtual events use the decoded sender instead of `glyo_event_sender_id`; (e) thumb wheel steps can carry it the same way later (scroll path currently skips sender lookup for `fromThumbWheel`); (f) tests: encode/decode round trip and that a virtual press from a profiled mouse picks that mouse's variant.

### 3. Hi-res wheel

The MX Master can report the wheel in 1/15-tick steps (0x2121). macOS treats each step as a whole line, so it scrolls ~15× too fast. Divert the hi-res wheel to HID++ (like the thumb wheel) and feed fractional ticks into ScrollEngine, divided by the multiplier. Setting per mouse, off by default. Unit tests for the normalising; live check only if it can be done without disturbing Ashik's installed copy.

### 4. Natural calibration

No trackpad recordings exist (all phased samples in `recordings/` are Glyo's own output). Build: a fitter that reads a trackpad recording (Settings → Scrolling → Playground → record "Trackpad gentle/hard flick") and prints the momentum decay, velocity gain and stop threshold; tests with synthetic data; a short "how to record" step for Ashik. Apply to "Natural" only once a real recording exists.

### 5. Spaces swipe that follows the hand

Public facts only (Apple headers, LinearMouse MIT sources, public write-ups). Lives in `GestureEmulation` behind the existing protocol, with the ⌃←/⌃→ fallback. Off by default ("Follow your hand (experimental)"). If no public source documents the event layout well enough, stop and write down what's missing instead of guessing.

### 6. Launch posts

`docs/launch/show-hn.md` and `docs/launch/r-macapps.md`: plain, honest drafts with what Glyo does, what's different, privacy, open source, the download and Homebrew links. Not posted.

### 7. Pointer speed and acceleration curves

Ashik's ask (Dec 4): handle pointer speed and acceleration "slowly and steadily", in more depth than today.
- **Never from Mac Mouse Fix** (its license allows ideas only; don't open its files or reuse its numbers). LinearMouse's pointer files are MMF-inspired: ask Ashik before copying any (CLAUDE.md).
- Sources: libinput's pointer acceleration docs and code (MIT: flat, adaptive, custom curves), Apple's published IOHIDFamily acceleration behaviour, and our own measurements.
- First step tonight (if time): read what Glyo does today, write `docs/pointer-acceleration.md` with the approach, settings and how we'll measure. Build only with tests; any change to how the pointer feels ships off by default.

## Proposals for Ashik to pick from (not building until he chooses 3–4)

1. Fix a double-clicking mouse (click debounce for worn switches).
2. Windows-style middle-click autoscroll.
3. Precision hold for any mouse (hold a button: the pointer slows for pixel work).
4. Snap windows with a mouse gesture (hold a button, flick to tile).
5. Low-battery warnings for mice.

