# Glyo: notes for Claude

Glyo is a native macOS menu bar app (Swift 6, macOS 14+) that makes any mouse scroll and behave natively and unlocks Logitech hardware features over HID++. The full spec is `docs/PRD.md`. Read it before starting any milestone.

## Current milestone

**All milestones done. M7 Release passed on Dec 3, 2026**, tested by Ashik on the installed 1.0.0 downloaded from GitHub. Published Dec 3 at https://github.com/foreignerfromjupiter/glyo (release v1.0.0, feed on `gh-pages`). Push only when Ashik asks.
**1.0.1 (Dec 3, published):** Request a Feature / Report a Problem (menu + Settings → General; `App/Support/Feedback.swift`, `App/Feedback/FeedbackView.swift`) open a prefilled GitHub issue form (`.github/ISSUE_TEMPLATE/bug.yml`, `feature.yml`; field ids `what-happened`, `idea`, `why`, `about`) or a `mailto:`. Glyo sends nothing itself. The email button shows only when `GLYO_FEEDBACK_EMAIL` (Config/Glyo.xcconfig) is set; it's empty until Ashik makes a separate address (never his personal one). `PermissionMonitor` checks every 15 s once both permissions are granted (was every second). Dev arg `-GlyoOpenFeedback problem|feature`. Ashik updated his installed 1.0.0 to 1.0.1 through Sparkle (Dec 3): **updates verified**. Measured on the installed 1.0.1 (Dec 3, `top` once a second): idle 0.0–0.1% CPU, scrolling 1.0–1.4% (only ~6 s of scrolling was captured), memory 28 MB footprint. All PRD targets met. Overnight Dec 3–4 (local commits, not pushed; report in `docs/plans/overnight-2026-12-03.md`): Homebrew tap `ForeignerfromJupiter/homebrew-glyo` (published); per-mouse profiles for Logitech buttons; Finer wheel steps (off by default); Natural calibration fitter (`ScrollEngine/TrackpadGlideFit.swift`, needs Ashik's trackpad recordings); Spaces-follows-hand blocked on facts (`docs/spaces-swipe-notes.md`, `scripts/record-gestures.swift`); launch drafts (`docs/launch/`); pointer plan (`docs/pointer-acceleration.md`). Dec 4: Spaces recordings decoded (`docs/spaces-swipe-notes.md`, incl. the macOS 27 payload layout); per-mouse **pointer speed and acceleration** built (Devices → Pointer: System setting / On / Off; `PointerTuner` writes only `HIDMouseAcceleration`, `HIDPointerAcceleration`, `HIDPointerAccelerationType`, the only keys a public HID client may set; journal + restore on pause, quit, emergency off and crash; findings in `docs/pointer-acceleration.md`). Custom curves are impossible without private API. Dec 4 (Ashik away, "run everything and fix"): 267 tests pass; the pointer tuner was run against the real HID event system (only the trackpad was connected, which accepts writes but ignores them) and now retries late services, writes only on change, gives up after 4 tries, and follows System Settings speed (`PointerServiceAccess`, fake-mouse tests); an independent review of Finer wheel steps found 8 issues, all fixed (layer/volume fractions, Glyo-off apps, horizontal modifier, speed after a pause and within one report, Options+ gives the wheel back, invert bit kept). Dec 5: Glyo's pointer "On" was checked live on Ashik's MX through `hidutil` (plain ×3 multiplier → macOS's table curve → restored exactly). **1.0.2 (build 3) published Dec 5**: notarized, GitHub release v1.0.2, feed on `gh-pages`, Homebrew cask updated. Ashik's System Settings had acceleration off at tracking speed 3, which made his pointer shake. Next: Ashik updates through Sparkle and runs the 1.0.2 checklist (`docs/testing.md`). Each later change ships as the next 1.0.x (`docs/releasing.md`, "Each release").
**1.0.3 (build 4) published Dec 23**: notarized, GitHub release v1.0.3, feed on `gh-pages`, Homebrew cask updated. Next: Ashik updates through Sparkle, picks a glide in Playground → Compare and runs the 1.0.3 checklist (`docs/testing.md`).
**Download page (published Dec 24):** https://foreignerfromjupiter.github.io/glyo/, from `site/`, plain HTML, on `gh-pages` next to `appcast.xml` (never touch that file). It reads the version and download link from the feed. The ring clip is a real recording: `scripts/recording/take.sh` with the debug-only `-GlyoDemoRing` (`App/Support/DevDemo.swift`: moves the pointer, posts no events, starts paused, shows no windows). Never name Logitech's own app in anything public (Ashik, Dec 24).
**1.0.4 (build 5) published Dec 24**: notarized, GitHub release v1.0.4, feed on `gh-pages`, Homebrew cask updated. Shipped on Ashik's word without the real-mouse checklist run on this build (Ashik's Mac still had 1.0.2). Next: Ashik updates through Sparkle and runs the 1.0.4 checklist (`docs/testing.md`).
**1.0.5 (build 6) published Dec 25**: notarized, GitHub release v1.0.5, feed on `gh-pages`, Homebrew cask updated. Shipped on Ashik's word, not tried with a real mouse first. Next: Ashik updates through Sparkle and runs the 1.0.5 checklist (`docs/testing.md`).
**Slow pointer moves (Dec 25):** Ashik found slow moves too slow on 1.0.4 (pointer On, speed 3, 3400 DPI). It's macOS's curve, not a Glyo change since 1.0.2; the advice was about 4000 DPI (figures in `docs/pointer-acceleration.md`). Ashik confirmed 4000 feels better (Dec 25).
**For 1.0.6 (Dec 25, local, not released; version not bumped):** Devices → Pointer shows a hint to raise Sensor speed (DPI) when Speed is at 3 and the sensor can go higher (`PointerPanel.pointsToDPI`). Checked on screen in three cases; 300 tests pass.
**New menu bar menu (Dec 31, branch `glyo-menu`, for 1.0.6; not tried with real mice):** version A, "Controls on top", chosen by Ashik. A line per device, then Pause and "Turn off, only in <app>"; no switches, "Open at Login" only in Settings.
- **Parts:** `MenuModel` + `MenuViews` (SwiftUI in two `NSMenuItem` views), `StatusMenuController`, `DeviceLines` (DeviceKit), `PauseLength`/`TimedPause` (GlyoModel), `MouseSwitch` (Profiles).
- **One mouse off:** clicking a mouse turns Glyo off for it (`GlyoSettings.offMice`). The last awake mouse can't be turned off. An off mouse that's alone is *lent* (`SettingsStore.lentMice`, never saved): on for now, off again when another mouse is back. Mice on one receiver switch together.
- **Red icon:** a mouse at 15% or less. Not Apple devices (no charging state from macOS).
- **What macOS needs in an open menu:** to change a drawn row's height, set `item.view` to nil and back (`itemChanged` only resizes the window). Behind each drawn button is a one-point row for the keyboard and VoiceOver; Return goes to the row's *view*, so `KeyRowView` takes first responder only while lit. A row's title sets the menu's width even when a view covers it.
- **Trying it:** `-GlyoMenu "<commands>"` (`App/Support/DevMenu.swift`, debug only) opens the menu with stand-in mice, clicks, types and takes pictures. Only run it while nobody uses the Mac: a real pointer changes the result.
- A pause isn't saved, so it ends if Glyo restarts.
**New app window (started Jan 1, 2027, branch `new-app`, for 1.0.6):** Ashik picked version A, "Point at the mouse", and said to build it. The mouse is the window: click a part and the picture moves in on it, "Whole mouse" goes back, Next (a picture of the real button) goes to the next part. Agreed drawings: `.akatsuki/app-3/`, motion `.akatsuki/app-motion/motion.md`, plan and what's left: `docs/plans/new-window.md`.
- **Part 1 done:** `App/Window/` and `WindowLogic` (GlyoKit): the whole mouse, every mouse shape, moving in, Next, the Wheel page, Undo. Only in debug builds with `-GlyoNewWindow YES`; Settings is still the window that opens. 381 tests. Not tried by hand with real mice yet.
- **Part 2 done (Jan 1, 2027):** every button with its jobs and the job picker, thumb wheel, button behind the wheel, pointer, the ring's page, Resume now, renaming a mouse; the menu bar menu has the same colours. A ring set for one mouse or one display now opens (tests only so far). 443 tests. Memory with the window open 55 to 71 MB, peaks about 85 (goal under 60). Seen only with stand-in mice and a locked screen: movement, real pointer and presses, writes to a real mouse, VoiceOver and the menu on real glass are still to check. Left: works in apps and displays, search, setup and checking a mouse, Glyo's own settings, pointer looks, the colours of the ring that opens on screen.
- **Colours** have names by role in `App/Window/WindowTheme.swift` only. Ashik chose Marigold (FFB014) in light and dark, and in light the same black mouse on white. Exact values: `.akatsuki/look-light/colours.md`. The purple goes. **Icon, not final:** a plain black mouse in flowing lines on the same orange, with the wheel in the background's orange (`.akatsuki/icon/src/wind`); Ashik still picks tilted or straight, brown or light lines, and the look-alike search isn't done.
- **Pointer looks (chosen, not built):** arrows Ink, Paper, Fold, Pebble, Glass, Signal; effects Thread, Clicks, Scroll, Glow, Spotlight, Lines; no shake of our own. Off until picked. Swapping the arrow needs private API (tested on macOS 27.2.1), so it goes behind a protocol and always gives the Mac's own arrow back.
- The new menu and the new window ship together, only when Ashik says so: don't release 1.0.6 on its own.
**What 1.0.5 has:** (1) a video that slides under a still pointer no longer takes the wheel from the page: `PageScrollRun` (InputCore) keeps scrolling until the page rests and the wheel pauses 0.8 s, or the pointer moves 24 pt. Switch: `GlyoSettings.mediaVolumeWaits`, "Finish scrolling the page first", on by default. (2) The fourth preset is now "No glide" (`ScrollPreset.noGlide`; the saved value stays `mosLike` so old and new files work). No other mouse app's name in the UI or docs (Ashik, Dec 24). (3) VoiceOver reads the percentage the scrolling sliders show. Reviewed; 300 tests pass. Notes in `docs/release-notes/1.0.5.md`, checklist in `docs/testing.md`.
**Regression round for 1.0.4 (Dec 24):** two code reviews plus tests over the whole app. Fixed, all present in 1.0.3: a second button during a pan froze the pointer; a release after an app switch was lost (`ButtonRecognizer.owns`, `InterruptedPressTests`); actions keep the snapshot generation of their press; Logitech buttons set only in a profile did nothing (`LogitechNeeds`); closing mouse setup could crash (`LearnMonitor` must cancel its HID manager); damaged settings were replaced by defaults (`GlyoSettings.load`, a copy is kept); site names went to the system log; a hung browser or music app could freeze Glyo (1 s AppleScript timeouts); plus pointer restore, stepping aside, row paging clicks, Safari in the ring, long feedback. Debug builds now use `Application Support/Glyo Dev`. Passed: 288 tests, thread and address sanitizers, 10 settings files, 34 page runs, Release build (it alone runs the no-lock check, so build Release after touching the tap). An independent review then found one blocker and four smaller bugs, all fixed and re-reviewed: a Logitech button held while an app switch gives it back now gets its release (`SessionInputRouter.release(control:)`); a lost release after a hold no longer blocks other buttons (`holdIsOpen`); every swallowed press swallows its release (`ButtonRecognizer.swallowed` mask, `forget`); key-button repeats after an app switch; Open at Login. 295 tests (plain, thread, address), 10 settings files, 34 page runs and the Release build pass. The new build rests at 0.06% CPU and 19 MB, in safe mode only; the installed 1.0.2 had 68 MB after 18 days with no leaks (`leaks`), so watch memory. **Left:** the 1.0.4 checklist with a real mouse.
**Clips and video drafts (Dec 24):** `scripts/recording/scroll/`, and `PAGE=Buttons scripts/recording/take.sh …` for settings pages (stand-in MX Master 3S from `DeviceMonitor.startWithDemoMouse`, debug only; settings from `buttons.json`). `scripts/video/` renders both videos frame by frame into `build/video/`. See `docs/launch/videos.md` for what's still a stand-in.
**Trackpad glide (Dec 23, in 1.0.3):** Ashik's Dec 4 trackpad recordings gave ten glides that all follow one curve: the faster the glide, the more slowly it loses speed (τ = 0.19 s + 2.6e-5 × (speed − 2500 pt/s), stops near 200 pt/s; about 1 point per event off, the old constant 0.42 s about 11). It's `GlideCurve.trackpad` (`ScrollParameters.useTrackpadGlide`), chosen in Scrolling → Feel → Slow-down; **Classic stays the default** until Ashik picks. Playground → Compare is a blind A/B; the version being tried lives in `SettingsStore.trialGlideCurve` and is never saved. Trackpad events' fixed-point field is lines (about a tenth of the points), so measure with `pointDelta`. The single-τ fitter (`TrackpadGlideFit`) was wrong and is gone; `TrackpadGlideTests` holds the engine to the recorded glides. Choosing a preset no longer clears the held-key settings.
**Debug builds are a separate app (Dec 23):** "Glyo Dev", `io.github.foreignerfromjupiter.Glyo.dev`, with its own permissions. Launching a debug build with the release's ID made the installed Glyo lose its access and showed Ashik the permission window again and again. `-GlyoSnapshot` runs never open that window. `make release-dry` still builds with the release ID: don't launch its app beside the installed one. Screenshots beside the running Glyo: use `-GlyoSupportFolder` with a `launch-state.json` of `{"consecutiveFailedLaunches":5,"launchPending":true}` (safe mode, so nothing is written to the mouse; with `launchPending` false Glyo starts normally, see `LaunchGuard`).
- **Switching from a dev build to the installed copy:** macOS keeps the dev build's permissions (same bundle ID, other signature). `tccutil reset Accessibility|ListenEvent|PostEvent io.github.foreignerfromjupiter.Glyo` clears them (done Dec 3; six stale entries each).
- **Signing setup (done):** Developer ID Application certificate made on the website from a CSR (Xcode misread the Account Holder role), valid to Dec 20, 2027. Apple refused every app-specific password (401), so the app is notarized by Xcode with its signed-in account (`Config/ExportOptions-DeveloperID.plist`, `-exportArchive` with `destination upload`, then `-exportNotarizedApp`). The DMG is Developer ID signed; it's notarized too only if a `glyo-notary` profile exists. If Xcode says "No Accounts", Ashik re-signs in (Settings → Accounts).
- **Sparkle key:** Keychain account `glyo` (`generate_keys --account glyo`); public key in `Config/Glyo.xcconfig`. Ashik exported a backup on Dec 3.
- **Commit emails:** history was rewritten on Dec 3 to GitHub's noreply address before the first push (the old history is kept at `refs/original-history/main`).
M7 decisions:
- **Renamed Glide → Glyo (Nov 19).** Glide, Drift and about 30 other names were taken by Mac or mouse apps; Ashik chose Glyo. Everything was renamed: app, bundle ID `io.github.foreignerfromjupiter.Glyo`, `GlyoKit`/`GlyoModel`/`GlyoRTSupport` (C functions `glyo_…`), types, logger subsystem, docs. Kept on purpose:
  - "glide" as a verb or the scroll setting (`ScrollTuning.glide`, "Glide length", "Glide after scrolling");
  - the event tag value in `glyoEventSourceUserData` (0x474C_4944_4500, "GLIDE" in ASCII);
  - the repo folder name on disk and `../glide-reference/`.
  - **Carry-over:** `AppPaths` copies `Application Support/Glide` to `…/Glyo` on first launch. Settings decode the old keys `glideOff` and `glideProfiles`, and `.glideprofile` files still import (tested).
  - A new bundle ID means the permissions, the login item and Automation are asked for again once.
- **Icon:** Ashik picked "Arc" from four rounds: a flat white mouse under one arc, on an indigo squircle. It's drawn in code by `scripts/make-icon.swift` (`appiconset` writes `App/Resources/Assets.xcassets/AppIcon.appiconset`). The menu bar mark (`App/MenuBar/MenuBarMark.swift`) is the same shape as a template image, dimmed while paused.
- **Version:** 1.0.0 (build 1). Release builds are universal (`ONLY_ACTIVE_ARCH[config=Release] = NO`).
- **Entitlements:** `Config/Glyo.entitlements` has only `com.apple.security.automation.apple-events`.
- **Dev launch args:** every `-Glyo…` one is now `#if DEBUG`. README screenshots: `-GlyoOpenSettings <Page> -GlyoAppearance light -GlyoSnapshot <file.png>` saves Glyo's own window and quits (`App/Support/DevSnapshot.swift`; no screen-recording permission needed). Frosted areas don't draw into it, so the Settings sidebar is hidden in that mode. Run the binary directly (`build/Glyo.app/Contents/MacOS/Glyo …`) after quitting the running Glyo.
- **Updates:** Sparkle 2.10.1 (SPM, `exactVersion`), wrapped by `App/Support/Updater.swift`.
  - Sparkle starts only when `GLYO_SPARKLE_PUBLIC_KEY` (in `Config/Glyo.xcconfig`) is set. In DEBUG it also needs `-GlyoFeedURL <url>`, so dev builds never update themselves.
  - Feed: `https://foreignerfromjupiter.github.io/glyo/appcast.xml` (a `gh-pages` branch).
  - Settings → General → Updates has the automatic-check toggle and Check Now; the menu has "Check for Updates…".
- **Release:** `make release` runs `scripts/release.sh`:
  1. Archive Release.
  2. Sign: Xcode's export signs everything with Developer ID (full release); the dry run re-signs Sparkle's helpers inside out, then the app, with Apple Development, `--options runtime` and `--timestamp`.
  3. Check the architectures, team, runtime, entitlement, version and update key.
  4. Make the DMG with `hdiutil`.
  5. Notarize through Xcode (see Signing setup above), staple and run `spctl`; the DMG also goes through `notarytool` when a `glyo-notary` profile exists.
  6. `generate_appcast` into `build/release`.
  - Apart from sending the app to Apple's notary service, the script never uploads; publishing is `gh release create` + the appcast on `gh-pages` (`docs/releasing.md`). `make release-dry` does the same with Apple Development and no notarizing; it passed Nov 20.
- **Docs:** `README.md`, `LICENSE` (MIT, © 2026 Ashik), `docs/releasing.md`, `docs/release-notes/1.0.0.md`. Sparkle's full LICENSE is in `THIRD_PARTY_NOTICES.md`. LICENSE and the notices ship inside the app, linked from Settings → General.
- **Verified Dec 3:** the real 1.0.0 build is notarized and stapled, and Gatekeeper accepts it from the DMG. **Not verified yet:** a real Sparkle update (needs a 1.0.1). README screenshots (Dec 3) come from `-GlyoSnapshot`.

**M6 Profiles and polish passed on Nov 18, 2026** (commit `7ad5ff3`; built Nov 12; ring fans, Back fix, video tabs, Add App and thumb-wheel seek Nov 13; row paging Nov 14; seek on any site and volume over the player Nov 15–17). Scope: PRD M6 plus the action ring (decision below).
M6 decisions:
- **Profiles.** `Profile`/`ProfileMatch`/`ProfileOverrides` live in `GlyoModel/ProfileSettings.swift`. Overrides store only what differs from Global. `GlyoSettings` is now version 2, with `profiles` and `ring`.
  - `ProfileResolver` layers global → app → device → display, field by field. Glyo-off from any layer wins.
  - `ProfileCompiler` turns the current app's settings into `RuntimeVariants`: at most 8 configs (device slot × display slot), with a shared action pool. Up to 32 senders and 4 display rects.
  - The tap picks a variant per scroll event and at otherMouseDown. That costs a few compares and no allocation; the benchmark covers 8 variants.
  - The frontmost app comes from `NSWorkspace.didActivateApplication`, and each app switch recompiles and publishes a snapshot.
  - Device profiles reach Logitech virtual buttons (Dec 4): `DivertedInput.buttonUserData(sender:)` puts the mouse's sender ID in the low 48 bits under a "VB" tag (`DeviceMonitor` → `LogitechProber.setSenders` → `SessionInputRouter.Config.senderID`), and `TapSession` uses it instead of the posted event's sender (0). Mice on one receiver share its sender, like their scroll events. The thumb wheel's sideways steps still use global settings.
  - Settings edits a profile through `SettingsStore.editingProfileID` (the "Editing:" switcher).
  - `.glyoprofile` import/export lives in `Profiles/ProfileTransfer.swift`. Risky actions (script, shell, app, URL, Shortcut) are listed on import and can be stripped.
- **Action ring.** `GlyoAction.actionRing` opens it. `ActionRingConfig` has 4–8 `RingSlot`s; each is an action, a "More" group, or a smart group (`SmartGroup`: under pointer, windows, clipboard, apps, now playing).
  - The UI lives in `App/Ring/`: a non-activating `NSPanel` at `.popUpMenu` level, polled at 120 Hz, with flick, group dwell and a pointer warp for `usesPointer` actions.
  - Releasing a hold sends `ActionMessage` layer 0xFF (`holdReleaseLayer`, from the recognizer's `.holdEnd`).
  - While the ring is open, the tap swallows wheel ticks (`RTShared.ringCapturesWheel`) and sends them as layer 0xFE (`ringScrollLayer`), which turns dials or moves the highlight.
  - Smart groups use only the Accessibility API, plus AppleScript to Music and Spotify. Clipboard history is kept in memory only.
- **Ring revision (Nov 12, after Ashik's test).**
  - Ashik found most bubbles "not working" and some unclear. The actions did fire; three bugs made it feel broken:
    1. Resting on More opened it, and the click then ran whatever bubble landed under the pointer. Now `pagePin` keeps the highlight empty and ignores clicks until the pointer moves 16 pt.
    2. "Under the pointer" took over whenever the app in front had a selection anywhere. Now it needs the pointer over the focused text element.
    3. Smart groups hit-tested after the ring was on screen, so they found Glyo's own panel. Now `SmartRing.capture(at:)` runs before the panel shows.
  - `SystemAction` gained named everyday actions (copy, paste, cut, undo, redo, tabs, minimize, full screen, last app, screenshot tools, emoji, lock screen), with plain titles, a `detail` line and a `group` for menus.
  - New default ring. An untouched earlier default upgrades on load (`upgradingEarlierDefault`).
  - The under-the-pointer page is now Copy, Search, Translate and Define; Speak and Ask ChatGPT were removed.
- **Fans (Nov 13, Ashik's idea).** Groups (More, smart groups) and app bubbles (`.openApp` slots) no longer swap the ring for a page: resting on one (`fanDwell` 0.3 s), or moving 16 pt past the ring, fans out a half circle beyond it (`RingGeometry.Fan`: up to 150°, 58 pt spacing, radius ≥ 96 pt; turns 15° at a time to stay on screen). Moving back inside the ring or onto another bubble folds it. Letting go on an app opens it. An app's fan is its standard windows (≤ 4, over AX) plus enabled File-menu items starting "New" with "Window"/"Tab" (`SmartRing.appFanItems`). Pages remain only for the under-the-pointer context page. The live panel is bigger than the ring (`RingView.panelDiameter`); only the ring itself is clamped on screen.
  - New default ring: apps at slots 0, 1, 7 (empty in the model), New tab, Reopen tab, Close tab, Show desktop, More (Emoji, Last app, Play/Pause, Mission Control, Lock screen). `SettingsStore` fills an untouched default once with `RingApps.suggested()` (default browser, then /Applications apps from the Dock). Copy/Paste/Undo left the default ring ("what am I copying?").
  - Ashik's ring is Brave, Slack, Figma. Checked on screen Nov 13: Brave fan (window, New Tab, New Window, New Private Window), outward pick, More fan, Last app runs.
- **Fixes from Ashik's Nov 13 test.**
  - Back leaked through the ring's button: a click that moved ≥ 14 pt became an "ordinary drag" and was passed to the app. `ButtonTriggers.keepsClickWhenMoved` (buttons ≥ 3, and any button whose click is the ring) keeps it a click.
  - App fans add a browser's video tabs (`BrowserTabs` over AppleScript, Chromium family incl. Brave/Comet, and Safari; four bulk Apple events), "Reopen…" items (File/History), any "New …" File item, and Figma's recent files (`FigmaRecents`, from Figma's own settings.json `sharedTabHistory`, opened via `figma://`). Automation permission is never prompted by surprise: until asked, the fan offers "Show <app> tabs" (`AEDeterminePermissionToAutomateTarget`). All in `App/Ring/AppFanExtras.swift`.
  - Settings → Action Ring → Apps card: Add App / remove. `ActionRingConfig.addingApp` fills an empty bubble, then grows the ring, then an "Apps" group, then any group with room; nothing moves.
  - Thumb wheel seeks in videos: `MediaContext` (App/Support) watches the frontmost browser's focused-window title over AX (`MediaSites`), or IINA/VLC. When a video is in front, `ProfileCompiler.compile(mediaContext:)` sets `thumbWheelLayer` and the new `horizontalWheelLayer` to `WheelLayer.seek` (code 7) unless the thumb wheel has its own job; the tap turns horizontal-only mouse ticks into layer messages, and the performer presses ←/→ (max one per 45 ms). Setting `GlyoSettings.mediaSeek` (default on). Ashik confirmed seeking works (Nov 13). Then (his ask) it seeks only on player pages: the title only gates; with Automation permission the front tab's URL decides (`BrowserTabs.frontURL`, `MediaSites.paths`: youtube /watch, netflix /watch/, hotstar /watch…), re-read every 1.5 s while a video site is in front (Netflix keeps one title). Without permission it falls back to the title. Scrolling → Per mouse has Allow buttons per open browser.
  - Row paging (Nov 14, Ashik's ask): Netflix/Hotstar/YouTube rows ignore sideways scrolling (checked: Hotstar trays are `overflow: hidden` Swiper strips with unlabeled buttons). On a video site's non-player page (`MediaContext.isBrowse`, needs the URL), `compile(browseRows:)` sets `WheelLayer.pageRows` (code 8, not in pickers: `WheelLayer.pickable`). `RowPager` (App/Support, own queue) hit-tests over AX, walks up to the smallest container under 900 pt with a previous/next `AXButton` (label, `AXDOMIdentifier`/`AXDOMClassList` words, or an unlabeled tall button at the row's edge) and presses it, one per 0.5 s. No row: posts a plain Glyo-tagged sideways scroll. Sets `AXManualAccessibility` on the Chromium browser once. First try (Nov 14): nothing paged, because the log showed Glyo only ever had the title (Automation never granted). Now `MediaContext.pageURL` reads the web area's `AXURL` over Accessibility first (no Automation needed), then AppleScript, then the title; it polls every 1.5 s on any video site. The log says which ("address by …"), and `RowPager` logs "Row paging: …" for each outcome. Second try (Nov 14): YouTube paged; Netflix took the AX press (result 0) but its row didn't move. Now `RowPager` checks 0.6 s later whether the card under the pointer moved; if not, it really clicks the arrow (posted left click, pointer warped back) and uses clicks for that browser from then on (`needsRealClick`). Ashik confirmed row paging on YouTube, Netflix and Hotstar (Nov 14).
  - Seek on any site (Nov 14, Ashik: Crunchyroll and embedded third-party players did nothing): Crunchyroll joined `MediaSites` (/watch/). For any other page in a supported browser, `MediaContext` reads the AX URL (polled every 1.5 s) and, once per URL and again at 3 s and 8 s, scans the window's AX tree off-main (`hasVideo`, ≤ 6000 nodes; each scan is logged) for a node with role description "video" or a known player class (video-js, jwplayer, plyr, artplayer, vilos…) at least 300×150 pt; found → seek. ←/→ reach a player in a cross-origin iframe only when it has focus. The page URL is the outermost AXWebArea above focus (clicking into a player's iframe made Glyo read the iframe's URL and drop the video, Nov 15). Ashik confirmed seeking on an anime site's embedded player and on Crunchyroll (Nov 17).
  - Volume over the player (Nov 17, Ashik's ask): with a video in front in a browser, the vertical wheel over the player turns the system volume (media keys, ≤ one step per 40 ms). The scan keeps the player's AX element (and the outermost AXWebArea to clip it); `MediaContext.trackPlayer` re-reads its frame every 0.25 s on its own queue and hands it to `InputController.setVideoRegion`, packed into one atomic (`RTShared.videoRegion`, four Int16s). The tap checks vertical-only ticks against it after held-button layers. Known video sites scan for the player too (only when the URL is read; title-only gets no volume). Player apps (IINA, VLC) are left alone; they already do volume on scroll. Setting `GlyoSettings.mediaVolume` (default on). Ashik confirmed it works (Nov 18). It then crashed Glyo (Nov 18, 00:32): the timer handler was written inside a @MainActor method, so it was main-actor isolated and trapped when run on the tracking queue. Closures that run off-main (DispatchSource handlers) must be built in a `nonisolated` function (`frameReader`).
- **Testing input end to end.** Debug builds take `-GlyoDrive "<commands>"` (`App/Support/DevDriver.swift`), which replays pointer and key input from inside Glyo (Glyo may post events; Claude's shell may not). The ring logs "Ring opens over …" and "Ring runs …".
- **Menu commands.** `GlyoAction.menuCommand(MenuCommand)` presses an app's menu item by its title path over AX. `MenuCommandPicker` reads live menus (`MenuNode.read`).
- **Polish.**
  - `SMAppService` login item (`App/Support/LoginItem.swift`).
  - The ⌥ menu shows CPU, memory and launch time (`PerformanceSampler`); launch time is also logged.
  - Animations go through `motion(_:)` (nil under Reduce Motion).
  - Measured Nov 12: launch about 225 ms (773 ms on the first run after a build), idle CPU about 0.2%, memory 19 MB. Scrolling CPU was measured on Dec 3 with Ashik scrolling by hand (1.0–1.4%); synthetic scrolls from Claude's shell can't reach Glyo (`CGPreflightPostEventAccess` is false).
- **For M7:** a notarized build uses the hardened runtime, so it needs `com.apple.security.automation.apple-events` for Now Playing (`NSAppleEventsUsageDescription` is already in Info.plist). No entitlements file exists yet.
- **Dev launch args.** `-GlyoOpenRing YES` shows the ring at launch. `-GlyoDumpMenus <bundle id>` logs that app's readable menu count. `-GlyoAppearance light|dark` forces the look. `-GlyoSupportFolder /path` uses a separate settings folder for demos and screenshots.
M5 passed on Nov 12, 2026 (commit `5b32ef2`).
**Bug fixes in M5, checked by Ashik on Nov 12, 2026.** (1) **Stuck pointer during glides:** macOS moves the pointer to a posted scroll event's location, so `ScrollDriver` now stamps glide frames with the current pointer position (`currentPointerLocation`); dev check `-GlyoCheckScrollLocation YES`. (2) **MX wheel mode:** `LogitechSession.apply` writes wheel mode/DPI/report rate only when the saved setting changes or the mouse (re)connects, so the wheel-mode button keeps its choice; `applyWheel` reads the wheel fresh (the MX sends no notification for that button while its wheel isn't diverted) and always writes the chosen mode. (3) **Glyo + Logi Options+:** Options+ re-posts a diverted wheel as continuous scroll events with no phase and no HID sender; `TapSession` treats those (`isRepostedWheel`) as wheel ticks and smooths them. Options+ is now uninstalled on Ashik's Mac. The scroll recorder also saves source PID, userData and sender ID; dev arg `-GlyoRecordScrollSeconds N` records from launch. Glyo stands aside for Logitech HID++ while Options+ runs.
M5 decisions: templates are device files in `DeviceDatabase/Resources/templates/`; setup saves learned mice to Application Support/Glyo/devices/ (same schema, they win over bundled files); learn mode reads raw HID values of that one mouse (`LearnMonitor`), never stored; buttons that send keystrokes get virtual numbers 27–31 plus `keyCode`, and the tap matches key events by (sender, key code) only for bound ones; HIDDiscovery now also matches keyboard interfaces, only for their sender IDs; diagrams are three-quarter line art drawn in code (`App/Visuals/MouseDiagram.swift`); writing the nickname to Logitech mice (0x0007) is not offered (write layout unverified). Dev launch arg `-GlyoOpenSetup YES`. SIGTERM now quits cleanly. Settings redesign (Nov 11–12): every page uses `SettingsPage` + `EditorGroup`/`EditorRow`/`SoftSwitch`/`PillPicker` (in `App/Settings/ButtonEditor.swift`, `SettingsPage.swift`). On Buttons, opening a button hides the callout cards and docks `ButtonEditor` beside the mouse, joined by `EditorConnector` (anchor preferences). Devices puts Live activity and the signal path behind icon popovers. Opening Settings from the menu is deferred one runloop turn (macOS ignores activation while a menu tracks). Dev launch args `-GlyoOpenButton N` (open that button's editor) and `-GlyoSettingsHeight N` (taller window for screenshots).
M4 passed on Nov 9, 2026 (commit `3d80951`).
M4 decisions: diverted Logitech buttons become "virtual buttons" 24–31 (`VirtualButton`), posted as tagged mouse events at the HID tap from the HID++ input queue, so they reuse the whole M3 button pipeline; the tap never passes them to apps. The diverted thumb wheel becomes tagged line-scroll events the same way. Hi-res wheel (Dec 4): "Finer wheel steps (experimental)" in Devices → Logitech hardware, per mouse, off by default, only while Glyo smooths that mouse. The main wheel is diverted with high resolution (0x2121 mode 0x03, on the crash note as `mainWheel`, given back as 0x00 keeping invert); `SessionInputRouter` turns each wheelMovement into ≤1-notch vertical line events tagged `DivertedInput.mainWheelUserData(sender:)` ("VW" + sender), applying macOS's natural-scrolling setting itself. `ScrollEngine.tick(notch:)` counts speed in whole notches, so 15 steps feel like one notch, not a 15× faster wheel; layers and pass-through (Glyo or smoothing off for an app) get whole ticks (`wholeNotchStep`). Not yet felt on the real wheel. G304 DPI/report rate may be overridden by its onboard profile (0x8100 host mode is v2). Protocol facts: `docs/hidpp-feature-notes.md`. Dev launch args: `-GlyoSelfTest YES`, `-GlyoCaptureHIDPP YES` (fixtures into Application Support/Glyo/hidpp-captures), `-GlyoOpenSettings Devices`.
M3 passed on Nov 9, 2026 (commit `9fb673f`). M2 passed on Nov 9, 2026 (commit `bcee6ca`). Calibrated Dec 23 (see "Trackpad glide" above).
Spaces swipe that follows the hand (dock-swipe emulation) is NOT built. Spaces left/right use the ⌃←/⌃→ fallback the PRD allows. Facts would have to come from public sources, never Mac Mouse Fix.

**Decision (Nov 9, 2026):** write our own HID++ transport and codec, with HID++ 1.0 and 2.0 and typed errors, from Logitech's public docs. LinearMouse and libratbag serve as fact references only, so nothing from them is copied.
The architecture was approved on Nov 9, 2026 (`docs/ARCHITECTURE.md`, including upgrades 1–7).

Milestones: M0 Skeleton → M1 Devices → M2 Scrolling → M3 Buttons and gestures → M4 Logitech → M5 Setup → M6 Profiles and polish → M7 Release.
**Decision (Nov 12, 2026):** the action ring moves from v2 into M6. Hold a chosen button and a ring of 4–8 actions opens around the cursor; move toward one and release (or click), release in the centre to cancel. There's a default ring plus per-app rings, edited in Settings with a live preview. It uses our own design (not Logitech's look), any existing GlyoAction, and only public APIs (a non-activating panel at the cursor).
Build one milestone at a time. When a milestone is finished, stop and give Ashik a short manual test checklist, also kept in `docs/testing.md`. Don't start the next milestone until Ashik says it passed. Update this section each time a milestone starts or passes.

## Licensing and code reuse rules (verbatim from docs/PRD.md)

Glyo is MIT licensed and only copies code from MIT or BSD sources, each credited in `THIRD_PARTY_NOTICES.md`; GPL and custom-licensed projects are read for protocol facts only.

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
2. Never open GPL or MMF files while writing the matching Glyo file. Write from the public spec and our own notes.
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

An Xcode app target (`App/`) is generated from `project.yml` by XcodeGen. Never hand-edit `Glyo.xcodeproj`; run `make project`. All logic lives in one local package, `Packages/GlyoKit`, with one module per responsibility and Swift Testing tests per module.

Commands: `make project`, `make build`, `make run` (builds into `build/Glyo.app` and launches it), `make test`, `make verify-signing`.

Device data lives in `Packages/GlyoKit/Sources/DeviceDatabase/Resources/`: hand-written files in `devices/`, generated files in `devices/libratbag/` (`scripts/import-libratbag.py`), and vendor names in `vendors/` (`scripts/build-vendor-lists.py`). Every file is validated by `make test`.

Reading logs: use `/usr/bin/log` with the full path. In zsh, plain `log` is a shell built-in and silently does nothing.

Extra modules beyond the PRD list:
- `GlyoModel`: shared value types that every module can use.
- `GlyoRTSupport`: a tiny C target with lock-free atomics. It exists because `Synchronization.Atomic` needs macOS 15.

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
- **Private API #2:** `CGEventCopyIOHIDEvent` + `IOHIDEventGetSenderID` (in `GlyoRTSupport`, weak-linked) tell which mouse sent a scroll event. They're only called when some mouse has its own settings (`RuntimeSnapshot.needsSenderLookup`).
- **Writing for the `@_noLocks` check:** use structs and raw pointers rather than class references, `Unmanaged` with `_withUnsafeGuaranteedRef`, free functions rather than `Self.`/static methods, `@inlinable` for anything called across modules, and no `||`/`&&` whose right side touches `self` (its autoclosure retains it). Wrap OS calls known to be lock-free in `_unsafePerformance { }`, with a comment saying why.
- **The hot path is measured.** The tap callback stamps its timing into a pre-allocated ring buffer, the ⌥ debug menu shows p50/p99/max, and a benchmark test fails if p99 is 1 ms or more.
- Callback budget: under 1 ms at p99.
- Scroll output is driven by the display link (`CADisplayLink`/`CVDisplayLink`) and matches the display's refresh rate (60–120 Hz).
- All HID++ IO runs on its own queue. A timeout or a malformed reply never blocks the tap.
- If macOS disables the tap, re-enable it immediately and log it. If the tap thread stalls, pass events through unmodified.
  - The watchdog is a separate low-priority timer. If RT work has been busy for more than 250 ms, it disables the tap, which makes events pass through, and re-enables it once the RT thread recovers.
- **Safe mode:** after two launches in a row that never ran cleanly for 10 seconds, or when ⌥ is held at launch, Glyo starts paused with profiles and HID++ writes off.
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
