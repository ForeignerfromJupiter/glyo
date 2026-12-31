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

## Where it stands (Jan 1, 2027, paused on the lead's word)

**Done**

- Part 1: the opening window, moving in, the wheel's two pages, Undo (merged into `new-app`).
- Button pages and the job picker with every trigger (`d78e829`).
- Thumb wheel, pointer, and the button behind the wheel (`c9137f8`). The Pointer page has room for a "How it looks" row, which isn't built: it comes from `.akatsuki/app-pointer/looks.md`.

**Half done: the Marigold colours of the window** (the work-in-progress commit after `c9137f8`). Values from `.akatsuki/look-light/colours.md`, all in `WindowTheme.swift`.

- In place, seen in light and dark on the whole mouse, the wheel and a button page: the mouse is black in both, the white sheet from x 452, lines in ink beside the mouse and orange on it, ticks, black knobs, the row of a pressed button, the dot and the name of the part you point at.
- Built but not looked at: the other pages, an open list, the picker and its marked letters, side buttons, the red battery pill, the "!", the line for the keyboard, greyed things, Increase Contrast, Reduce Motion, paused.
- Known fault: in light the Next button reaches a few points over the edge of the sheet.
- Still to do: measure contrast in pictures of the running app, save the light and dark pictures in `.akatsuki/app-build/2/`, turn it into a finished commit.

**Next, in this order**

1. Finish the colours above.
2. The same colours in the new menu bar menu (`App/MenuBar`), a commit of its own. Old Settings keeps its look.
3. The ring: opened from its place on the first screen, editing as drawn. First a failing test, then the fix, for the known bug: a ring set for one mouse is saved but never opens, because `AppDelegate.openRing` asks only for the app in front, not for the mouse and the display.
4. Small gaps: the arrow in the mouse tab with more than one mouse, "Resume now" at the top while paused, and the apps under "Works in" if they come easily (otherwise with step 5 above).
5. Checks: every test, a Release build, pictures of each page, and what holds the memory. The window used 97 to 106 MB in these runs, more than the 90 MB of part 1; the pictures of the mouse (12 MB each, up to 4 kept) and the app icons are the likely reason, not measured yet.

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
- `-GlyoWindowScript "mouse mx settings drawn open go wheel wait 1 shot wheel" -GlyoWindowFolder <folder>` plays clicks and keys to stand-in mice and saves pictures, behind every other window. A script that starts with `real` shows the connected mice, in safe mode only. All commands: `App/Support/DevWindow.swift`.
- `-GlyoAppearance light|dark`, and `-GlyoCalm YES` for the look with Reduce Motion.
