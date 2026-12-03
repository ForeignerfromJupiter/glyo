# Spaces swipe that follows the hand: notes (Dec 4, 2026)

**Status: not built. Blocked on facts, as the overnight plan's rule requires** ("if no public source documents the event layout well enough, stop and write down what's missing instead of guessing"). Spaces left/right keep the ⌃←/⌃→ fallback.

## What "follows the hand" means

On a trackpad, the Space slides with your fingers: drag halfway and the next Space is half on screen, let go early and it springs back. A mouse version would do the same while a button is held and the mouse moves sideways. macOS does this in the Dock, driven by private "dock swipe" gesture events. To make it from a mouse, Glyo has to post those events itself: one Began, a stream of Changed events whose progress follows the mouse, then Ended (or Cancelled).

## What public sources document

| Fact | Source | License |
|---|---|---|
| Private CGEvent field numbers: HID type 110, swipe motion 123, swipe progress 124, position 125/126, velocity 129/130, phase 132, scroll flag bits 135, zoom delta 139/140 | WebKit `Tools/TestRunnerShared/spi/CoreGraphicsTestSPI.h` (Apple) | BSD-2 |
| Event types: gesture 29, DockControl 30; phases began 1, changed 2, ended 4, cancelled 8 | same | BSD-2 |
| IOHID event type DockSwipe = 23 | Apple IOHIDFamily `IOHIDEventTypes.h` (open source) | APSL (facts only) |
| Recipe for an **instant** horizontal switch: each DockControl event (type field 55 = 30, HID type 23, motion 1 = horizontal) is posted together with a companion gesture event (type 29); Began, one Changed, then Ended with velocity ±400 | `jurplel/InstantSpaceSwitcher` `Sources/ISS/ISS.c` @ `2b883a995d1c81fbc6d75704372a6a0b546bb1ff`; same file as `joshuarli/iss` `iss.c` @ `13d5dfbba1aaf1e711ca8b6896e3b9b2680dc76e` | MIT / 0BSD |
| **macOS 27 and later** check synthetic dock swipes: every phase must carry a serialized raw IOHID payload (a "fluid touch gesture" record, plus a velocity record on Ended) appended to the event's serialized data as field 4205 | same | MIT / 0BSD |

Not used: `oomol-lab/dockswipe` (MIT) says its types come from Mac Mouse Fix's `TouchSimulator.h`, so it's off limits (CLAUDE.md: Mac Mouse Fix is ideas only). Nothing here came from Mac Mouse Fix.

## What's missing (why it isn't built)

1. **Progress units for a continuous drag.** The sources only post one Changed event with progress ±1. For a hand-following swipe we need to know what progress means (fraction of the screen width? points?) and how the Dock maps it, or the Space will move too far or too little.
2. **Streaming on macOS 27.** This Mac runs macOS 27.2.1. The sources show the payload for a three-event burst; it's unknown whether the Dock accepts dozens of augmented Changed events, and what the payload's progress should be for each.
3. **Ending and springing back.** How the Dock decides between finishing and springing back (progress past half? velocity?), and what a Cancelled sequence must contain, isn't documented.
4. **Velocity units** on Ended for a gentle release (the sources use ±400 to force the switch).
5. **A live test.** My dev build can't post events while your installed Glyo holds the permissions, so nothing here can be tried overnight without disturbing your setup.

Points 1–4 can be measured from a real trackpad swipe, so that's the next step.

## Next step (needs Ashik, about 2 minutes)

`scripts/record-gestures.swift` listens (never blocks or changes anything) to the gesture events your trackpad sends and writes their fields, one line per event:

```bash
swift scripts/record-gestures.swift 20 > ~/Desktop/gestures.jsonl
```

While it runs, swipe between Spaces with three fingers: slowly, part-way and back, then a full slow swipe, then a quick one. If it says it couldn't listen, give Terminal Input Monitoring (System Settings → Privacy & Security) and run it again.

From that recording we read the progress units, how the end is decided, and the velocity scale. Then the build is:

- `GestureEmulation/DockSwipe.swift` behind the existing protocol: Began / Changed(progress) / Ended(velocity) / Cancelled, with the macOS 27 payload. Any code adapted from InstantSpaceSwitcher keeps its MIT header plus a `THIRD_PARTY_NOTICES.md` entry.
- Posting happens in the ButtonDriver's work timer (never in the tap callback), like zoom events today.
- Setting "Follow your hand (experimental)", off by default. If posting fails, or on macOS versions we haven't tested, Glyo falls back to ⌃←/⌃→.
- Unit tests for the event fields and the macOS 27 payload bytes (checked against the recording), then a live test on your Mac.
