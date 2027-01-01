<p align="center"><img src="docs/images/glyo-icon.png" width="128" height="128" alt="Glyo icon"></p>

<h1 align="center">Glyo</h1>

<p align="center"><strong>Make your mouse feel at home on your Mac</strong><br>Free and open source, for macOS 14 Sonoma and later, on Apple Silicon and Intel.</p>

<p align="center"><a href="https://foreignerfromjupiter.github.io/glyo/"><strong>See it in action and download</strong></a></p>

---

Glyo is a small Mac app that lives in your menu bar. It makes your mouse wheel scroll smoothly, gives your extra buttons real jobs, and puts your apps around the pointer. It works with most mice, and best with advanced ones like the MX Master 3S.

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/buttons-dark.png"><img src="docs/images/buttons.png" alt="Glyo's window: a black MX Master 3S in the middle with a name and a job beside each part. Wheel: fast scrolling. Thumb wheel: zooms. Back: opens the ring. Thumb button: Mission Control" width="800"></picture></p>

## What it does

- **A window shaped like your mouse.** You see your mouse and what each part does. Click a part, or press it on the real mouse, and change it right there. Every change works right away, and one click takes it back.
- **Smooth scrolling.** Every step of the wheel becomes one smooth move that slows down gently. Fast flicks go further, slow ones stay precise. Pick a feel (Precise, Natural, Fast, No glide) or set speed, acceleration and glide yourself. Each mouse can have its own direction.
- **Buttons with real jobs.** Give an extra button something to do on a click, a double-click or a hold: Back and Forward, Mission Control, switching apps, media keys, a keyboard shortcut, a menu command, AppleScript, Shortcuts and more. Hold a button and drag to pan, zoom or switch Spaces. Hold a button and turn the wheel for volume, zoom or something else.
- **The action ring.** Hold a button and your apps and favourite actions open around the pointer. Move toward one and let go. The name of the one you're on stands in the middle. Rest on an app you have open, and its windows fan out.
- **Your pointer, your look.** Pick one of six arrows in three sizes, or put something around the Mac's own: a trail, clicks that show, a soft glow, a spotlight for presenting. All of it is off until you pick it. Made for macOS 27. On earlier versions, only some of the pointers change.
- **More from advanced mice.** On supported Logitech mice, such as the MX Master 3S and the G304, Glyo also handles the gesture button, wheel modes, the thumb wheel, sensor speed (DPI), report rate and battery level, over the HID++ protocol.
- **Volume over videos.** Point at a video in your browser and the wheel turns the volume. The thumb wheel, or scrolling sideways, skips back and forward, and pages through the rows on Netflix, YouTube and similar sites.
- **Different for each app.** Change the settings for one app, one mouse or one display, or turn Glyo off for a game. You can save what's different to a file and share it.
- **Most mice.** Glyo knows over a hundred mice by name. If yours isn't one of them, a one-minute setup learns its buttons. It leaves your trackpad and Apple mice alone.

## A closer look

**The wheel.** Click the wheel in the picture and Glyo moves in on it. Pick a feel, then set speed and glide, and try it right there.

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/scrolling-dark.png"><img src="docs/images/scrolling.png" alt="The Wheel page: the picture has moved in on the wheel of the mouse. Beside it are four feels (Precise, Natural, Fast, No glide), sliders for speed and glide, and a place to try the scrolling" width="800"></picture></p>

**Search in your own words.** Type "too fast" or "wrong direction" and Glyo takes you to the right place.

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/search-dark.png"><img src="docs/images/search.png" alt="Search in Glyo with the words scroll speed. The slider for how fast the page moves is right there in the results" width="520"></picture></p>

**The menu.** Your mice with their battery, and the two things you need most: pause Glyo for 15 minutes, an hour or until tomorrow morning, or turn it off in just one app. Glyo's icon turns red when a mouse is almost empty.

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/menu-dark.png"><img src="docs/images/menu.png" alt="Glyo's menu: an MX Master 3S at 50%, a G304 at 75%, a Magic Trackpad that Glyo leaves alone, then Pause, and Turn off only in Figma" width="300"></picture></p>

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

Glyo updates itself. You can turn that off behind the gear in its window.

If something ever goes wrong, press **⌃⌥⌘G** (Control, Option, Command and G) to pause Glyo at once. Hold **⌥** while opening it to start it paused.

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
