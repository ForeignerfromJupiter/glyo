# The new Glyo window

One window shaped like the mouse in your hand: the whole mouse with what each part does, and a click on a part moves in on it. Since round 6 it's the only window: every way to the settings opens it. The design: `.akatsuki/app-3/` (43 pictures and `where-everything-goes.md`) and `.akatsuki/app-motion/motion.md`.

Old Settings, the setup wizard and the permission window are only compiled into debug builds, and only open with `-GlyoOldSettings YES`.

## The pieces

| Piece | Where | What it does |
| --- | --- | --- |
| Words and rules | `GlyoKit/WindowLogic`, tested | Which parts a mouse has and their order, what each does now, every sentence and list, what a choice changes, Undo, where everything stands on every shape, the last flick |
| Colours | `App/Window/WindowTheme.swift` | Every colour by its role, light and dark. Nothing else in the window names a colour |
| The mouse | `App/Window/Stage/` | Draws the mouse once, at the closest size, and moves that picture. The dot, the line, the glow and the small round pictures come from the same drawing |
| Pages | `App/Window/Pages/` | The names round the whole mouse, and one page per part |
| Around it | `App/Window/` | Mouse picker, what just changed with Undo, Next and previous, the bottom line |

## The order

1. The opening window, moving in and from part to part, the wheel's two pages, Undo.
2. Button pages, and the list where you pick a job (all jobs, search, press a key, menu commands, two buttons together).
3. Thumb wheel, pointer, button behind the wheel.
4. The ring.
5. Works in: apps, displays, only this mouse.
6. Search.
7. Setup, Check this mouse, Glyo itself (general, updates, feedback, shortcuts, permissions).
8. Every state: no mouse, several mice, paused, no permission, turned off, low battery, another mouse app running. Then the switch: the menu opens the new window (done, round 6), and the old one goes (once Ashik has tried the new one).

Parts 2 to 7 each add pages; the moving, Undo and the lists stay as they are.

## Where it stands (Jan 1, 2027, all of it built, and the switch made)

Everything old Settings could do has its place in the new window, and every part of it works. Not tried by hand, and not with real mice.

**Done**

- Part 1: the opening window, moving in, the wheel's two pages, Undo (merged into `new-app`).
- Button pages and the job picker with every trigger (`d78e829`).
- Thumb wheel, pointer, and the button behind the wheel (`c9137f8`). The Pointer page has room for a "How it looks" row, which isn't built: it comes from `.akatsuki/app-pointer/looks.md`.
- The Marigold colours, light and dark (`23be211`), all in `WindowTheme.swift`, and the same in the menu bar menu (`91bb5df`). The menu keeps the Mac's own glass behind it. Old Settings keeps its look.
- The ring for one mouse or one display opens now (`a4204ee`). `AppDelegate.openRing` used to ask only for the app in front.
- The ring's page (`b5ddf57`): what opens it, its bubbles, dragging one onto another, groups, size, Try It, Reset.
- At the top (`4c64a07`): a pause says how long is left, with 15 minutes more and "Resume now". The name of a mouse opens its name to change, how it's connected and its setup.

- **Works in** (`8090ad9`, part 3): the apps and displays at the bottom, adding, turning off, forgetting and saving one, and what every page looks like "only in Figma". `Scope` (WindowLogic) says what a page reads and where a change goes. One mouse *and* one app at the same time isn't possible in the settings, so it's never offered.
- **This mouse** (`c34fed2`): "Check this mouse", its numbers, recording, "Put it back" with a question first and Undo, and setting up a new mouse in the window.
- **Glyo itself** (`ac9b53d`): behind the gear.
- **Every state** and "Try on a page" with comparing A and B (`80076b4`).
- **Search** (`84151af`): `Finding.everything` (WindowLogic) covers the 93 settings of `where-everything-goes.md` by number, and a test asks for each of them in plain words. A new setting needs a line there. Cmd-F opens it, Return goes to the page of the first answer.
- **The ring on the screen** in Marigold (`7cf5c2a`). It's the same ring for old Settings and the new window.

**Memory** (MB, stand-in mice, locked screen, the same steps before and after)

| | No window | Whole mouse | Wheel | Picking a job | Closed | Open and close three times |
| --- | --- | --- | --- | --- | --- | --- |
| Before (`52806cb`) | 21 | 86 | 88 | 97 | 80 | 118, and growing each time |
| After part 2 | 21 | 56 | 61 | 72 | 60 | 74 to 76 |
| After part 3 | 20 to 21 | 56 | 60 to 61 | 71 to 72 | 59 to 60 | 71 to 76 |

The last two lines were measured one after the other on Jan 1. The new pages: search 63 to 65, Check this mouse 64, Try on a page 70, the gear 68.

What held it: the picture of the mouse twice, glows and other mice at full size, full-size app icons, and one window left behind per opening. What's left is mostly what SwiftUI and the graphics chip keep. Picking a job is still over the goal of 60.

**After the review and the test (round 4)**

546 tests, debug and release. Where things are now:

- **One change, one Undo.** `Edits` (WindowLogic) holds the place, the newest change and what's being dragged. A drag keeps one identity; quick steps by an arrow key or VoiceOver (under a second apart) are one change; "only this mouse" ends when that mouse is unplugged; Undo ends with the window.
- **A mouse with settings of its own.** `Scope.real(on:)` and `mouseNote` (`OwnMouse.swift`) ask `ProfileResolver` what the mouse in the picture really does, and by trying a change on paper whether it would reach it. The whole mouse shows that; the pages say it in a grey note with the way to "Only the …".
- **Two buttons together** are kept apart from what a button does alone (`Scope.owns(button:_:)`). All pairs are one list, so one that differs keeps the others as they are, and the page says so.
- **Put It Back** keeps the saved originals of what the mouse didn't take (`WaitingValues`, `LogitechBackupStore.keep`).
- **Loading a file** replaces what's there for the same app, mouse or display, after asking. An old file with two places for the same thing works as before.
- **The top of the window:** Resume now, search and the gear always have room. Names get shorter, then only the sign stays, then mice go in a list (`MouseRow`). Never more than four in the row.
- **A damaged settings file** waits in `unread-settings.json` until someone has read the note. The same damaged file is only copied once.
- **The ring near an edge:** the fan only takes directions that stay clear of the ring, and the ring moves in when there are none (`RingGeometry.place`, 6480 cases tested).
- The mouse is only listened to while the window can be seen. Setup, comparing and the old wizard never run twice at once.

**To see for real**

- Motion, and 60 pictures a second on the new pages: the screen was locked, so nothing moved.
- A real pointer and real presses, the Tab key, and VoiceOver's voice. (Names, roles and order were read from inside the app, round 6.)
- Cmd-W, Cmd-M and copy and paste in a field: on a locked screen no window has the keyboard.
- What's written to a real mouse, and Undo of the sensor speed.
- A ring of one mouse, opened with that mouse's button.
- Setting up a mouse Glyo hasn't met, from the first press to "Done", and "Put it back" on a real MX.
- Permissions: clicking Allow, and the window noticing it. Nobody clicked it.
- The message "That didn't work" (`WindowModel.problem`), which a self-drawn picture can't show.
- Comparing A and B with a real wheel.
- The ring sliding in from a screen edge under a real pointer.
- Slider steps with a real arrow key and VoiceOver (the joining is tested, the keys aren't).
- "Show the Copy" in the note about a damaged file: it opens Finder, so nobody pressed it.

**Differs from the drawings**

- The ring on the screen only got new colours. Since then the name of the bubble you're on stands in its middle, and the bubble grows 1.16 times, as in `colours.md` (Ashik, Jan 1, 2027). One line, or two, then shortened (`RingMiddleName`). In a fan the name stays beside the bubble; where it would cover another bubble or run off the screen, that fan's names go in the middle too (`RingGeometry.place`). The ring's page does the same for the bubble you point at; the others keep their names beside them.
- "Turn Glyo Off Here" isn't there with one mouse picked: that's in the menu.
- A ring opened in a rarer way (press twice, move, two buttons) is said in words on the ring's page and changed on the button's own page.

**How it looks (round 5)**

The last row on Pointer, and its page: the Mac's own arrow or one of six, in three sizes, and Thread, Clicks, Scroll, Glow, Spotlight and Lines around it. One look for every mouse and every app (`GlyoSettings.pointerLook`), off until somebody picks something. The design is `.akatsuki/app-pointer/looks.md`; how the swap works and comes back is in `docs/ARCHITECTURE.md`, point 7.

- **Pictures:** 216 files, 2.4 MB, instead of 864 and 8 MB. Each pointer is there once, at ten pixels to a point and without its shadow. Shadow, glow and the smaller pictures are made when a look is picked: about 60 ms, 230 with Glow.
- **Proved with the real window server** (a separate watchdog ready to put everything back, the screen locked): all 36 pointers change and read back pixel for pixel, in every arrow and size, with and without Glow. Pause, resume, Undo, Back to Normal, quit, SIGTERM, emergency off, force quit with and without safe mode after it, and two force quits in a row: the Mac's own were back each time, byte for byte.
- **Cost**, optimised build: at rest 0.1% of the processor with any of them on, and no frames. Moving, 120 frames a second, without the 1.2% of the test's own clock: Lines 1.5%, Glow 1.6%, Spotlight 1.7%, Clicks 2.0%, Scroll 2.7%. **Over the goal of 3%:** Thread 4.2%, and so five together 4.0% (2.3% while a button is down, when Thread hides). The chip ran slowly (1.1 GHz), which makes the percentages higher. Memory with the window closed: 21 MB, 29 with an arrow on, 37 with Glow.
- **Why Thread stays as it is:** as 25 copies of one picture it costs a third less, but on every curve the joints show; pulling each copy onto the corners of its neighbours shows them too, and breaks on sharp turns (`.akatsuki/app-build/5/fixed/thread-as-copies-not-used.png`). Fewer soft edges or fewer points save nothing worth having.
- **After the code review:** what macOS registered itself stays (`PointerSwapper.putBack`), the page knows from launch on when something was left on (`PointerKeeper`, now tested), a release that a menu kept ends the press, moves are only heard when something follows the pointer, and a display the light doesn't reach isn't drawn again (`PointerScene.on`). The ring is above the spotlight's dark.
- **Longer than drawn:** with Spotlight on and something else picked after it, its size still has a sentence, or it couldn't be changed. When macOS doesn't take the arrow, a note says so, with Try Again and Use the Mac's Own.
- **Shorter than drawn:** the bottom line says "Every mouse, in every app" and offers no apps or mice. "Mac's own" keeps its note about System Settings where the drawing has a greyed slider: it says more.

**Nobody has seen yet**

- The arrows and the light on a screen that's awake, under a real hand. Everything above ran on a locked, sleeping display; the pictures were drawn by macOS's own renderer.
- The same numbers with the display's real clock, and what the window server itself uses for it.
- The Mac's shake with a swapped arrow, apps that draw pointers of their own, and the size from System Settings on top of ours.
- What macOS really resets after sleep, a new display, another resolution or another person's session.
- Picking a window in the Mac's screenshot tool (Shift-Command-4, then Space) while Spotlight or Lines is on. A saved picture of one window doesn't hold the light, but the picker may point at it.
- "Open Pointer Settings…", because it opens another app.

**The switch (round 6)**

*Ways in.* The menu's Settings…, Cmd-comma, opening Glyo again from Finder, the Dock or Spotlight (in 1.0.5 that did nothing), "Allow in System Settings…" and "Set Up …" in the menu. There is no "Edit ring" link and no link in a message on the screen anywhere in Glyo. Already open: it stays where you are, except that permission and setup go to their page. Opened anew: the whole mouse, in every app.

*By itself* (`OpensByItself`, WindowLogic, tested): once per launch for a missing permission; for a mouse nobody set up once and for all, remembered by model (`MiceMet` in the app's defaults). It waits until nothing was typed for 5 seconds, and only takes the keyboard after 30. Never while paused, never on top of a page you're using. Known mice, mice taught in 1.0.5, mice you said "Later" to, Apple's own and a receiver without a mouse never count as new.

*Updating.* `Tests/WindowLogicTests/Fixtures/from-1.0.5` was written by 1.0.5's own code: a settings file with one of everything, a profile file and a taught mouse. Every value comes back the same after loading and saving, in the tests and in the running app. New in the file are only `offMice` (nobody) and `pointerLook` (the Mac's own). The login item is macOS's, tied to the same app ID.

*Like before:* no Dock icon and not in Cmd-Tab. New: an invisible app menu, so Cmd-W, Cmd-M, Cmd-H and Cut, Copy and Paste work. Cmd-Q does nothing on purpose: quitting Glyo is in its menu.

*Esc* closes a list, then goes to the whole mouse (`motion.md`), and from there closes the window.

*Memory* (MB, stand-in mice, locked screen, debug build):

| | No window | Open | A page | Closed, first seconds | Closed, after half a minute |
| --- | --- | --- | --- | --- | --- |
| New window | 21 | 60 to 62 | 63 to 65 | 49 to 55 | 48 to 53 |
| Opened and closed three times in a row | | | | 74 to 76 | 48 to 49 |
| Old Settings, same build | 21 | 63 | | 58 | 57 |

Whenever something fades or moves, about 110 MB more are in use for one to two seconds (173 to 175 in all, 213 once). That's 27 pieces of graphics memory of 4 MB that SwiftUI takes to draw; any single part of the window asks for them, with every other one taken out. macOS takes them back by itself. Throwing the window away on closing and a second clean-up later made no difference, so neither is in.

*Growing, found and fixed in the last round.* Two things kept memory each time something changed: the numbers that rolled (`numericText`, now they fade), and a page change that made SwiftUI forget to let go of the window (`WindowModel.withPage` says why).

| MB, debug build, stand-in mice, sleeping screen | Before | Now |
| --- | --- | --- |
| Feel changed 50, 100, 150, 200 times, while it's changing | 237, 297, 357 and on | 172, 172, 172, 172 |
| Three seconds later, and closed | 235 closed | 62, and 49 closed |
| The same with Reduce Motion | | 172 each time, 49 closed |

What's left is about 0.1 MB for each time the window is opened. It's AppKit's own: a soft edge (`NSScrollPocket`) stays in memory for every SwiftUI scroll view that leaves a window, in a tiny sample app too. That's why there's one scroll view for all pages. On a sleeping display macOS also never ends the movement a window opens with, and keeps a thread for each; that's not there when the screen is on.

*A mouse that isn't connected* (`AwayMice`, WindowLogic): behind the gear, only when something is saved for one. Glyo never forgets by itself. Forgetting takes its name, sensor, pointer, wheel, whether it's off and its own changes, and Undo brings all of it back to where it was. A change 1.0.5 kept for two mice stays for the other. "Do This Later" goes along; what you taught Glyo about a model's buttons stays, and the list says so. A mouse is known by its port or its Bluetooth address: on a receiver that's still being read nothing is listed, and if one like it is connected, it's under "Saved for another port".

*Off since 1.0.5.* A mouse that 1.0.5 turned off in its profile stays off, also as the only one awake. One click turns it on, and from then on it's like every other mouse (Dec 31). With two on one receiver, the first in the list with a profile decides for both, as in 1.0.5: macOS can't tell them apart. The menu, the window and the tap all ask `MouseSwitch`. An Undo never leaves Glyo off for every mouse that's awake.

*Forgetting more than one.* A forgotten mouse keeps its row while the list is open, so a second press can't hit the next one (`AwayMouse.rows`). One Undo brings back everything forgotten since the list was opened ("Forgot 2 mice"). With an Undo at the top the lists aren't modal, so VoiceOver can reach it.

*On because it's alone.* A mouse that's turned off but works for now says so, on the whole mouse and in the menu: "On for now, because no other mouse is on" (`MouseSwitch.onForNow`).

*Names.* A receiver's ID doesn't say which model is behind it, so `MouseModels` keeps the name of every mouse Glyo has seen, beside the settings. One that hasn't been connected since 1.0.6 is still "Logitech mouse" there.

*A screen that's too small* (`WindowRoom`, WindowLogic): 1040 by 730 doesn't fit a 13-inch MacBook at its largest text, which has 1024 by about 550 between the menu bar and the Dock, and at 1280 by 832 it's about 10 points too high. There the window is as big as the screen allows. The bars stay, the whole mouse scrolls under the top one, a page scrolls beside its mouse, and lists stay inside the window. Narrower than 1016 (the Dock at the side) all of it scrolls sideways. Everywhere else not a point has changed.

**Where it is now**

| Old place | What it did | Where it is now |
| --- | --- | --- |
| Scrolling → Feel | Four presets, own speed, back to the preset | Wheel |
| | Acceleration, slow-down, the three keys | Wheel → More about the wheel, as words in a sentence |
| | Glide on or off, and its length | Wheel |
| | The curve | Wheel, "Scroll here to feel it" draws your last flick |
| Scrolling → Per mouse | Smooth, reverse, finer steps | More about the wheel, and Thumb wheel for sideways |
| | Skipping in videos, allowing a browser; volume, finish the page first | Thumb wheel; More about the wheel |
| Playground | Long list, canvas, A or B | Wheel → Try on a page |
| | Recording, the recordings folder | The mouse's name → Check this mouse → Record |
| Buttons | The drawing, pressing a button to open it | The whole mouse, and a press from any page |
| | Click, twice, hold | The button's page |
| | Drag in four directions, drag the page | Press and move |
| | Hold and scroll | Press and scroll |
| | Two buttons together | With another button |
| | Every job, a Mac shortcut, a menu command, an app, a page, a Shortcut, scripts | The button's page → the job |
| | The thumb wheel's turn and touch | Thumb wheel |
| | The button behind the wheel, how firmly it clicks | Button behind the wheel, and More about the wheel |
| | Reset a button | "Make … a normal … button again" |
| Action Ring | What opens it, its bubbles, swapping, groups, self-filling ones, apps | The ring |
| | Number, size, what it starts with, Try It, Reset, Tips (now How It Works) | The ring |
| | Use the global ring | The ring, with an app picked: "the same ring as every app" |
| Devices | The mice, battery, connection | The top of the window, and under the mouse's name |
| | Name, setup again, Restore Original Settings | Under the mouse's name ("Put the mouse back to how it was") |
| | Turn back on | The note over the mouse, and the menu |
| | Pointer, sensor speed, how often it reports | Pointer |
| | Live activity, What's happening, Details | Check this mouse, and its Numbers |
| | "Left untouched" | The bottom line of the whole mouse |
| Profiles | Add, switch between, turn off, delete | The bottom row ("Works in") |
| | How much differs | The bottom row, and the grey notes on a page |
| | Save one, save all, load, without risky jobs | The three dots beside an app, and the gear |
| General | Login, updates, emergency off, feedback, licenses | The gear |
| Setup | Shape, every button, skip, again, a better shape, name | Press each button once |
| | Export… | Check this mouse → Numbers → Save What You Taught Glyo to a File… |
| Permissions | Two permissions, allow, show in Finder | In place of the whole mouse |

**The last six, which had no place at first** (Jan 1, 2027)

1. The **maker's name** of a mouse you teach: beside its name, in the list under its name at the top, and in setup beside "Its name". Kept in the settings (`DeviceScrollSettings.maker`), so Undo works; it's in the file you save too. Setup writes it in the mouse's own file.
2. What each learned button **really sends**: Check this mouse, the second line of that button ("The mouse sends button 4"). Only for mice you taught Glyo.
3. **Best guess**: under the name of that shape, in "Which looks most like yours?".
4. **In use now**: beside the app in the bottom row and in its list; a dot where only the icon fits. It's the app in front, as in old Settings, so while Glyo's own window has the keyboard no app has it.
5. Permissions: **"Click + in that list, or drag Glyo into it."** under "Glyo not in the list?".
6. **"… is set up"** at the top right for 4 seconds after Done, and read out by VoiceOver.

Setting up a mouse you taught again keeps its file, also with another name. Before, a second file stayed beside the first and the old one could win.

"Turn Glyo Off Here" with one mouse picked stays as it is: that's in the menu.

**Files that go later** (each is `#if DEBUG` as a whole, so nothing of them is in a release)

- `App/Settings/`: ActionPicker, ButtonEditor, ButtonsView, DevicesView, MenuCommandPicker, PlaygroundView, ProfileTransferMenu, ProfilesView, RingEditor, ScrollingView, SettingsPage, SettingsView
- `App/Setup/SetupWizardView.swift`, `App/Permissions/PermissionGuideView.swift`
- `App/Visuals/`: EditorConnector, LiveActivityView, LiveCalloutView, MouseCalloutView, SignalPathView
- `App/Support/OldWindows.swift`, and `-GlyoOldSettings`, `-GlyoOpenSettings`, `-GlyoOpenButton`, `-GlyoOpenPlayground` with it
- Parts marked `#if DEBUG` in `SettingsStore` (the profile being edited), `SetupModel` (the wizard's steps) and `GlideOnTrial` (its place in old Settings)
- `scripts/recording/take.sh` with `PAGE=` films old Settings; the README pictures come from it too. Both need the new window first.

**Next:** Ashik tries it with real mice (`docs/testing.md`, 1.0.6), and the icon.

## What it uses that's already there

- Settings: `SettingsStore.settings`, same meaning, same file. No new format.
- The mouse drawings (`MouseArt`, `MouseLayout`), live presses (`LiveInput`), device names and battery (`DeviceLines`), pause and off (`RuntimeStatus`, `MouseSwitch`), action names and symbols.
- Later parts: `ActionPicker`'s lists, `MenuCommandPicker`, `RingView`, `SetupModel`, `ProfileTransfer`, `Updater`, `Feedback`, `LoginItem`.

## Risks

- **Undo on the mouse itself.** An unset wheel setting means "leave the wheel alone", so taking a change back in the settings writes nothing to the mouse. The change carries the wheel's own old values and Undo writes those (`DeviceMonitor.restoreWheel`).
- **Two windows on one file.** In a debug build both can be open, and a change in one must not be undone by the other: Undo holds only what it changed, and gives up once the same thing changed elsewhere.
- **A press in the window** only shows itself. The job is held back on the main thread, after the event tap, which stays as it is. Scrolling with a held button still does its job.
- **Mice we don't know** get the nearest shape. Everything is worked out from the drawing, so a new shape needs no numbers typed in.
- **60 pictures a second.** The mouse is one picture moved by the graphics chip; no text or drawing is redone during a move. Measured with `-GlyoWindowScript` on a 100 Hz display: 100 a second, under 1 ms of work for each.

## Trying it

- Run the debug build's binary with `-GlyoNewWindow YES` (opens it at launch) and `-GlyoSupportFolder <own folder>`. For safe mode, that folder needs a `launch-state.json` with `{"consecutiveFailedLaunches":5,"launchPending":true}`. With `"launchPending":false` Glyo starts normally and writes to the mouse.
- `-GlyoWindowScript "mouse mx settings drawn open go wheel wait 1 shot wheel" -GlyoWindowFolder <folder>` plays clicks and keys to stand-in mice and saves pictures, behind every other window. A script that starts with `real` shows the connected mice, in safe mode only. All commands: `App/Support/DevWindow.swift`, and for the pointer's looks `App/Support/DevLooks.swift`. A script works on a pretend pointer; `-GlyoRealPointer YES` uses the real one.
- `-GlyoAppearance light|dark`, and `-GlyoCalm YES` for the look with Reduce Motion.
