# r/macapps draft (not posted)

Notes for Ashik before posting:
- Check the subreddit's current rules first (self-promotion, flair, whether a "Free" or "Open source" tag is required). Use the "Free" or "Open Source" flair if there is one.
- Attach 2–3 screenshots in this order: `docs/images/scrolling.png`, `docs/images/action-ring.png`, `docs/images/buttons.png`. A short screen recording of the action ring would do even better.
- Answer comments for the first few hours. People will compare it with Mac Mouse Fix and Mos: say what each does well rather than arguing.

---

**Title:** I made Glyo, a free and open-source app that makes any mouse scroll like a trackpad (plus Logitech buttons without Options+)

**Body:**

Hi r/macapps! I'm a designer, and I made Glyo because my mouse never felt at home on my Mac.

**What it does**

- **Smooth scrolling.** Wheel ticks turn into trackpad-style scrolling with momentum. Pick a preset or tune speed, acceleration and glide.
- **Buttons with real jobs.** Back/Forward, Mission Control, app switching, media keys, shortcuts, a menu command, Shortcuts. Click, double-click, hold, or hold and drag.
- **Action ring.** Hold a button and a ring of actions appears around the pointer. Flick toward one and let go. App bubbles show that app's windows and "New…" items.
- **Logitech without Options+.** Gesture button, SmartShift, thumb wheel, DPI and battery on supported Logitech mice (tested on the MX Master 3S and G304).
- **Video tricks.** In a browser, the thumb wheel seeks and the wheel over the player changes the volume. On Netflix and YouTube, sideways scrolling pages through rows.
- **Profiles** per app, per mouse or per display, for example off for games.

**The boring-but-important bits**

- Free, MIT licensed, code on GitHub.
- No account, no analytics. The only network call is the update check, and you can turn it off.
- Light: about 0.1% CPU idle and 28 MB of memory on my Mac.
- ⌃⌥⌘G pauses it instantly if anything feels off.
- macOS 14 Sonoma or later, Apple Silicon and Intel, notarized by Apple.

**Install:** `brew install --cask foreignerfromjupiter/glyo/glyo`, or download the DMG: https://github.com/foreignerfromjupiter/glyo/releases

It's version 1.0, so I'd really like to hear what works and what doesn't. If your mouse isn't recognised or a button does nothing, use "Report a problem" in Glyo's menu and it opens a prefilled GitHub issue.
