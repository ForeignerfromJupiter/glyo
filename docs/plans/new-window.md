# The new Glyo window

One window shaped like the mouse in your hand: the whole mouse with what each part does, and a click on a part moves in on it. It replaces today's Settings window once every setting has its place in it. The design: `.akatsuki/app-3/` (43 pictures and `where-everything-goes.md`) and `.akatsuki/app-motion/motion.md`.

Until then Settings stays the window that opens. The new one opens only in a debug build with `-GlyoNewWindow YES`.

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
8. Every state: no mouse, several mice, paused, no permission, turned off, low battery, another mouse app running. Then the switch: the menu opens the new window, and the old one goes.

Parts 2 to 7 each add pages; the moving, Undo and the lists stay as they are.

## Where it stands (Jan 1, 2027, part 3 built, reviewed and tested once)

Everything today's Settings can do has its place in the new window, and every part of it works. Not tried by hand, and not with real mice.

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
- A real pointer and real presses, the Tab key, and VoiceOver.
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

- The ring on the screen only got new colours. `colours.md` also puts the name of the bubble in the middle and grows it 1.16 times; it still stands beside the bubble, and grows 1.2 times.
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

**Next:** the icon, which Ashik is choosing. Then trying all of it with real mice, and the switch: the menu opens this window, it opens by itself for a new mouse and a missing permission, and old Settings, the old setup and the old permission window go.

## What it uses that's already there

- Settings: `SettingsStore.settings`, same meaning, same file. No new format.
- The mouse drawings (`MouseArt`, `MouseLayout`), live presses (`LiveInput`), device names and battery (`DeviceLines`), pause and off (`RuntimeStatus`, `MouseSwitch`), action names and symbols.
- Later parts: `ActionPicker`'s lists, `MenuCommandPicker`, `RingView`, `SetupModel`, `ProfileTransfer`, `Updater`, `Feedback`, `LoginItem`.

## Risks

- **Undo on the mouse itself.** An unset wheel setting means "leave the wheel alone", so taking a change back in the settings writes nothing to the mouse. The change carries the wheel's own old values and Undo writes those (`DeviceMonitor.restoreWheel`).
- **Two windows on one file.** While both exist, a change in one must not be undone by the other: Undo holds only what it changed, and gives up once the same thing changed elsewhere.
- **A press in the window** only shows itself. The job is held back on the main thread, after the event tap, which stays as it is. Scrolling with a held button still does its job.
- **Mice we don't know** get the nearest shape. Everything is worked out from the drawing, so a new shape needs no numbers typed in.
- **60 pictures a second.** The mouse is one picture moved by the graphics chip; no text or drawing is redone during a move. Measured with `-GlyoWindowScript` on a 100 Hz display: 100 a second, under 1 ms of work for each.

## Trying it

- Run the debug build's binary with `-GlyoNewWindow YES -GlyoSupportFolder <own folder>`. For safe mode, that folder needs a `launch-state.json` with `{"consecutiveFailedLaunches":5,"launchPending":true}`. With `"launchPending":false` Glyo starts normally and writes to the mouse.
- `-GlyoWindowScript "mouse mx settings drawn open go wheel wait 1 shot wheel" -GlyoWindowFolder <folder>` plays clicks and keys to stand-in mice and saves pictures, behind every other window. A script that starts with `real` shows the connected mice, in safe mode only. All commands: `App/Support/DevWindow.swift`, and for the pointer's looks `App/Support/DevLooks.swift`. A script works on a pretend pointer; `-GlyoRealPointer YES` uses the real one.
- `-GlyoAppearance light|dark`, and `-GlyoCalm YES` for the look with Reduce Motion.
