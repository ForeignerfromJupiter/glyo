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

## Measured on Ashik's Mac (Dec 4, first recording)

`docs/recordings/spaces-flicks-2026-12-04.jsonl`, from `scripts/record-gestures.swift`, macOS 27.2.1, built-in trackpad. It caught 12 dock swipes: 10 sideways (Spaces) and 2 up/down (Mission Control / App Exposé). Every one was a quick flick of 0.06–0.15 s; no slow or part-way swipe was caught.

- **Sequence:** one Began (phase 1), 5–14 Changed (phase 2) about every 10 ms, one Ended (phase 4). No Cancelled was seen. Every DockControl event is type 30 with HID type 23, field 136 = 1 and field 138 = 3. Field 134 repeats the phase (1, 2, 4).
- **Motion (123):** 1 = sideways, 2 = up/down.
- **Progress (124) is cumulative,** with its sign giving the direction. **Position X (125) carries the step since the last event**, and progress is the running sum of those steps (on Changed events they match to 4 decimals). For up/down, the step is in position Y (126) with the opposite sign.
- **Field 135 is progress again,** stored as the raw bits of a 32-bit float (0x3C7A… = 0.0153). It's not a set of flags.
- **Velocity (129 and 130)** is set only on Ended, with the same value in both, and it's in progress per second: for these flicks it was ±2.2 to ±4.3, while progress moved at 2–3.4 per second.
- **Direction once (115):** a single Changed event early in each swipe carries 4 (right), 8 (left), 1 (up, motion 2, negative progress) or 2 (down).
- **Where they ended:** these flicks ended at |progress| 0.13 to 0.46, well under 0.5. If they did switch Spaces (they alternated direction, as switching back and forth would), the Dock finished them because of their speed rather than their distance.
- **Companion events:** the trackpad also sends a steady stream of bare type-29 events, about every 8 ms, all through the gesture. They aren't one-per-DockControl pairs (none share a timestamp), so InstantSpaceSwitcher's 29+30 pairs are its own choice, not what the trackpad does.

## Measured on Ashik's Mac (Dec 4, second recording)

`docs/recordings/spaces-slow-2026-12-04.jsonl`: 6 sideways swipes, now with each DockControl event's serialized bytes (`raw`).

- **Cancelled exists and ends slow, short swipes.** Two swipes that crept to 0.03 and 0.08 over 0.4–0.8 s ended with phase 8 (Cancelled), velocity 0 or nearly 0. Every quicker swipe ended with phase 4 (Ended). So the sender decides between finishing and springing back, and tells the Dock which. For Glyo that means our own rule (distance or speed past a threshold → Ended; otherwise → Cancelled).
- Even the "slow" swipes moved at most 0.25 progress, so how much progress one full Space is remains unmeasured. It becomes a tuning constant for the live test.

**The macOS 27 payload (field 4205), decoded from the real trackpad's events.** It's stored in the serialized event as a 2-byte length (68 bytes on Began/Changed, 96 on Ended/Cancelled) followed by field number 0x106D. All little-endian:

| Bytes | Content |
|---|---|
| 0–7 | timestamp (same as CGEvent field 169) |
| 8–15 | sender ID (the trackpad's) |
| 16–23 | zero |
| 24–27 | number of IOHID events: 1, or 2 on Ended/Cancelled |
| first event, 40 bytes | size 40, type 23 (DockSwipe), options with the phase in the top byte (1, 2, 4 or 8 << 24), 0, step X and step Y as 16.16 fixed point **with the opposite sign of the CGEvent fields**, 0, 0, then UInt16 motion (1 sideways) and UInt16 flavor (3), then progress as 16.16, again with the opposite sign |
| second event, 28 bytes (Ended/Cancelled only) | size 28, type 9 (velocity), 0, 1 (a child event), velocity X and Y as 16.16 with the opposite sign, 0 |

Example (a Changed event with step 0.0019 and progress 0.0308): step X = 0xFFFFFF85 (−123/65536), progress = 0xFFFFF81C (−2020/65536).

So the payload carries the same numbers as the CGEvent fields, in a fixed layout. The two things left for the live test: whether the Dock accepts a payload with Glyo's own sender ID (or none), and how much progress is one Space.

## What's missing (why it isn't built)

1. ~~Progress units~~ **Partly answered:** progress is cumulative with per-event steps in 125 and velocity is per second (see above). Still open: how much progress a full Space is (probably 1.0, since the trackpad's flicks covered a quarter of that), which a slow full swipe will show.
2. **Streaming on macOS 27.** This Mac runs macOS 27.2.1. The recorder's getters can't read the raw IOHID payload (field 4205), so the recorder now also saves each DockControl event's serialized bytes (`raw`, base64). The next recording shows what the real trackpad sends there for every Changed event.
3. **Ending and springing back.** All 12 were fast flicks, so the slow case is unknown: how far you must drag to finish without speed, and whether letting go short of that sends Ended (with a small velocity) or Cancelled.
4. ~~Velocity units~~ **Answered:** progress per second, about ±2 to ±4 for a flick. The ±400 in InstantSpaceSwitcher is far beyond what the trackpad sends.
5. **A live test.** My dev build can't post events while your installed Glyo holds the permissions, so nothing here can be tried without disturbing your setup.

Points 1–3 need one more recording, this time slow.

## Next step (needs Ashik, about 2 minutes; the first run is done, a slow second run is next)

`scripts/record-gestures.swift` listens (never blocks or changes anything) to the gesture events your trackpad sends and writes their fields, one line per event:

```bash
swift scripts/record-gestures.swift 20 > ~/Desktop/gestures.jsonl
```

While it runs, swipe between Spaces with three fingers, all slowly (about a second each): one full slow swipe to the next Space, then one that goes half-way and comes back before you lift, then one that stops half-way and lifts there. If it says it couldn't listen, give Terminal Input Monitoring (System Settings → Privacy & Security) and run it again.

From that recording we read the progress units, how the end is decided, and the velocity scale. Then the build is:

- `GestureEmulation/DockSwipe.swift` behind the existing protocol: Began / Changed(progress) / Ended(velocity) / Cancelled, with the macOS 27 payload. Any code adapted from InstantSpaceSwitcher keeps its MIT header plus a `THIRD_PARTY_NOTICES.md` entry.
- Posting happens in the ButtonDriver's work timer (never in the tap callback), like zoom events today.
- Setting "Follow your hand (experimental)", off by default. If posting fails, or on macOS versions we haven't tested, Glyo falls back to ⌃←/⌃→.
- Unit tests for the event fields and the macOS 27 payload bytes (checked against the recording), then a live test on your Mac.
