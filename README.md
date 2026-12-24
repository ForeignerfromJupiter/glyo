<p align="center"><img src="docs/images/glyo-icon.png" width="128" height="128" alt="Glyo icon"></p>

<h1 align="center">Glyo</h1>

<p align="center">Make any mouse feel at home on a Mac.<br>Free and open source, for macOS 14 Sonoma and later, on Apple Silicon and Intel.</p>

<p align="center"><a href="https://foreignerfromjupiter.github.io/glyo/"><strong>See it in action and download</strong></a></p>

---

Glyo is a small menu bar app. It makes a mouse wheel scroll the way a trackpad does, gives your extra buttons real jobs, and unlocks the hardware features of advanced Logitech mice.

<p align="center"><img src="docs/images/buttons.png" alt="Glyo's Buttons settings: a drawing of an MX Master 3S with each button labelled by what it does, such as Back opening the action ring" width="800"></p>

## What it does

- **Scrolling that feels native.** Every wheel tick becomes a smooth, trackpad-style scroll, with momentum and a gentle stop. Fast flicks go further; slow ticks stay precise. Pick a preset (Precise, Natural, Fast, No glide) or tune speed, acceleration and glide length yourself. Each mouse can have its own direction.
- **Buttons that do things.** Give any button a click, double-click or hold action: Back and Forward, Mission Control, app switching, media keys, keyboard shortcuts, a menu command in the app you're using, AppleScript, Shortcuts and more. Hold a button and drag to pan, zoom or switch Spaces. Hold a button and turn the wheel to change volume, zoom or anything else.
- **The action ring.** Hold a button and a ring of actions opens around the pointer: move toward one and let go. App bubbles fan out that app's windows, tabs and "New…" items.
- **More from advanced mice.** On supported Logitech mice (tested on the MX Master 3S over Bluetooth and the G304 over Lightspeed): the gesture button, SmartShift, the thumb wheel, DPI, report rate and battery level, over Logitech's HID++ protocol.
- **Video tricks.** In a browser playing a video, the thumb wheel (or a sideways scroll) seeks, the wheel over the player changes the volume, and on Netflix, YouTube and similar sites, sideways scrolling pages through rows.
- **Profiles.** Change settings for one app, one mouse or one display, or turn Glyo off for a game. Everything else follows your global settings. Profiles can be exported and shared.
- **Any mouse.** Glyo recognises over a hundred mice by name, and a one-minute setup teaches it the buttons of any other.

## A closer look

**Scrolling.** Pick a feel, then fine-tune speed, acceleration and glide while you watch the curve change.

<p align="center"><img src="docs/images/scrolling.png" alt="Scrolling settings with four presets (Precise, Natural, Fast, No glide), a speed curve, and sliders for speed, acceleration and glide length" width="800"></p>

**The action ring.** Choose the button that opens it, then arrange apps and actions around the ring. Drag bubbles to swap them.

<p align="center"><img src="docs/images/action-ring.png" alt="Action Ring settings showing a ring of eight bubbles, including Brave, Slack and Figma, around a centre that says Drag to swap" width="800"></p>

**Devices.** See every mouse Glyo found, how it was recognised, and try its buttons live on the drawing.

<p align="center"><img src="docs/images/devices.png" alt="Devices page listing an MX Master 3S over Bluetooth, with its drawing and details such as product ID and controls" width="800"></p>

## Install

With [Homebrew](https://brew.sh):

```sh
brew tap foreignerfromjupiter/glyo
brew trust --cask foreignerfromjupiter/glyo/glyo
brew install --cask foreignerfromjupiter/glyo/glyo
```

The second line tells Homebrew you trust Glyo's source. If your Homebrew doesn't know `trust`, skip that line.

Or by hand:

1. Download the latest `Glyo-x.y.z.dmg` from [Releases](https://github.com/foreignerfromjupiter/glyo/releases).
2. Open it and drag **Glyo** to **Applications**, then open Glyo from Applications.

The first time it opens, Glyo asks for two permissions and explains each one:
- **Accessibility**, so it can change how scrolling and clicks behave.
- **Input Monitoring**, so it can tell which mouse sent each event and read Logitech buttons.

Glyo updates itself. You can turn that off in **Settings → General**.

If something ever goes wrong, press **⌃⌥⌘G** to pause Glyo instantly. Hold **⌥** while opening it to start it paused.

## Privacy

- No accounts, no analytics, no telemetry. Nothing you type is ever read or logged.
- The only network request is the update check: Glyo fetches a small list of releases from GitHub Pages. You can turn it off.
- Settings stay on your Mac, in `~/Library/Application Support/Glyo`.

## Build from source

You need Xcode with Swift 6.4 or later, [XcodeGen](https://github.com/yonaskolb/XcodeGen) and an Apple Development certificate.

```sh
make run      # builds build/Glyo.app and opens it
make test     # unit tests, plus the real-time path check
```

Releases are made with `make release` (see [docs/releasing.md](docs/releasing.md)). The product spec is in [docs/PRD.md](docs/PRD.md) and the design in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Credits

Glyo adapts a few files from [LinearMouse](https://github.com/linearmouse/linearmouse) (MIT), uses device data from [libratbag](https://github.com/libratbag/libratbag) (MIT) and updates through [Sparkle](https://sparkle-project.org) (MIT). Every source and license is listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Glyo was called Glide during development.

## License

[MIT](LICENSE). Glyo is not affiliated with or endorsed by Logitech. Logitech and MX Master are trademarks of their owners, used here only to say what Glyo supports.
