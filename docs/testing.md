# Manual test checklists

Each milestone ends with a short checklist that Ashik runs on a real Mac. The next milestone starts only after every box passes.

## How to build and run

From the project folder in Terminal:

```bash
make run
```

This builds Glide, signs it with your Apple Development certificate (team HVFYWZDVQH) and opens `build/Glide.app`. Always launch this copy: every build is signed the same way, so macOS keeps your permissions.

Developer checks (Claude runs these before handing over a milestone): `make test` and `make verify-signing`.

---

## M0 Skeleton

Setup: quit any other mouse utility first. Logi Options+ can stay installed until M4.

**First launch and permissions**
- [ ] `make run` shows a mouse icon with a ⚠ triangle in the menu bar, and a "Welcome to Glide" window opens. No Dock icon appears.
- [ ] Click **Allow…** next to Accessibility. macOS shows its own prompt: choose **Open System Settings** and turn Glide on. Within about a second the row changes to ✓ "Allowed", with no restart.
- [ ] Do the same for Input Monitoring. Glide must appear in the Input Monitoring list. If it doesn't, use **Show Glide in Finder** and drag Glide into the list. The window shows "All set. Glide is active." and closes by itself.
- [ ] The menu bar icon changes to a filled mouse, and its menu says "Glide is active".

**Glide changes nothing yet (pass-through)**
- [ ] Scrolling with the MX Master, the G304 and the trackpad feels exactly as before in Safari, Finder and Figma.
- [ ] Left, right, middle and side buttons and dragging all work as before.

**Pause and emergency off**
- [ ] Menu → **Pause Glide**: the icon becomes a pause symbol. **Resume Glide** brings back the filled mouse.
- [ ] Press **⌃⌥⌘G**: a "Glide paused" message appears briefly and the icon changes. Press it again: "Glide resumed".
- [ ] ⌃⌥⌘G also works while the Settings window is in front, and while another app (for example Safari) is in front.

**Settings**
- [ ] Menu → **Settings…** opens a window with Devices, Scrolling, Buttons, Profiles and About. Each shows "arrives in M…" text, and About shows the version.

**Debug menu (hold ⌥ while clicking the menu bar icon)**
- [ ] A Debug section appears. After a minute of normal mouse use, "Events seen" is in the thousands and **p99 is well under 1000 µs**. It's usually under 20 µs.
- [ ] **Simulate 1 s Stall**: during that second, keep scrolling and clicking. The mouse must keep working normally. Afterwards "Watchdog pass-throughs" shows 1.
- [ ] **Start Scroll Recording**, scroll for about 5 seconds, then **Stop Scroll Recording and Save**. A "Saved N scroll samples" message appears. **Show Recordings Folder** contains a `scroll-….json` file. Open it in TextEdit: it has numbers like `fixedDeltaY` and `scrollPhase`, and no typed text.

**Safe mode**
- [ ] Quit Glide (menu → **Quit Glide**). Hold **⌥ Option** while double-clicking `build/Glide.app` in Finder. A "Glide started in safe mode" alert appears. **Stay Paused** leaves the icon on pause, and menu → **Resume Glide** brings it back to active.

**Permissions survive rebuilds**
- [ ] Quit Glide and run `make run` again. Glide comes back active, and macOS does **not** ask for Accessibility or Input Monitoring again.

**Clean quit**
- [ ] Quit Glide from the menu. Scrolling, clicking, dragging and the trackpad all work normally afterwards, and no button behaves as if it's stuck down.

If anything fails, note which box and what you saw (a screenshot helps).

---

## M1 Devices

Setup: `make run`. Logi Options+ can stay installed for now. For the G304, plug its Lightspeed receiver in and switch the mouse on.

**Device list** (menu bar icon → Settings… → Devices)
- [ ] **MX Master 3S** is listed as "Logitech · Bluetooth" with ✓ "Recognized". Expand it: it says "Matched in Glide's device list by its product ID", shows HID++ version 4.5, and its hardware features include SmartShift, Hi-res wheel, Thumb wheel, Adjustable DPI and Reprogrammable controls.
- [ ] **G304** is listed as "Logitech · Lightspeed receiver · slot 1" (the slot number may differ) with ✓ "Recognized". Expand it: it shows a wireless product ID (expected 0x4074) and "The mouse told Glide its name over HID++". **Note the exact "Name reported by mouse" text for me.**
- [ ] The built-in trackpad is under **Left untouched**, labelled "Untouched".
- [ ] Your EvoFox keyboard is **not** in the list.
- [ ] If you have any non-Logitech mouse, plug it in: it shows its brand (or the chip maker's name) and "Needs setup".

**Hot-plug (no restart)**
- [ ] Switch the G304 **off**: within a few seconds its row shows "Off or asleep" with a moon icon. Switch it **on**: it returns to "Recognized".
- [ ] Unplug the Lightspeed receiver: the G304 row disappears. Plug it back in: it reappears within a few seconds.
- [ ] Turn the MX Master 3S off (or disconnect it in Bluetooth settings): its row disappears. Turn it back on: it reappears as "Recognized".
- [ ] Put the Mac to sleep for a minute and wake it: both mice are still listed correctly.

**Menu bar**
- [ ] The menu lists each connected mouse under the status line (for example "MX Master 3S · Bluetooth"), and an off G304 shows "· off".

**Nothing else changed**
- [ ] Scrolling and clicking still feel exactly as before. Glide only reads from devices in M1 and changes nothing.

If a device shows the wrong name or connection, expand its row and send me a screenshot of the details.
