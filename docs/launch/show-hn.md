# Show HN draft (not posted)

Notes for Ashik before posting:
- Post from your own account. A weekday morning US time (about 7–9 am Pacific) usually gets the most readers.
- Push the local commits first so the README's Homebrew line is live.
- HN readers will ask how it was built. Decide whether to keep the "How it was made" paragraph; being upfront usually goes over better than being asked.
- Stay in the thread for the first couple of hours and answer questions plainly. Don't argue about other apps.

---

**Title:** Show HN: Glyo – make any mouse scroll and behave natively on macOS (open source)

**URL:** https://github.com/foreignerfromjupiter/glyo

**Text:**

Hi HN. I'm a product designer, and I've used a mouse with my Mac for years. Scrolling a wheel on macOS always felt like a step down from the trackpad: jumpy lines instead of a smooth glide. The Logitech app I needed for the extra buttons was heavy and wanted an account.

Glyo is a small menu bar app that fixes both:

- Wheel ticks become smooth, trackpad-style scrolling with momentum. Presets (Precise, Natural, Fast) or your own speed, acceleration and glide.
- Extra buttons get real jobs: click, double-click, hold, or hold and drag (pan, zoom, switch Spaces). Hold a button and turn the wheel for volume or zoom.
- An action ring: hold a button, a ring of actions opens around the pointer, flick toward one. App bubbles fan out that app's windows and "New…" items.
- On Logitech mice, the gesture button, SmartShift, the thumb wheel, DPI and battery work over Logitech's HID++ protocol, without Logi Options+. Tested on an MX Master 3S (Bluetooth) and a G304 (Lightspeed).
- Per-app, per-mouse and per-display profiles. For example, turn it off for games.

Some details that might interest people here:

- The event tap runs on its own real-time thread that never allocates, locks or does IO. Settings reach it as immutable snapshots through an atomic pointer swap, and a test fails the build if the tap callback's p99 reaches 1 ms. Scroll output is driven by the display link, so it matches 60–120 Hz screens.
- Measured on my Mac: about 0.1% CPU idle, 1–1.5% while scrolling, 28 MB of memory.
- The HID++ code is written from Logitech's public feature docs, with recorded packet fixtures in the tests.
- Nothing leaves your Mac except Sparkle's update check, which you can turn off. No accounts, no analytics.
- If something goes wrong, ⌃⌥⌘G pauses it instantly, and it releases every held button and Logitech divert on pause, quit or crash.

It's free and MIT licensed. Install with `brew install --cask foreignerfromjupiter/glyo/glyo` or grab the notarized DMG from Releases. It needs macOS 14 or later, on Apple Silicon or Intel.

There are good apps in this space already (Mac Mouse Fix, LinearMouse, Mos, SteerMouse). I wanted one that put scrolling feel, buttons and Logitech hardware in one place, with a design I'd enjoy using.

How it was made: I designed it and wrote the spec. The code was written with an AI coding assistant, under rules I set (real-time constraints, tests for the scroll math and the HID++ packets, strict license rules for any borrowed code). I tested every milestone on my own mice.

I'd love feedback, especially on how the scrolling feels compared with your trackpad, and on mice it doesn't recognise. There's a "Report a problem" link in the app that opens a prefilled GitHub issue.
