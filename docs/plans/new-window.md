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

1. **This part:** the opening window, moving in and from part to part, the wheel's two pages, Undo.
2. Button pages, and the list where you pick a job (all jobs, search, press a key, menu commands, two buttons together).
3. Thumb wheel, pointer, button behind the wheel.
4. The ring.
5. Works in: apps, displays, only this mouse.
6. Search.
7. Setup, Check this mouse, Glyo itself (general, updates, feedback, shortcuts, permissions).
8. Every state: no mouse, several mice, paused, no permission, turned off, low battery, another mouse app running. Then the switch: the menu opens the new window, and the old one goes.

Parts 2 to 7 each add pages; the moving, Undo and the lists stay as they are.

## What it uses that's already there

- Settings: `SettingsStore.settings`, same meaning, same file. No new format.
- The mouse drawings (`MouseArt`, `MouseLayout`), live presses (`LiveInput`), device names and battery (`DeviceLines`), pause and off (`RuntimeStatus`, `MouseSwitch`), action names and symbols.
- Later parts: `ActionPicker`'s lists, `MenuCommandPicker`, `RingView`, `SetupModel`, `ProfileTransfer`, `Updater`, `Feedback`, `LoginItem`.

## Risks

- **Undo on the mouse itself.** An unset wheel setting means "leave the wheel alone", so taking a change back in the settings writes nothing to the mouse. The change carries the wheel's own old values and Undo writes those (`DeviceMonitor.restoreWheel`).
- **Two windows on one file.** While both exist, a change in one must not be undone by the other: Undo holds only what it changed, and gives up once the same thing changed elsewhere.
- **A press in the window** only shows itself. The job is held back on the main thread, after the event tap, which stays as it is. Scrolling with a held button still does its job.
- **Mice we don't know** get the nearest shape. Everything is worked out from the drawing, so a new shape needs no numbers typed in.
- **60 pictures a second.** The mouse is one picture moved by the graphics chip; no text or drawing is redone during a move. Measured with `-GlyoWindowScript`.
