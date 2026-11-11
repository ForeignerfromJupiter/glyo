# Glide: Mac Mouse App PRD

Nov 9, 2026 · @Ashik

## Overview

Glide (codename, rename anytime) is a free, open-source macOS menu bar app that makes any mouse scroll and behave like it was designed for the Mac, and unlocks hardware features on Logitech mice that Logi Options+ hides or limits.

**Problem.** Mac scrolling with a mouse wheel feels coarse next to a trackpad. Brand software is heavy, brand-locked and limited: Logi Options+ only allows gestures on one button and offers no physics-level scroll tuning. Mos smooths ticks but does not feel native. Budget mice get no software at all.

**Goals**

- Scrolling that feels native: trackpad-grade momentum, bounce and deceleration from any wheel.
- Detect any connected mouse (Bluetooth, USB, Logitech receivers, generic dongles) and show only the options that mouse supports.
- Full control of Logitech MX Master 3S and G304 hardware features over HID++, so Logi Options+ can be uninstalled.
- A setup flow so simple a non-technical person maps an unknown mouse in under a minute.
- Public release on GitHub, notarized, MIT licensed, no copyright or license conflicts.

**Non-goals (v1)**

- Mac App Store distribution (event taps and Accessibility access rule it out).
- Keyboards, trackpads, or replacing Apple Magic Mouse touch behavior.
- RGB lighting, macros recorders, game profiles.
- Pairing mice to Logitech receivers.
- Telemetry or accounts of any kind.

## Platform, stack and distribution

Native Swift app, macOS 14 Sonoma and later, Apple Silicon and Intel, shipped as a notarized DMG from GitHub Releases.

| Area | Choice |
| --- | --- |
| Language | Swift 6, strict concurrency |
| UI | SwiftUI for settings, AppKit for menu bar item and floating panels |
| Input | CGEventTap (session level) for scroll, buttons, pointer; IOHIDManager for raw device input and identification |
| Logitech | Own HID++ 1.0/2.0 module over IOHIDDevice reports, Bluetooth and receivers |
| Project | Xcode project + local Swift packages per module, unit tests per package |
| Signing | Developer ID Application, hardened runtime, notarized with notarytool |
| Updates | Sparkle 2 (MIT) with EdDSA-signed appcast on GitHub Pages |
| Later | Homebrew cask |

**Permissions:** Accessibility (required, to modify events) and Input Monitoring (required, raw HID). No network entitlement beyond Sparkle's update check. Not sandboxed.

## Licensing and code reuse rules

Glide is MIT licensed and only copies code from MIT or BSD sources, each credited in `THIRD_PARTY_NOTICES.md`; GPL and custom-licensed projects are read for protocol facts only.

| Source | License | Allowed use | What to take |
| --- | --- | --- | --- |
| [LinearMouse](https://github.com/linearmouse/linearmouse) | MIT | Copy or adapt, keep MIT header + notice | HID++ transport, receiver routing, Reprog Controls V4 diverting, GestureKit (scroll phases, zoom, navigation swipe), smoothed scrolling engine, device matching ideas |
| [libratbag](https://github.com/libratbag/libratbag) | MIT | Copy or adapt, keep notice | Device database (vendor/product IDs, names), HID++ 2.0 constants, onboard profile and DPI logic |
| [USB ID Repository](https://linux-usb.sourceforge.net/usb-ids.html) | GPL-2.0+ or BSD-3, our choice | Bundle under BSD-3 with notice | Vendor ID to brand name for USB devices |
| Bluetooth SIG Assigned Numbers | Public list | Bundle | Company ID to brand name for Bluetooth devices |
| [Mac Mouse Fix](https://github.com/noah-nuebling/mac-mouse-fix) | MMF License (custom) | Ideas only, never copy | Feature inspiration, notes on macOS gesture changes |
| [Solaar](https://github.com/pwr-Solaar/Solaar) | GPL-2.0 | Reference only, never copy | Confirm feature IDs and behavior (SmartShift, thumbwheel) |
| [logiops](https://github.com/PixlOne/logiops) | GPL-3.0 | Reference only, never copy | Same as Solaar |
| Logitech HID++ 2.0 public feature docs | Published by Logitech | Implement from them | Function layouts for 0x2110, 0x2121, 0x2150, 0x1B04, 0x2201 |

**Rules for the build**

1. Every file copied or adapted from LinearMouse or libratbag keeps its original copyright header, plus a line naming the source path and commit.
2. Never open GPL or MMF files while writing the matching Glide file. Write from the public spec and our own notes.
3. No Logitech logos, product photos or brand fonts. Mouse illustrations are drawn by us. Device names are used only to say what is supported.
4. LinearMouse's own third-party notices (Firefox curve, libinput debouncer, yabai) carry over only if we copy the files they cover.

## Architecture and modules

One app process with a strict split: the real-time path (event tap, input pipeline, output) never waits on devices, disk or UI; everything else feeds it settled data.

&#91;embedded content: Glide architecture · real-time path highlighted\]

HID++ hands diverted Logitech buttons to Device Kit, which tags them with the device identity the profile resolver uses.

| Package | Responsibility |
| --- | --- |
| `InputCore` | Event tap lifecycle, re-enable on timeout, pass-through on stall |
| `DeviceKit` | IOHIDManager discovery, identification tiers, raw input for learn mode, hot-plug |
| `HIDPP` | Transport, feature discovery, per-feature APIs, receiver routing |
| `ScrollEngine` | Wheel input to phased scroll output, presets, free-spin detection |
| `ActionEngine` | Triggers (tap, double, long, chord, drag), actions, layers |
| `GestureEmulation` | Zoom, navigation swipe, dock swipe; public-API fallbacks |
| `Profiles` | Schema, store, resolver, import/export |
| `DeviceDatabase` | Bundled device and template JSON, vendor name lookup |
| `App` | Menu bar, settings, setup wizard, playground |

## v1 features with acceptance criteria

Ten features ship in v1; each is done when every criterion below passes on both test mice.

### F1. Device detection and identification

- Lists every connected pointing device with brand, model, connection type (Bluetooth, USB, Bolt, Unifying, Lightspeed, generic dongle) and battery when known.
- Tier 1: match vendor ID + product ID against the bundled device database.
- Tier 2: Logitech devices (direct or behind a receiver) are queried over HID++ for name and feature list, so unlisted Logitech mice still get the right options.
- Tier 3: unknown devices go to setup (see Setup and learn mode).
- Brand name from USB ID Repository (USB) or Bluetooth SIG company ID (Bluetooth). Budget brands that report a chip maker show that name until the user renames it.
- Apple Magic Mouse and trackpads are detected and left untouched by default.
- Hot-plug: connect, disconnect, sleep and wake are handled without restarting the app.

### F2. Trackpad-grade scrolling

- Wheel ticks become a continuous gesture with real scroll and momentum phases, so apps treat it like a trackpad: Safari rubber-bands, Maps and Figma pan natively.
- Free-spin aware: rapid tick bursts (MagSpeed free-spin) switch to a long flick glide; slow ratcheted ticks stay precise.
- Editable acceleration curve with presets: Precise, Natural (default), Fast, Mos-like (easing without momentum).
- Reverse direction per axis, per device, independent of trackpad natural scrolling.
- Modifier layers: hold a key for precision, turbo, or force horizontal.
- Accepts: a single slow tick moves a consistent small distance; a fast spin then release decelerates smoothly; scrolling the opposite way cancels momentum instantly; no stutter at 120 Hz ProMotion.

### F3. Thumb wheel

- Smooth horizontal scrolling with the same engine.
- Repurpose options: switch tabs, zoom, volume, brightness, scrub timeline, switch Spaces, undo/redo scrub.

### F4. Button mapping

- Triggers per button: tap, double tap, long press, chord (two buttons together).
- Actions: keyboard shortcut, system action (Mission Control, App Exposé, Launchpad, Show Desktop, Spaces left/right, Look Up, screenshot), open app, open URL, Apple Shortcut, AppleScript, shell command, media keys, middle click, back/forward.
- Only buttons that exist on the detected mouse are shown.

### F5. Click-and-drag gestures

- Any button can be a gesture button: hold and drag up/down/left/right for four actions, plus tap.
- Drag to pan: hold a chosen button and move to scroll freely in 2D, with momentum on release.
- Spaces swipe follows the hand with the real animation where macOS allows it, otherwise falls back to Control+arrow shortcuts.

### F6. Button + wheel layers

- Hold a button and scroll for: zoom (real pinch events), volume, brightness, tab cycling, undo/redo scrub, horizontal scroll.
- On MX Master 3S: thumb resting on the thumb wheel (touch sensing) can act as a layer modifier.

### F7. Profiles

- Global profile plus overrides per app, per device and per display. Most specific wins.
- App switch applies the matching profile within one frame.
- Disable Glide entirely for chosen apps (games, VMs).
- Import and export profiles as JSON.

### F8. Logitech hardware control

See Logitech HID++ support.

### F9. Feel playground

- A test surface inside settings: long scrolling list, canvas for pan and zoom, button press visualizer that lights up the pressed control on the mouse diagram.
- Changes apply live while the playground is open.

### F10. App shell

- Menu bar icon with: active device, battery, pause toggle, current profile, open settings.
- First-run permission guide that detects when each permission is granted, no restart needed.
- Launch at login (SMAppService).
- Device nickname: rename any mouse inside Glide; on Logitech mice that support it, optionally write the name to the mouse itself.
- Emergency off: a global shortcut (default Control+Option+Command+G) pauses all event handling.

## Setup and learn mode flow

A known mouse skips setup entirely; an unknown mouse picks the closest outline, then confirms each extra button with one press. Templates give the picture and expectations, presses confirm what each button actually sends, because identical-looking mice send different signals.

1. **Known mouse.** Show its diagram (drawn by us) and open settings. Done.
2. **Pick a template.** "Which looks most like yours?" Outline cards, with a best guess pre-selected from reported button count and brand:
   - Basic: left, right, wheel
   - Everyday: + 2 side buttons
   - Gaming: + DPI button on top
   - Productivity: side buttons + thumb wheel + gesture button
   - Ambidextrous: side buttons on both sides
   - MMO: side button grid
   - Mine's different: free learn mode (press buttons one by one, no outline)
3. **Confirm buttons.** Left, right and wheel click are pre-checked. Each extra button pulses on the outline: "Press this button." On press it turns to a green check and shows what was received (button 4, keystroke, vendor report). Wheels get prompts: "Scroll up a little", "Tilt the wheel left".
4. **Not detected.** "We can't see this button. Some buttons, like DPI, are handled inside the mouse." Options: Try again, Skip. Skipped buttons are marked hardware-only and never offered actions.
5. **Extra button found.** If a press doesn't match any button on the chosen template: "We found an extra button. This template fits your mouse better. Switch?" On Yes, swap to the template that fits and keep confirmed buttons. No manual dragging of buttons onto outlines.
6. **Name and save.** Pre-filled with detected brand and model, editable. Saved as a local device profile; can be exported to share with the community database.

**Interaction rules**

- Accent blue pulse means "press this", green check means "got it", red only means "couldn't detect". Every state also has a label and motion, never color alone.
- A press before its prompt is still caught, and the flow jumps ahead.
- Keystrokes sent by the mouse are attributed to that device, not the keyboard.
- Setup can be re-run any time from the device page.

## Logitech HID++ support

Glide talks HID++ 2.0 directly to Logitech mice over Bluetooth and through Bolt, Unifying and Lightspeed receivers, discovering features at runtime instead of hard-coding per model. Feature lists below come from Solaar's published device dumps for these two mice.

| Feature | ID | MX Master 3S | G304 | What Glide does | Ver |
| --- | --- | --- | --- | --- | --- |
| Device name | 0x0005 | Yes | Yes | Identify the model behind a receiver | v1 |
| Friendly name | 0x0007 | Yes | No | Write a user nickname to the mouse (verify write support first) | v1, if supported |
| Unified battery | 0x1004 | Yes | No | Battery level and charging state in menu bar | v1 |
| Battery status | 0x1000 | No | Yes | Battery level in menu bar | v1 |
| Reprog Controls V4 | 0x1B04 | Yes, 8 controls | No | Divert gesture button and SmartShift button (with raw XY) so they become mappable gesture buttons | v1 |
| SmartShift | 0x2110 | Yes | No | Free-spin / ratchet mode, auto-shift sensitivity | v1 |
| Hi-res wheel | 0x2121 | Yes | No | High-resolution mode, invert, optional divert for raw wheel input | v1 |
| Thumb wheel | 0x2150 | Yes | No | Divert for raw rotation plus thumb touch state; invert | v1 |
| Adjustable DPI | 0x2201 | Yes | Yes | DPI slider with device-reported steps | v1 |
| Report rate | 0x8060 | No | Yes | Polling rate 125 to 1000 Hz | v1 |
| Change host | 0x1814 | Yes | No | Map a button to Easy-Switch to another computer | v2 |
| Onboard profiles | 0x8100 | No | Yes | Host mode so the DPI button becomes mappable | v2, investigate |
| Wheel and XY stats | 0x2251, 0x2250 | Yes | No | Real usage stats from the device | v2 |

**Behavior rules**

- Discover by feature index at connect time; never assume an index.
- Apply settings on connect and on wake; the mouse forgets diverts when it reconnects.
- On quit, crash recovery or pause: release every divert so buttons work normally without Glide.
- Back up the device's original values before the first write and offer "Restore device defaults".
- Logi Options+ running at the same time: detect it and show one banner suggesting quitting it, since both will fight over diverts.
- Timeouts and malformed replies never block the event tap thread; all HID++ IO runs on its own queue.

## Device database format

One JSON file per model in `DeviceDatabase/devices/`, bundled in the app and open to community pull requests; user-created profiles use the same schema in Application Support.

```json
{
  "id": "logitech-mx-master-3s",
  "name": "MX Master 3S",
  "brand": "Logitech",
  "match": [
    { "transport": "bluetooth", "vendorId": "0x046d", "productId": "0xb034" },
    { "transport": "hidpp-receiver", "hidppName": "MX Master 3S" }
  ],
  "template": "productivity",
  "illustration": "productivity-large",
  "controls": [
    { "id": "left", "kind": "button", "cgButton": 0 },
    { "id": "right", "kind": "button", "cgButton": 1 },
    { "id": "middle", "kind": "button", "cgButton": 2 },
    { "id": "back", "kind": "button", "cgButton": 3 },
    { "id": "forward", "kind": "button", "cgButton": 4 },
    { "id": "gesture", "kind": "button", "hidppControlId": "0x00c3" },
    { "id": "smartshift", "kind": "button", "hidppControlId": "0x00c4" },
    { "id": "wheel", "kind": "wheel", "axis": "vertical", "freeSpin": true },
    { "id": "thumbwheel", "kind": "wheel", "axis": "horizontal", "touch": true }
  ],
  "hidpp": { "expectFeatures": ["0x1b04", "0x2110", "0x2121", "0x2150", "0x2201", "0x1004"] },
  "source": "libratbag data/devices (MIT) + manual verification"
}
```

- `controls` drive both the diagram hotspots and which options settings show.
- Control IDs above are illustrative: verify each against the live device during M4 and fix the file.
- A JSON Schema file validates every device file in CI.
- Templates (basic, everyday, gaming, productivity, ambidextrous, mmo) are device files without `match`, used by setup.

## Non-functional requirements, privacy and safety

Glide sits in the path of every mouse event, so it must never add felt latency, never trap the user, and never send data anywhere.

| Requirement | Target |
| --- | --- |
| Event tap callback time | Under 1 ms at p99; no allocation, locks or IO on the tap thread |
| Scroll output timing | Driven by CADisplayLink / CVDisplayLink, matches display refresh (60 to 120 Hz) |
| Idle CPU | Under 0.5% with mouse still |
| Active CPU | Under 3% while scrolling continuously |
| Memory | Under 60 MB resident |
| Cold launch to active | Under 1 s |

**Safety**

- If macOS disables the tap (timeout or user input), re-enable it immediately and log it.
- Watchdog: if the tap thread stalls, pass events through unmodified rather than dropping them.
- Emergency off shortcut always works, even with a broken profile.
- Never leave a modifier key or mouse button logically held down after a crash or pause.
- Release all HID++ diverts on quit.

**Privacy**

- No telemetry, analytics or accounts. The only network call is Sparkle's update check, which can be turned off.
- Keystrokes are never stored or logged; learn mode keeps only the device-to-button mapping.
- Logs stay on device and contain no typed content.

**Accessibility**

- Settings fully usable with VoiceOver and keyboard; diagrams have text alternatives.
- Respects Reduce Motion (no pulsing; static highlight + label instead).

## v2 roadmap

v2 widens brand support and adds power-user features once v1 is stable on both test mice.

- ~~Radial menu~~: moved into M6 as the action ring (Nov 12, 2026).
- **Easy-Switch button** (Change Host 0x1814) and **G304 DPI button** via onboard profile host mode.
- **Device stats:** real wheel and movement counters from the mouse; fun totals ("2.4 km scrolled today").
- **Gaming brand drivers:** SteelSeries, ASUS ROG, Glorious, generic Sinowealth-based mice, learning from libratbag (MIT). Razer only via an independent implementation.
- **Community device database:** one-tap "share this profile" that opens a prefilled GitHub pull request or issue.
- **Custom pointer acceleration curve** or fully linear pointer.
- **Click repair:** debouncing for worn switches that double-click.
- **Auto-scroll** (middle-click scroll) and **focus follows mouse**.
- **Cursor tools:** jump cursor between displays, snap to default dialog button.
- **Profile sync** through iCloud Drive.
- **Receiver pairing** for Bolt and Unifying.
- **Magic Mouse extras** (middle-click tap) through Apple's private multitouch framework, only if it proves stable.

## Risks and flags

The biggest risk is private macOS gesture APIs changing under us; everything that depends on them is isolated with a public-API fallback.

| Risk | Type | Mitigation |
| --- | --- | --- |
| Spaces and Mission Control swipe emulation uses undocumented event fields; Mac Mouse Fix notes macOS 27 already changed how dock swipes work | Awareness | Isolate in one `GestureEmulation` module behind a protocol; fallback to keyboard shortcuts; test on every macOS beta |
| Logi Options+ fighting over diverts and scroll | Action (user) | Detect it, show one banner; Ashik uninstalls it for testing |
| HID++ control IDs or feature behavior differ by firmware | Awareness | Runtime feature discovery; verify device files against live mice |
| Budget mice report chip maker IDs, not brand | Awareness | Setup flow + rename; community database |
| Accessibility permission resets when signature changes during development | Awareness | Sign every dev build with the same Apple Development identity |
| Copying from GPL or MMF code by accident | Action (build) | Reuse rules in Licensing section; CLAUDE.md repeats them; review THIRD\_PARTY\_NOTICES before each release |
| Trademark: implying Logitech endorsement | Awareness | No logos or photos; "Works with" wording only. Not legal advice |

## Milestones and test plan

Eight milestones, each ending in something Ashik can install and feel; no milestone starts until the previous one passes its manual check.

1. **M0 Skeleton:** Xcode project, local packages, menu bar app, signing, permission guide, emergency off, pass-through event tap.
2. **M1 Devices:** detection, identification tiers 1 and 2, device list UI, hot-plug, receivers.
3. **M2 Scrolling:** trackpad-grade engine, free-spin detection, presets, reverse, thumb wheel smoothing, feel playground (scroll part).
4. **M3 Buttons and gestures:** mapping triggers and actions, click-and-drag gestures, drag to pan, button + wheel layers.
5. **M4 Logitech:** HID++ module, diverts, SmartShift, hi-res wheel, thumb wheel touch, DPI, battery, report rate, restore defaults.
6. **M5 Setup:** templates, learn mode, rename, device diagrams.
7. **M6 Profiles and polish:** per app/device/display, import/export, the action ring (moved from v2 on Nov 12, 2026), accessibility, performance targets.
8. **M7 Release:** notarized DMG, Sparkle, README, THIRD\_PARTY\_NOTICES, GitHub Release.

**Test matrix**

| Device | Connection | Must pass |
| --- | --- | --- |
| MX Master 3S | Bluetooth | All of F1 to F10, all HID++ rows marked MX Master 3S |
| G304 | Lightspeed receiver | F1 to F7, DPI, report rate, battery |
| Built-in trackpad | Internal | Untouched by default |
| Any cheap USB mouse | USB cable or dongle | Detection, setup flow, scrolling, side buttons |

**Automated tests:** unit tests for scroll engine math, HID++ packet encoding and decoding (recorded fixtures), profile resolution, device matching and JSON schema validation. Manual checklist per milestone lives in `docs/testing.md`.

## Claude Code kickoff prompt

Save this PRD as `docs/PRD.md` in an empty folder, open Claude Code there, and paste the prompt below as the first message.

```text
We're building Glide, a native macOS menu bar app that makes any mouse scroll and behave natively on the Mac and unlocks Logitech hardware features over HID++. The full spec is in docs/PRD.md. Read it completely before doing anything else.

Setup, before any app code:
1. Clone these into ../glide-reference (read-only, never inside this repo):
   - https://github.com/linearmouse/linearmouse (MIT, may copy/adapt)
   - https://github.com/libratbag/libratbag (MIT, may copy/adapt)
   - https://github.com/pwr-Solaar/Solaar (GPL, protocol facts only, never copy)
   - https://github.com/noah-nuebling/mac-mouse-fix (custom license, ideas only, never copy)
   Confirm each license file matches the PRD's Licensing section and tell me if anything differs.
2. Create CLAUDE.md with: the licensing rules from the PRD (verbatim), the module layout, the performance rules (nothing that allocates, locks or does IO on the event tap thread), and the milestone we're on.
3. Create THIRD_PARTY_NOTICES.md. Every time you copy or adapt a file from LinearMouse or libratbag, keep its copyright header, add the source path + commit hash at the top, and add an entry to THIRD_PARTY_NOTICES.md. Ask me before copying any file over 200 lines.

How we work:
- Enter plan mode and propose the architecture and package layout first. Wait for my approval.
- Then build one milestone at a time, starting with M0. At the end of each milestone, stop and give me a short manual test checklist. Don't start the next milestone until I say it passed.
- Ask me for my Apple Developer Team ID and use the same Apple Development signing identity for every dev build, so Accessibility permission doesn't reset.
- My test devices: Logitech MX Master 3S over Bluetooth and Logitech G304 over its Lightspeed receiver. I'll uninstall Logi Options+ before testing M4.
- I'm a product designer, not a Swift engineer. Explain decisions briefly in plain words, and flag anything that needs my action separately from things that are just for awareness.
- Write unit tests for the scroll engine math, HID++ packet encoding/decoding, profile resolution and device matching as you go.

Start now with step 1.
```
