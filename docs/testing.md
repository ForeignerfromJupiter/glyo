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

---

## M2 Scrolling

Setup: **quit Logi Options+** (menu bar icon → Quit). It has its own smooth scrolling for the MX Master that would mix with Glide's. Then run `make run`.

**Feel (Safari, Finder, Figma, Maps)**
- [ ] One slow click of either mouse's wheel moves the page a small, smooth step. Every click moves about the same distance.
- [ ] Slow clicking (about twice a second) never keeps gliding after you stop.
- [ ] A quick spin, then stopping, keeps the page gliding and slowing down smoothly, like a trackpad flick.
- [ ] While it's gliding, one click in the **opposite** direction stops the glide instantly.
- [ ] Safari: scroll quickly to the top or bottom of a page, and it rubber-bands (bounces) like the trackpad.
- [ ] Maps or Figma: the wheel pans the map or canvas smoothly instead of zooming in jumps.
- [ ] MX Master in **free-spin** (press the button below the wheel): a strong flick glides noticeably further than ratchet scrolling.
- [ ] MX Master **thumb wheel**: horizontal scrolling is smooth (try the Playground → Canvas).
- [ ] If you have a 120 Hz screen: scrolling looks smooth on it, and also on an external 60 Hz display. Move the window between screens and scroll on each.
- [ ] The trackpad feels exactly as before (Glide leaves it alone).

**Settings → Scrolling → Feel**
- [ ] Switching between Precise, Natural, Fast and Mos-like changes the feel immediately, with no restart. Mos-like never glides.
- [ ] The Speed, Acceleration and Glide length sliders change the feel live, and the curve picture updates. "Reset to …" appears once you've changed a slider.
- [ ] Per mouse: turn on **Reverse vertical** for the G304 only. The G304 scrolls the other way and the MX Master doesn't. The ⌥ debug menu shows "Last scroll from: …" with the right mouse.
- [ ] Turn off **Smooth scrolling** for one mouse: it goes back to normal, unsmoothed clicks, while the other stays smooth.
- [ ] Quit and relaunch Glide: your preset, sliders and per-mouse options are still set.

**Playground and reference recordings** (Settings → Scrolling → Playground)
- [ ] The long list and the canvas scroll with the current settings. Changing the preset from the menu at the top applies right away.
- [ ] **Record reference**: record all six (trackpad gentle and hard flick, MX Master slow and free-spin, G304 slow and fast). Each shows ✓ when saved. I'll use these to tune "Natural" against your own trackpad.

**Safety**
- [ ] Press ⌃⌥⌘G while a glide is running: it stops at once, and the mice scroll normally (unsmoothed) while paused.
- [ ] The ⌥ debug menu shows p99 still well under 1000 µs after a few minutes of scrolling.
- [ ] Simulate 1 s Stall while scrolling: scrolling keeps working (unsmoothed) during the stall and recovers afterwards.
