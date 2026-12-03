# Overnight work, Dec 3–4, 2026

Ashik asked (Dec 3, 23:00 IST) for this list to be worked through while he sleeps, without waiting for him, and for the work to resume on its own if the usage limit runs out. A session cron job (every 20 min) re-reads this file and continues.

## Morning report (keep this current)

_Nothing finished yet._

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
| 1 | Homebrew: `brew install --cask` through a tap | todo |
| 2 | Per-mouse settings reach Logitech extra buttons (today they ignore device profiles: sender 0) | todo |
| 3 | Hi-res wheel mode, normalised per device so it doesn't scroll ~15× too fast (off by default) | todo |
| 4 | "Natural" feels like the trackpad: calibration tool, ready for Ashik's trackpad recording | todo |
| 5 | Spaces swipe that follows the hand (dock-swipe emulation, off by default, ⌃←/⌃→ fallback stays) | todo |
| 6 | Launch post drafts (Show HN, r/macapps), not posted | todo |

### 1. Homebrew

- Tap repo `ForeignerfromJupiter/homebrew-glyo` with `Casks/glyo.rb` (`auto_updates true`, since Sparkle updates it; `depends_on macos: ">= :sonoma"`; `zap` the Application Support folder and preferences).
- `brew install --cask foreignerfromjupiter/glyo/glyo` must install, `brew audit`/`brew style` clean where possible.
- `docs/releasing.md`: bump the cask's version and sha256 in each release; README install section mentions Homebrew.
- The official homebrew/cask repo needs a more-known project (notability); revisit after launch.

### 2. Logitech extra buttons per mouse

Today a diverted Logitech button is posted as a tagged event with sender 0, so the tap can't tell which mouse it came from and device profiles never apply to it. Give the posted event the mouse's identity (the RT side reads it without allocation) and pick the device variant from it. Unit-test the variant pick.

### 3. Hi-res wheel

The MX Master can report the wheel in 1/15-tick steps (0x2121). macOS treats each step as a whole line, so it scrolls ~15× too fast. Divert the hi-res wheel to HID++ (like the thumb wheel) and feed fractional ticks into ScrollEngine, divided by the multiplier. Setting per mouse, off by default. Unit tests for the normalising; live check only if it can be done without disturbing Ashik's installed copy.

### 4. Natural calibration

No trackpad recordings exist (all phased samples in `recordings/` are Glyo's own output). Build: a fitter that reads a trackpad recording (Settings → Scrolling → Playground → record "Trackpad gentle/hard flick") and prints the momentum decay, velocity gain and stop threshold; tests with synthetic data; a short "how to record" step for Ashik. Apply to "Natural" only once a real recording exists.

### 5. Spaces swipe that follows the hand

Public facts only (Apple headers, LinearMouse MIT sources, public write-ups). Lives in `GestureEmulation` behind the existing protocol, with the ⌃←/⌃→ fallback. Off by default ("Follow your hand (experimental)"). If no public source documents the event layout well enough, stop and write down what's missing instead of guessing.

### 6. Launch posts

`docs/launch/show-hn.md` and `docs/launch/r-macapps.md`: plain, honest drafts with what Glyo does, what's different, privacy, open source, the download and Homebrew links. Not posted.
