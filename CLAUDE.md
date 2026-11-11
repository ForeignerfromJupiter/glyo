# Glide: notes for Claude

Glide is a native macOS menu bar app (Swift 6, macOS 14+) that makes any mouse scroll and behave natively and unlocks Logitech hardware features over HID++. The full spec is `docs/PRD.md`. Read it before starting any milestone.

## Current milestone

**M6 Profiles and polish: planning, started Nov 12, 2026.** Scope: PRD M6 plus the action ring (decision below).
M5 passed on Nov 12, 2026 (M5 commit).
**Bug fixes in M5, checked by Ashik on Nov 12, 2026.** (1) **Stuck pointer during glides:** macOS moves the pointer to a posted scroll event's location, so `ScrollDriver` now stamps glide frames with the current pointer position (`currentPointerLocation`); dev check `-GlideCheckScrollLocation YES`. (2) **MX wheel mode:** `LogitechSession.apply` writes wheel mode/DPI/report rate only when the saved setting changes or the mouse (re)connects, so the wheel-mode button keeps its choice; `applyWheel` reads the wheel fresh (the MX sends no notification for that button while its wheel isn't diverted) and always writes the chosen mode. (3) **Glide + Logi Options+:** Options+ re-posts a diverted wheel as continuous scroll events with no phase and no HID sender; `TapSession` treats those (`isRepostedWheel`) as wheel ticks and smooths them. Options+ is now uninstalled on Ashik's Mac. The scroll recorder also saves source PID, userData and sender ID; dev arg `-GlideRecordScrollSeconds N` records from launch. Glide stands aside for Logitech HID++ while Options+ runs.
M5 decisions: templates are device files in `DeviceDatabase/Resources/templates/`; setup saves learned mice to Application Support/Glide/devices/ (same schema, they win over bundled files); learn mode reads raw HID values of that one mouse (`LearnMonitor`), never stored; buttons that send keystrokes get virtual numbers 27–31 plus `keyCode`, and the tap matches key events by (sender, key code) only for bound ones; HIDDiscovery now also matches keyboard interfaces, only for their sender IDs; diagrams are three-quarter line art drawn in code (`App/Visuals/MouseDiagram.swift`); writing the nickname to Logitech mice (0x0007) is not offered (write layout unverified). Dev launch arg `-GlideOpenSetup YES`. SIGTERM now quits cleanly. Settings redesign (Nov 11–12): every page uses `SettingsPage` + `EditorGroup`/`EditorRow`/`SoftSwitch`/`PillPicker` (in `App/Settings/ButtonEditor.swift`, `SettingsPage.swift`). On Buttons, opening a button hides the callout cards and docks `ButtonEditor` beside the mouse, joined by `EditorConnector` (anchor preferences). Devices puts Live activity and the signal path behind icon popovers. Opening Settings from the menu is deferred one runloop turn (macOS ignores activation while a menu tracks). Dev launch args `-GlideOpenButton N` (open that button's editor) and `-GlideSettingsHeight N` (taller window for screenshots).
M4 passed on Nov 9, 2026 (commit `034c37e`).
M4 decisions: diverted Logitech buttons become "virtual buttons" 24–31 (`VirtualButton`), posted as tagged mouse events at the HID tap from the HID++ input queue, so they reuse the whole M3 button pipeline; the tap never passes them to apps. The diverted thumb wheel becomes tagged line-scroll events the same way. Hi-res wheel mode is read but NOT offered (macOS would scroll ~15× too fast; needs per-device normalising first). G304 DPI/report rate may be overridden by its onboard profile (0x8100 host mode is v2). Protocol facts: `docs/hidpp-feature-notes.md`. Dev launch args: `-GlideSelfTest YES`, `-GlideCaptureHIDPP YES` (fixtures into Application Support/Glide/hidpp-captures), `-GlideOpenSettings Devices`.
M3 passed on Nov 9, 2026 (commit `38cd4e7`). M2 passed on Nov 9, 2026 (commit `565f88f`). No reference recordings exist yet, so "Natural" is uncalibrated; calibrate whenever Ashik records them.
Spaces swipe that follows the hand (dock-swipe emulation) is NOT built. Spaces left/right use the ⌃←/⌃→ fallback the PRD allows. Facts would have to come from public sources, never Mac Mouse Fix.

**Decision (Nov 9, 2026):** write our own HID++ transport and codec, with HID++ 1.0 and 2.0 and typed errors, from Logitech's public docs. LinearMouse and libratbag serve as fact references only, so nothing from them is copied.
The architecture was approved on Nov 9, 2026 (`docs/ARCHITECTURE.md`, including upgrades 1–7).

Milestones: M0 Skeleton → M1 Devices → M2 Scrolling → M3 Buttons and gestures → M4 Logitech → M5 Setup → M6 Profiles and polish → M7 Release.
**Decision (Nov 12, 2026):** the action ring moves from v2 into M6. Hold a chosen button and a ring of 4–8 actions opens around the cursor; move toward one and release (or click), release in the centre to cancel. There's a default ring plus per-app rings, edited in Settings with a live preview. It uses our own design (not Logitech's look), any existing GlideAction, and only public APIs (a non-activating panel at the cursor).
Build one milestone at a time. When a milestone is finished, stop and give Ashik a short manual test checklist, also kept in `docs/testing.md`. Don't start the next milestone until Ashik says it passed. Update this section each time a milestone starts or passes.

## Licensing and code reuse rules (verbatim from docs/PRD.md)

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

### Additions found during setup (not in the PRD)

These come from checking the repos on Nov 9, 2026.

- LinearMouse credits two more sources than rule 4 lists. Their notices are in `LinearMouse/ThirdPartyNotices/`:
  - **Mac Mouse Fix:** inspired its pointer speed / sensitivity code. Never copy LinearMouse's pointer-speed files (`LinearMouse/Device/PointerSchemeApplication.swift`, `UI/PointerSettings/*`, the pointer parts of `Device.swift`) without asking Ashik first.
  - **PermissionFlow** (MIT, © 2026 小弟调调): its drag-to-authorize permission guide (`UI/PermissionDragPanel.swift`, `UI/PermissionAppDragSource.swift`, `UI/SettingsWindowFollower.swift`). If we copy these, add PermissionFlow's notice too.
- LinearMouse ships files that its own ThirdPartyNotices doesn't mention. Don't copy them without asking Ashik:
  - `Modules/KeyKit/Sources/KeyKitC/CGSInternal/*.h`: zlib, © Alacatia Labs, and MIT, © CodaFi.
  - `Modules/PointerKit/Sources/PointerKitC/include/IOKitSPIMac.h`: BSD-2, © Apple, from WebKit.
- The Firefox autoscroll curve in LinearMouse is an independent reimplementation (MPL-2.0 behavior only, no Firefox code). It is still covered by rule 4.
- libratbag is MIT except `tools/check_scan_build.py` (GPL-2.0+). Never copy anything from libratbag `tools/`.
- Solaar is "GPL-2.0 or later". It is treated exactly like the GPL-2.0 row above.

### How copying works in practice

- Before copying or adapting any file over 200 lines, ask Ashik first.
- At the top of a copied file, keep the original copyright header and add:
  `// Adapted from <repo>/<path> @ <full commit hash>`
- Add an entry to `THIRD_PARTY_NOTICES.md` in the same change.
- Reference clones live outside this repo at `../glide-reference/` (read-only, never copy them into this repo wholesale):

  | Repo | Commit used |
  | --- | --- |
  | linearmouse | `93d38f1981427fde98ceca105c794dae32c58b7e` |
  | libratbag | `8235b5bb6032dea15901ab58a8218956f4494d08` |
  | Solaar | `e7304c4c451cc9bb4f206a914844525e67856a28` (reference only) |
  | mac-mouse-fix | `93ce9280cfe668a6c1a28681866a1f4604a4fcfa` (ideas only) |

  If a clone is updated, use that clone's new commit hash in any new notice.

## Module layout

An Xcode app target (`App/`) is generated from `project.yml` by XcodeGen. Never hand-edit `Glide.xcodeproj`; run `make project`. All logic lives in one local package, `Packages/GlideKit`, with one module per responsibility and Swift Testing tests per module.

Commands: `make project`, `make build`, `make run` (builds into `build/Glide.app` and launches it), `make test`, `make verify-signing`.

Device data lives in `Packages/GlideKit/Sources/DeviceDatabase/Resources/`: hand-written files in `devices/`, generated files in `devices/libratbag/` (`scripts/import-libratbag.py`), and vendor names in `vendors/` (`scripts/build-vendor-lists.py`). Every file is validated by `make test`.

Reading logs: use `/usr/bin/log` with the full path. In zsh, plain `log` is a shell built-in and silently does nothing.

Extra modules beyond the PRD list:
- `GlideModel`: shared value types that every module can use.
- `GlideRTSupport`: a tiny C target with lock-free atomics. It exists because `Synchronization.Atomic` needs macOS 15.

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

Private or undocumented macOS gesture APIs live only in `GestureEmulation`, behind a protocol and with a public-API fallback.

## Performance and safety rules

The real-time path is the event tap, the input pipeline and the output. It never waits on devices, disk or UI. Everything else feeds it settled data.

- **On the event tap thread, never allocate, take a lock or do IO.** That means no `Array`/`Dictionary`/`String` growth, no class instantiation, no closures that capture, no `print`/`os_log` with formatting, no file or HID access, no `DispatchQueue.sync`/`async`, no `await`.
- **One RT thread.** The event tap and (from M2) the display link both run on one dedicated thread with its own run loop. RT state is touched only by that thread, so it needs no locks.
- **Snapshots are passed lock-free.** The main thread publishes an immutable `RuntimeSnapshot` pointer into an atomic slot, and the tap adopts it at the start of the next event. The main thread keeps ownership and frees old snapshots once the RT thread has acknowledged the newer generation. The RT thread never retains, releases or frees snapshots. Nobody ever waits synchronously on the RT thread.
- **The RT thread talks back only through atomics** (counters and flags). The main thread polls them about once a second to log, update the UI and react.
- **The only allowed allocation on the RT thread** is creating outgoing `CGEvent`s, and only outside the tap callback: in the display-link tick (scrolling) or the ButtonDriver's work timer (replayed clicks, zoom events, freezing the pointer). The tap callback queues that work and may only change the current event in place (for example turning a drag into a button-down).
- **RT to main:** `ActionMailbox` (a lock-free single-producer ring) plus `dispatch_source_merge_data` to wake the main thread. Messages carry action numbers, and the main thread keeps the action tables of recent snapshots.
- **Known gap in the compile-time check:** calls into `ButtonRecognizer` (ActionEngine) are wrapped in `_unsafePerformance`, because Swift 6.4's check can't see into that module (ScrollEngine works; the cause is unknown). The recognizer is covered by its tests and by the benchmark tests instead.
- **Private API #2:** `CGEventCopyIOHIDEvent` + `IOHIDEventGetSenderID` (in `GlideRTSupport`, weak-linked) tell which mouse sent a scroll event. They're only called when some mouse has its own settings (`RuntimeSnapshot.needsSenderLookup`).
- **Writing for the `@_noLocks` check:** use structs and raw pointers rather than class references, `Unmanaged` with `_withUnsafeGuaranteedRef`, free functions rather than `Self.`/static methods, `@inlinable` for anything called across modules, and no `||`/`&&` whose right side touches `self` (its autoclosure retains it). Wrap OS calls known to be lock-free in `_unsafePerformance { }`, with a comment saying why.
- **The hot path is measured.** The tap callback stamps its timing into a pre-allocated ring buffer, the ⌥ debug menu shows p50/p99/max, and a benchmark test fails if p99 is 1 ms or more.
- Callback budget: under 1 ms at p99.
- Scroll output is driven by the display link (`CADisplayLink`/`CVDisplayLink`) and matches the display's refresh rate (60–120 Hz).
- All HID++ IO runs on its own queue. A timeout or a malformed reply never blocks the tap.
- If macOS disables the tap, re-enable it immediately and log it. If the tap thread stalls, pass events through unmodified.
  - The watchdog is a separate low-priority timer. If RT work has been busy for more than 250 ms, it disables the tap, which makes events pass through, and re-enables it once the RT thread recovers.
- **Safe mode:** after two launches in a row that never ran cleanly for 10 seconds, or when ⌥ is held at launch, Glide starts paused with profiles and HID++ writes off.
- **Crash-safe diverts (M4):** write a "diverts active" note before diverting. On launch, release whatever is listed there before doing anything else.
- The emergency off shortcut (default ⌃⌥⌘G) must always work, even with a broken profile.
- Never leave a modifier or mouse button logically held down after a crash or pause. Release every HID++ divert on quit, pause and crash recovery.
- Targets: idle CPU < 0.5%, active scrolling CPU < 3%, memory < 60 MB, cold launch < 1 s.
- Privacy: no telemetry and no logging of typed content. The only network call is Sparkle's update check, which can be turned off.

## Working with Ashik

- Ashik is a product designer, not a Swift engineer. Explain decisions briefly in plain words.
- Keep "needs your action" separate from "just for awareness".
- Sign every dev build with the same Apple Development identity (Ashik's Team ID) so Accessibility permission doesn't reset.
- Test devices: MX Master 3S (Bluetooth) and G304 (Lightspeed receiver). Logi Options+ will be uninstalled before M4.
- Write unit tests as you go for scroll engine math, HID++ packet encoding/decoding (recorded fixtures), profile resolution, device matching and device JSON schema validation.
