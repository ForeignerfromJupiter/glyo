# Glyo architecture

Status: **approved Nov 9, 2026.** Team `HVFYWZDVQH`, bundle ID `io.github.foreignerfromjupiter.Glyo`, git with one commit per passed milestone.

## Context

Before any app code exists, we agree on how Glyo is put together. The PRD sets what it must do and how fast it must be. This doc sets where code lives, which thread does what, and what we take from LinearMouse and libratbag. It ends with the exact scope of M0.

What the surveys of the reference repos changed (Nov 9, 2026):

- **LinearMouse is less copy-ready than the PRD assumes.**
  - Its reusable, Swift 6–clean parts are small:
    - the `HIDPP` package: transport, DPI and hi-res wheel (~810 lines);
    - `GestureKit` (~200 lines).
  - Everything else is in the app target and has two problems:
    - It is in Swift 5 mode, and its event tap takes locks and allocates memory on every event. That breaks our speed rules, so we write our own tap.
    - Its receiver and Reprog Controls code lives in one 6,050-line file. That's too big to adapt sensibly, so we write ours from Logitech's public HID++ docs and use LinearMouse only as a reference.
- **libratbag has no Lightspeed receiver IDs.** It also lacks every MX Master scroll feature (SmartShift, hi-res wheel, thumb wheel, unified battery). It's still the right source for the device list, DPI and the HID++ 2.0 base protocol.
- **Two licensing gaps in LinearMouse's own notices:**
  - Its `KeyKit` private headers are zlib/MIT, © Alacatia Labs / CodaFi.
  - `IOKitSPIMac.h` is BSD-2 © Apple, from WebKit.
  - We won't copy either without asking.

## The big idea in one picture

```
            ┌──────────────── Real-time thread ("RT thread") ────────────────┐
 mouse ──►  │ CGEventTap callback ──► ScrollEngine / ActionEngine state       │
            │        (reads the current Snapshot, never waits)                │
            │ Display-link tick (60–120 Hz) ──► posts scroll/gesture events   │
            └────────────▲───────────────────────────────▲────────────────────┘
                         │ new Snapshot (async message)  │ diverted button events
                         │                               │ (async message)
   ┌─────────── Main thread ───────────┐      ┌──────── HID++ queue(s) ──────────┐
   │ Menu bar menu, the window         │      │ Talks to Logitech mice/receivers │
   │ Profiles resolver, DeviceKit      │◄────►│ timeouts and retries live here   │
   └───────────────────────────────────┘      └──────────────────────────────────┘
```

In plain words:

- **One dedicated thread handles every mouse event and every frame of scroll output.** Nothing else ever runs on it, so it never has to wait for anything.
- **Everything slow lives elsewhere:** reading settings from disk, talking to the mouse over HID++, drawing UI.
- **Messages go one way.** The slow side builds a finished, read-only "Snapshot" of the settings that apply right now and drops it into the real-time thread's mailbox. The real-time thread picks it up between events.
- **Nothing ever blocks waiting for the real-time thread,** and it never blocks waiting for anyone.

## Repository layout

```
Glyo/
├── CLAUDE.md, THIRD_PARTY_NOTICES.md, LICENSE (MIT), README.md
├── project.yml                 # XcodeGen recipe → generates Glyo.xcodeproj (not committed)
├── Makefile                    # make project | build | run | test
├── Config/
│   ├── Base.xcconfig           # bundle ID, macOS 14, Swift 6, strict concurrency
│   ├── Signing.xcconfig.tpl    # template; Signing.xcconfig is git-ignored
│   └── Glyo.entitlements      # hardened runtime, not sandboxed
├── App/                        # the app target (thin: wiring + UI)
│   ├── GlyoApp.swift, AppDelegate.swift
│   ├── MenuBar/  Settings/  Permissions/  Setup/  Playground/
│   └── Resources/ (Assets, Info.plist)
├── Packages/GlyoKit/          # ONE local Swift package, one module per responsibility
│   ├── Package.swift
│   ├── Sources/<Module>/…
│   └── Tests/<Module>Tests/…
│   (device JSON, vendor lists and device.schema.json live in Sources/DeviceDatabase/Resources/,
│    so SwiftPM bundles them with the module)
├── scripts/                    # signing setup, libratbag → JSON converter, schema check
└── docs/  PRD.md  ARCHITECTURE.md  testing.md
```

**Why one package with many modules, not nine separate packages.** It's like a toolbox with labelled drawers instead of nine toolboxes:
- Each module still only sees the modules it's allowed to see.
- There's one manifest instead of nine.
- `swift test` runs every unit test in a few seconds without building the app.

**Why XcodeGen.** It's already installed on your Mac.
- Hand-edited `.xcodeproj` files are unreadable and cause merge conflicts.
- `project.yml` is ~60 readable lines.
- `make project` regenerates the Xcode project any time.

## Modules and who may use whom

| Module | What it does | May depend on | Runs on |
| --- | --- | --- | --- |
| `GlyoModel` *(new, small)* | Shared value types: device identity, control IDs, the Snapshot | nothing | anywhere |
| `HIDPP` | HID++ 1.0/2.0 packets, transport, feature discovery, per-feature APIs, receiver slots | GlyoModel | HID++ queue |
| `DeviceDatabase` | Bundled device + template JSON, matching, vendor names | GlyoModel | main |
| `DeviceKit` | IOHIDManager discovery, identification tiers 1–3, hot-plug, sleep/wake, which-device-sent-this-event | GlyoModel, DeviceDatabase, HIDPP | main + HID++ queue |
| `ScrollEngine` | Pure math: wheel ticks → phased scroll frames, presets, free-spin detection | GlyoModel | RT thread |
| `ActionEngine` | Trigger state machines (tap, double, long, chord, drag) → actions, layers | GlyoModel | RT thread (decide) / main (perform) |
| `GestureEmulation` | Builds the actual CGEvents: phased scroll, zoom, swipes, dock swipe + public fallbacks | GlyoModel | RT thread |
| `PointerEffects` *(new, Jan 2027)* | Pure math: how the light around the pointer moves | GlyoModel | main |
| `Profiles` | Schema, JSON store, resolver (global → app → device → display), import/export, builds Snapshots | GlyoModel, DeviceDatabase | main |
| `InputCore` | RT thread, event tap, display link, watchdog, Snapshot mailbox, emergency off | GlyoModel, ScrollEngine, ActionEngine, GestureEmulation | RT thread |
| App target | Menu bar menu, the one window (settings, permissions, setup, trying out), the ring, the light round the pointer | all of the above | main |

`GlyoModel` is the only addition to the PRD's list. Without it, modules would have to import each other just to share a "DeviceID" type, and that's how tangles start.

**Pure modules stay pure:** `ScrollEngine`, `ActionEngine`'s triggers, `Profiles`' resolver, `DeviceDatabase` matching and `HIDPP`'s packet encoding don't touch the OS. That's what makes them unit-testable with plain inputs and outputs, as the PRD asks.

## The real-time path rules, made concrete

These go into CLAUDE.md once approved.

1. **One RT thread.**
   - It's a dedicated `Thread` with top priority, running its own run loop.
   - The event tap and the display link both live on it, so scroll state is only ever touched by one thread. That means no locks are needed at all.
2. **Snapshots in, nothing out synchronously.**
   - The main thread builds an immutable `Snapshot` and sends it to the RT thread with a queued block.
   - The RT thread swaps it in between events.
   - Unlike LinearMouse, nobody ever does `performAndWait` against the RT thread.
3. **What "no allocation" means precisely.**
   - The tap callback never creates Swift objects, arrays or strings, never logs with formatting, and never takes a lock.
   - Engines keep fixed-size buffers that are created up front.
   - The display-link tick does have to create the outgoing `CGEvent`s; macOS gives no other way to post an event. That's the only exception, and the tick does nothing else that allocates.
   - **Old snapshots are freed off the RT thread.** When a new Snapshot arrives, the RT thread hands the old one back to the main thread to be freed, so even the clean-up never happens on the hot path. *(Upgrade 4)*
   - **Two guards enforce the rule, not just good intentions.** *(Upgrade 1)*
     - **Measured:** the tap callback stamps its start and end time into a fixed ring buffer, set aside at launch. A background reader turns those stamps into p50, p99 and max, shown in the hidden debug menu. A benchmark test fails if p99 goes over 1 ms.
     - **Compiler-checked where possible:** the hot functions carry Swift's experimental `@_noAllocation` / `@_noLocks` attributes, so the build fails if something allocates. If these attributes prove too strict or unstable in Swift 6.4, we drop them and the measurement remains the backstop.
4. **Display link, not a timer.**
   - macOS 14's `NSScreen.displayLink(target:selector:)` is a CADisplayLink, added to the RT thread's run loop.
   - It runs only while scrolling or momentum is active, so idle CPU stays near zero.
   - **It follows the pointer's screen.** *(Upgrade 3)* When the pointer moves to a display with a different refresh rate (for example a 120 Hz MacBook screen and a 60 Hz external one), the RT thread switches to that screen's display link between frames. The physics use real elapsed time, so the switch doesn't jump.
5. **Safety.**
   - If macOS disables the tap, re-enable it at once and log it.
   - A watchdog on a separate low-priority thread checks a heartbeat counter. If the RT thread stalls for more than 250 ms, it turns the tap off, so events pass straight through untouched. It turns the tap back on when the RT thread recovers.
   - Emergency off (⌃⌥⌘G) is a Carbon hot key on the main thread. That's independent of the tap, so it works even if the tap or a profile is broken.
   - On pause, quit or emergency off, the app releases any held buttons and modifiers and every HID++ divert.
   - **Crash-safe Logitech diverts.** *(Upgrade 2, built in M4)* Before Glyo takes over a button on a mouse, it writes a small "diverts active" note to Application Support, listing the device and control IDs. A clean release deletes the note. If the note is still there at the next launch, Glyo releases those diverts first, before doing anything else, so a crash can never leave the MX Master's gesture button dead.
   - **Safe mode.** *(Upgrade 6)* Each launch writes a "launching" marker and clears it once Glyo has run cleanly for 10 seconds. After two launches in a row that never cleared the marker:
     - the next launch starts paused, with every profile and HID++ write disabled;
     - it shows a notice explaining why, with a button to resume normally.
     
     Holding ⌥ during launch forces safe mode too.
6. **Which mouse sent this event?**
   - macOS has no public way to tell. The reliable way, which LinearMouse uses, is a small private CoreGraphics call that reveals the sender.
   - We isolate it in `DeviceKit` behind one function. If it ever breaks, Glyo falls back to "the last mouse that moved", which is correct for anyone using one mouse at a time.
   - *Awareness:* this is a second private API besides the gesture ones the PRD already flags.
7. **Glyo's own pointers (private API #3, Jan 2027).**
   - macOS has no public way to change the pointer in every app. Glyo uses four functions of the window server: `CGSMainConnectionID`, `CGSCopyRegisteredCursorImages`, `CGSRegisterCursorWithImages` and `CoreCursorCopyImages`. They're looked up by name while Glyo runs (`GestureEmulation/WindowServerPointers.swift`), behind the protocol `PointerPictureAccess`. If one is missing, or a picture doesn't read back the way it was written, the Mac's own pointers stay and the page says so.
   - **What macOS 27.2.1 does:** every pointer is registered as `com.apple.cursor.<number>` (the numbers are in `PointerKind`), but the arrow and the text bar are `com.apple.coregraphics.ArrowS` and `IBeamS`. Writing plain `Arrow` or `IBeam` changes nothing on screen, and reading those always answers with the `S` one. So Glyo writes one name for each of the 36 pointers and never the plain two. All 36 can be changed, in every size.
   - **A changed pointer stays when the app that changed it is gone.** So, as with the pointer's speed, the Mac's own pictures are saved first (`pointer-originals.plist`), and put back on pause, quit, SIGTERM, emergency off and in safe mode. After a crash or a force quit that happens at the next launch, right after the safe mode check and the pointer's speed. Until then Glyo's pictures stay on; logging out also brings the Mac's own back.
   - **What macOS registered since then stays.** A new pointer colour or a new display makes macOS register its pointers again. Those are newer than the saved ones, so Glyo leaves them (no mark, not Glyo's).
   - **Other versions of macOS.** The numbers were only checked on 27.2.1. Before the first change, a pointer that's known by a number must have the size and the tip it has there (`PointerKind.macs`, all of them may be bigger by the same amount). If not, it stays the Mac's own, and the page counts only what was changed. This isn't proof: 8 of the 34 numbered pointers have a size and tip nobody else has, the other 26 share theirs with one to five others (the six diagonal ones, for example), so two that changed places within such a group wouldn't be noticed. Try each version before promising it. On any macOS but 27 (`PointerKind.checkedOn`) only the ten pointers that no other one shares its size and tip with are changed (arrow, text bar, pointing hand and a few more); the rest stay the Mac's own until somebody has tried that version.
   - **Two Glyos at once** (the installed one and a debug build, which have their own folders): the second sees the first one's pictures, knows by the mark that they aren't the Mac's own, and has no originals. It changes nothing and says to log out, which is wrong then. If it does have originals from an earlier run, it takes the first one's look off at launch, and the first puts it on again within a minute. Only for developers, so it stays like that: don't pick an arrow in both.
   - **Glyo's pictures carry a mark** in their last eight pixels, so they can never be saved as the Mac's own.
   - Once a minute, and after sleep, a display change or another person's session, Glyo looks whether the pictures are still there, and puts them on again. After five times in a row it gives up and leaves the Mac's own.
   - The light around the pointer (`PointerEffects` for the movement, `App/Pointer` for the drawing) uses public API only: windows nobody can click, layers, and the display's own clock, which runs only while something moves. It reads the wheel's steps from counters the event path already had. Nothing was added to the event tap's thread.

## What we take from the reference repos, and when

| Milestone | From | What | Size | Plan |
| --- | --- | --- | --- | --- |
| M1 | libratbag `data/devices/*.device` | Vendor/product IDs and names → our JSON via a converter script | 124 small files | Generate, credit in notices |
| M1 | LinearMouse app code | Receiver product-ID list (Unifying/Lightspeed/Bolt) | ~40 lines | Adapt, credit |
| M2 | LinearMouse `GestureKit` | Scroll-phase and gesture companion events, zoom, navigation swipe | 6 files, ≤ 58 lines each | Copy/adapt with headers |
| M2 | LinearMouse `SmoothedScrollingEngine` | **Not copied.** We write our own trackpad-style physics; theirs is a timer-driven blend tuned to their presets | 650 lines | Ideas only |
| M4 | LinearMouse `Modules/HIDPP` | Transport, protocol constants, DPI, hi-res wheel, mock device for tests | 41–310 lines; 2 files over 200 | **Will ask you first** (HIDPPTransport 294, AdjustableDPI 310) |
| M4 | libratbag `hidpp20.c` | Feature constants, DPI and report-rate logic | reference + constants | Adapt specific functions, credit |
| M4 | Logitech public HID++ docs | SmartShift, thumb wheel, Reprog Controls V4, unified battery | — | Write from the spec |

## Signing and dev builds

- **Identity:** your existing "Apple Development" certificate, team **`HVFYWZDVQH`**, read from your keychain. Please confirm. It expires Aug 2027.
- **Bundle ID:** `io.github.foreignerfromjupiter.Glyo`, from your GitHub username, since you don't need to own a domain for it. Once Accessibility permission is granted it's tied to this ID, so we pick it once and keep it.
- Manual signing via the git-ignored `Config/Signing.xcconfig`. `scripts/setup-signing.sh` fills it in from the keychain.
- **How builds run:** `make run` always builds into the same place (`build/Glyo.app`) with the same signature. macOS then sees every build as the same app, so permissions survive rebuilds.
- Hardened runtime on, no sandbox (PRD). Developer ID and notarization come in M7.

## Language, tests and dependencies

- Swift 6 language mode with strict concurrency, everywhere.
  - The RT thread's state is marked as "only touched by the RT thread" in one place. The compiler checks everything else.
- **Tests:** Swift Testing (Apple's newer test framework) in `Packages/GlyoKit/Tests`, run with `make test`.
  - HID++ tests use recorded byte fixtures (JSON files of request/reply bytes), captured from your real mice in M4.
  - A JSON-Schema check of every device file runs in `make test`.
  - **HID++ fuzz tests** *(Upgrade 7)*: the packet decoder and reply matcher get thousands of random, truncated and corrupted reports. The test passes only if nothing crashes, nothing hangs past its timeout, and every bad reply turns into a clean error.

## Feel lab: tuning scroll against Apple's own curve *(Upgrade 5)*

"Feels native" is Glyo's main promise, so we measure it instead of tuning by gut feel.

1. **Recorder** (hidden debug menu, built in M0):
   - It saves raw scroll input to a JSON file in `~/Library/Application Support/Glyo/recordings/`.
   - Each entry has a timestamp, the deltas, phase and momentum phase, the device, and whether the input is continuous.
   - It records only scroll events, never keys, so it stays within the PRD's privacy rule.
2. **Reference recordings** (in M2, which you'll do with a short guide):
   - Trackpad flicks: slow, medium and fast.
   - MX Master: slow ratcheted scrolling and a free-spin flick.
   - G304: slow and fast scrolling.

   The trackpad glides live as plain numbers in `TrackpadGlideTests.swift` (the raw recordings stay on Ashik's Mac).
3. **Comparison tests:** the ScrollEngine replays each wheel recording, and the tests check:
   - total distance;
   - how long it takes to stop;
   - the shape of the slow-down curve, compared with Apple's trackpad momentum within agreed tolerances;
   - that a single slow tick always moves the same small distance.
4. **Curve view in the Feel playground:** our scroll curve is drawn over Apple's, so you can see the difference while tuning presets.
- **Third-party dependencies:** none until M7, when Sparkle 2 arrives. Launch-at-login uses Apple's own `SMAppService`.

## Version control (needs your OK)

The folder isn't a git repo yet. I'd like to set it up:

- `git init` with a `.gitignore`.
- One commit per finished milestone, made only after you've said it passed, so every milestone is a checkpoint you can roll back to.
- Pushing to GitHub happens only when you ask.

## M0 scope (Skeleton)

What you'll be able to install and try:

1. **Project:**
   - `project.yml`, `Makefile`, `Config/`.
   - `GlyoKit` with all ten modules as stubs. Each has one placeholder test so the wiring is proven.
2. **Menu bar app:**
   - No Dock icon (`LSUIElement`).
   - The menu has a Glyo status line ("Active" / "Paused" / "Needs permission"), Pause/Resume, Settings…, and Quit.
3. **Permission guide:**
   - A small window that lists Accessibility and Input Monitoring, each with a live ✓ or "Open System Settings" button.
   - It checks every second and moves on by itself when both are granted. No restart is needed.
   - It opens automatically on first launch and whenever a permission goes missing.
4. **Pass-through event tap:**
   - Runs on the RT thread.
   - Sees scroll, mouse buttons and drags, and changes nothing.
   - Re-enables itself after a timeout, and the watchdog passes events through if the thread stalls.
   - A hidden debug section in the menu (hold ⌥ while opening it) shows:
     - "events seen", "tap re-enables" and "watchdog pass-throughs";
     - **callback time p50 / p99 / max** *(Upgrade 1)*;
     - a **Start/Stop scroll recording** item *(Upgrade 5)*.
   - The display link isn't needed yet in M0. It arrives in M2, together with switching to the pointer's screen *(Upgrade 3)*.
5. **Emergency off:** ⌃⌥⌘G pauses everything, toggles back, and shows a brief notification.
6. **Safe mode** *(Upgrade 6)*:
   - It uses the launch marker, the two-crash rule, and ⌥-at-launch to force it.
   - It shows a notice with a "Resume normally" button.

   Snapshot hand-off and freeing old snapshots on the main thread *(Upgrade 4)* are part of the RT thread from day one, even though the M0 snapshot only holds "paused yes/no".
7. **Settings window:** a SwiftUI placeholder with sidebar sections (Devices, Scrolling, Buttons, Profiles, About) and "coming in M1–M6" text.
8. **docs/testing.md:** the M0 manual checklist.
9. **Unit tests:**
   - The tap-recovery state machine: disabled-by-timeout → re-enable; repeated failures → paused with a warning.
   - The watchdog's stall detection, using a fake clock.
   - The latency ring buffer and its percentile maths.
   - The safe-mode launch counter: a clean run resets it, and two failed launches trigger safe mode.
   - The recorder's file format, which must round-trip losslessly.
   - The tap-callback benchmark: p99 under 1 ms on a synthetic stream of 100k events.

**Not in M0:** any device detection, scrolling changes, button actions, HID++, profiles or launch at login. Those come in M1 onward, as in the PRD.

## How M0 will be verified

- **Automated:** `make test` (all package tests pass) and `make build` (the app builds and is signed with your identity; `codesign -dv` shows team HVFYWZDVQH).
- **Your manual checklist** (will be in docs/testing.md):
  - First launch shows the permission guide, and granting each permission flips it to ✓ live.
  - The menu bar icon appears and Pause/Resume works.
  - Scrolling and clicking behave exactly as before, in Safari, Finder and Figma.
  - ⌃⌥⌘G toggles pause, even while the settings window is focused.
  - Rebuild with `make run`: Accessibility permission is **not** asked again.
  - Quit and relaunch: no stuck buttons, and the trackpad is unaffected.
  - The ⌥ debug menu shows callback p99 well under 1 ms after a minute of normal use.
  - Record ~5 seconds of scrolling: a JSON file appears in the recordings folder, with no keystrokes in it.
  - Hold ⌥ while launching Glyo: it starts in safe mode, and "Resume normally" works.

## Upgrades over the first draft (approved Nov 9, 2026)

| # | Upgrade | Why | Lands in |
| --- | --- | --- | --- |
| 1 | Measured and compiler-checked hot path | "Under 1 ms" becomes visible and enforced, not assumed | M0 |
| 2 | Crash-safe HID++ diverts | A crash can't leave a Logitech button dead | M4 |
| 3 | Display link follows the pointer's screen | Correct timing on mixed 60/120 Hz setups | M2 |
| 4 | Old snapshots freed off the RT thread | Even clean-up stays off the hot path | M0 |
| 5 | Feel lab: record, replay, compare to Apple's trackpad | "Feels native" becomes a measurable test | Recorder M0, tests and curve view M2 |
| 6 | Safe mode after crash loops | A bad profile can never trap the user | M0 |
| 7 | HID++ fuzz tests | Glitchy receivers can't crash or freeze Glyo | M4 |

Considered and rejected for v1: a DriverKit driver (needs special Apple approval and a system-extension install step), writing the hot path in C (upgrade 1 enforces the same guarantee in Swift), and two processes (kept for v2; the snapshot/message boundary is where the split would go).
