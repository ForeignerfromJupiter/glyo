# Manual test checklists

Each milestone ends with a short checklist that Ashik runs on a real Mac. The next milestone starts only after every box passes.

**Trying a new version (from 1.0.1 on)?** Go straight to its own part below, such as [1.0.6](#106). You don't build anything and you don't need Terminal.

## How the milestones were built and run (M0 to M7)

Not for a new version. `make run` quits the Glyo you use and opens another app, "Glyo Dev", with empty settings and its own permissions. From the project folder in Terminal:

```bash
make run
```

This builds Glyo, signs it with your Apple Development certificate (team HVFYWZDVQH) and opens `build/Glyo.app`.

Developer checks (Claude runs these before handing over a milestone): `make test` and `make verify-signing`.

---

## M0 Skeleton

Setup: quit any other mouse utility first. Logi Options+ can stay installed until M4.

**First launch and permissions**
- [ ] `make run` shows a mouse icon with a ⚠ triangle in the menu bar, and a "Welcome to Glyo" window opens. No Dock icon appears.
- [ ] Click **Allow…** next to Accessibility. macOS shows its own prompt: choose **Open System Settings** and turn Glyo on. Within about a second the row changes to ✓ "Allowed", with no restart.
- [ ] Do the same for Input Monitoring. Glyo must appear in the Input Monitoring list. If it doesn't, use **Show Glyo in Finder** and drag Glyo into the list. The window shows "All set. Glyo is active." and closes by itself.
- [ ] The menu bar icon changes to a filled mouse, and its menu says "Glyo is active".

**Glyo changes nothing yet (pass-through)**
- [ ] Scrolling with the MX Master, the G304 and the trackpad feels exactly as before in Safari, Finder and Figma.
- [ ] Left, right, middle and side buttons and dragging all work as before.

**Pause and emergency off**
- [ ] Menu → **Pause** → **No time limit**: the icon dims. **Resume now** brings it back.
- [ ] Press **⌃⌥⌘G**: a "Glyo paused" message appears briefly and the icon changes. Press it again: "Glyo resumed".
- [ ] ⌃⌥⌘G also works while the Settings window is in front, and while another app (for example Safari) is in front.

**Settings**
- [ ] Menu → **Settings…** opens a window with Devices, Scrolling, Buttons, Profiles and About. Each shows "arrives in M…" text, and About shows the version.

**Debug menu (hold ⌥ while clicking the menu bar icon)**
- [ ] A Debug section appears. After a minute of normal mouse use, "Events seen" is in the thousands and **p99 is well under 1000 µs**. It's usually under 20 µs.
- [ ] **Simulate 1 s Stall**: during that second, keep scrolling and clicking. The mouse must keep working normally. Afterwards "Watchdog pass-throughs" shows 1.
- [ ] **Start Scroll Recording**, scroll for about 5 seconds, then **Stop Scroll Recording and Save**. A "Saved N scroll samples" message appears. **Show Recordings Folder** contains a `scroll-….json` file. Open it in TextEdit: it has numbers like `fixedDeltaY` and `scrollPhase`, and no typed text.

**Safe mode**
- [ ] Quit Glyo (menu → **Quit Glyo**). Hold **⌥ Option** while double-clicking `build/Glyo.app` in Finder. A "Glyo started in safe mode" alert appears. **Stay Paused** leaves the icon on pause, and menu → **Resume Glyo** brings it back to active.

**Permissions survive rebuilds**
- [ ] Quit Glyo and run `make run` again. Glyo comes back active, and macOS does **not** ask for Accessibility or Input Monitoring again.

**Clean quit**
- [ ] Quit Glyo from the menu. Scrolling, clicking, dragging and the trackpad all work normally afterwards, and no button behaves as if it's stuck down.

If anything fails, note which box and what you saw (a screenshot helps).

---

## M1 Devices

Setup: `make run`. Logi Options+ can stay installed for now. For the G304, plug its Lightspeed receiver in and switch the mouse on.

**Device list** (menu bar icon → Settings… → Devices)
- [ ] **MX Master 3S** is listed as "Logitech · Bluetooth" with ✓ "Recognized". Expand it: it says "Matched in Glyo's device list by its product ID", shows HID++ version 4.5, and its hardware features include SmartShift, Hi-res wheel, Thumb wheel, Adjustable DPI and Reprogrammable controls.
- [ ] **G304** is listed as "Logitech · Lightspeed receiver · slot 1" (the slot number may differ) with ✓ "Recognized". Expand it: it shows a wireless product ID (expected 0x4074) and "The mouse told Glyo its name over HID++". **Note the exact "Name reported by mouse" text for me.**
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
- [ ] Scrolling and clicking still feel exactly as before. Glyo only reads from devices in M1 and changes nothing.

If a device shows the wrong name or connection, expand its row and send me a screenshot of the details.

---

## M2 Scrolling

Setup: **quit Logi Options+** (menu bar icon → Quit). It has its own smooth scrolling for the MX Master that would mix with Glyo's. Then run `make run`.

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
- [ ] The trackpad feels exactly as before (Glyo leaves it alone).

**Settings → Scrolling → Feel**
- [ ] Switching between Precise, Natural, Fast and No glide changes the feel immediately, with no restart. No glide never glides.
- [ ] The Speed, Acceleration and Glide length sliders change the feel live, and the curve picture updates. "Reset to …" appears once you've changed a slider.
- [ ] Per mouse: turn on **Reverse vertical** for the G304 only. The G304 scrolls the other way and the MX Master doesn't. The ⌥ debug menu shows "Last scroll from: …" with the right mouse.
- [ ] Turn off **Smooth scrolling** for one mouse: it goes back to normal, unsmoothed clicks, while the other stays smooth.
- [ ] Quit and relaunch Glyo: your preset, sliders and per-mouse options are still set.

**Playground and reference recordings** (Settings → Scrolling → Playground)
- [ ] The long list and the canvas scroll with the current settings. Changing the preset from the menu at the top applies right away.
- [ ] **Record reference**: record all six (trackpad gentle and hard flick, MX Master slow and free-spin, G304 slow and fast). Each shows ✓ when saved. I'll use these to tune "Natural" against your own trackpad.

**Safety**
- [ ] Press ⌃⌥⌘G while a glide is running: it stops at once, and the mice scroll normally (unsmoothed) while paused.
- [ ] The ⌥ debug menu shows p99 still well under 1000 µs after a few minutes of scrolling.
- [ ] Simulate 1 s Stall while scrolling: scrolling keeps working (unsmoothed) during the stall and recovers afterwards.

---

## M3 Buttons and gestures

Setup: Logi Options+ quit. Run `make run`, then menu → Settings… → **Buttons**. Settings apply instantly, with no restart. For now they apply to every mouse; per-mouse and per-app profiles come in M6. The MX Master's gesture and SmartShift buttons come in M4.

**Clicks, double-clicks, holds**
- [ ] Back button → Click: **System → Mission Control**. Pressing back opens Mission Control.
- [ ] Back button → Double-click: **Media → Play / Pause**. A double press plays or pauses music; a single press still opens Mission Control (after a short pause).
- [ ] Forward button → Hold: **Keyboard shortcut…** → record ⌘⇧4. Holding forward for half a second starts a screenshot selection; a quick press still goes forward in Safari.
- [ ] Middle button with only "Hold" set: a quick middle-click still works normally (for example it opens a link in a new tab in Safari).
- [ ] Try **Open app…** (pick Calculator), **Open URL…**, **Run Apple Shortcut…**, **Run shell command…** (`open ~/Downloads`). Each runs when you press the button.

**Click and drag gestures**
- [ ] Back button → turn on **Click and drag for gestures**. Hold it and drag up: Mission Control. Down: App Exposé. Left and right: change Spaces. (This needs "Move left/right a space" turned on in System Settings → Keyboard → Keyboard Shortcuts → Mission Control.)
- [ ] With gestures on, a quick press without dragging still does its Click action.

**Drag to pan**
- [ ] Middle button → **Hold and move to pan**. In Maps, a long web page or the Playground canvas: hold the middle button and move the mouse. The content follows your hand in any direction and the pointer stays still. Release while moving and it keeps gliding; release while still and it stops.
- [ ] After panning, the pointer moves normally again.

**Hold and scroll**
- [ ] Forward button → Hold and scroll: **Zoom**. In Preview, Maps or Safari, hold forward and turn the wheel: it pinch-zooms smoothly.
- [ ] Try **Volume** and **Switch tabs** (Safari). Each wheel click is one step.
- [ ] Holding the button and scrolling doesn't also trigger its Click action.

**Chords**
- [ ] Add chord **Back + Forward** → Show Desktop. Pressing both together shows the desktop, and neither button's own action runs.

**Scroll modifier keys** (Settings → Scrolling → Feel)
- [ ] Precision = ⌥ Option: holding ⌥ while scrolling moves in much smaller steps.
- [ ] Turbo = ⌘ Command: holding ⌘ scrolls much further per click, and doesn't zoom or do anything else in the app.
- [ ] Scroll horizontally = ⇧ Shift: holding ⇧ turns the wheel into horizontal scrolling (try the Playground canvas).

**Safety**
- [ ] ⌃⌥⌘G in the middle of a pan: the panning stops, the pointer is free, and all buttons work normally while paused.
- [ ] Unassigned buttons behave exactly as before Glyo.
- [ ] The ⌥ debug menu still shows p99 well under 1000 µs.

## M4 Logitech

Setup: **uninstall Logi Options+ first** (Logitech's uninstaller, or drag `logioptionsplus` to the Bin and restart the Mac). Quitting isn't enough: its background agent restarts itself and takes over the same buttons and wheel. Then run `make run` and open menu → Settings…

**No Options+, no fight**
- [ ] After uninstalling and restarting, the menu bar menu does *not* show "Another mouse app is running". (If you ever reinstall it, Glyo shows a one-time warning and a line in the menu.)

**The pictures (MX Master over Bluetooth)**
- [ ] **Devices** page: a list of mice on the left, and on the right a drawing of the MX Master, a "What's happening" path (Mouse → Connection → Glyo → Your apps) and a Logitech hardware box.
- [ ] Press back, forward, middle, left and right: each part lights up on the drawing while held, and the Live list says what was pressed.
- [ ] Turn the wheel: an arrow appears beside the wheel and the Live list counts the clicks. A dot runs along the "What's happening" path.
- [ ] Press the gesture button (under your thumb) and rest your thumb on the thumb wheel: both light up too.
- [ ] **Buttons** page: the drawing sits on top. Click a part of it, or just press the real button, and that button's settings appear below.

**Battery and wheel**
- [ ] The MX Master row, the Devices page and the menu bar menu all show the battery percentage (and "charging" when plugged in).
- [ ] Logitech hardware → Wheel: pick **Free-spin**, then **Ratchet**, then **SmartShift (auto)**. The wheel physically changes each time. The Live list says "Wheel switched to …".
- [ ] In SmartShift mode, move the "Free-spin kicks in" slider to the right: you need a harder flick before the wheel spins free.
- [ ] Pointer speed (DPI): drag the slider and let go. The pointer gets faster or slower right away.

**Gesture button and SmartShift button (Buttons page)**
- [ ] Gesture button → Click: Mission Control. Pressing it opens Mission Control.
- [ ] Gesture button → turn on **Click and drag for gestures**. Hold it and move the mouse up, down, left, right: the four actions run, and the pointer stays still while you do it.
- [ ] Gesture button → **Hold and move to pan**: hold it and move. The page pans and glides, like the middle button in M3.
- [ ] SmartShift button → Click: Logitech → **Switch ratchet / free-spin**. It still switches the wheel. Then set Double-click to something else: both work.
- [ ] Chord: add **Gesture button + Back button** → anything. It works.

**Thumb wheel**
- [ ] Thumb wheel touch → "While your thumb rests on the thumb wheel, the main wheel does": **Zoom**. Rest your thumb on the thumb wheel and turn the main wheel: pinch-zoom in Preview or Maps. Lift your thumb: normal scrolling.
- [ ] Turning the thumb wheel still scrolls sideways, smoothly. **Check the direction:** it should go the same way as before Glyo took the thumb wheel over. If it's backwards, tell me.
- [ ] Thumb wheel section → "Turning the thumb wheel": **Volume**. The thumb wheel now changes the volume. Set it back to "Scrolls sideways".

**Safety**
- [ ] With the gesture button set to Mission Control, press ⌃⌥⌘G (emergency off). The gesture button stops doing anything Glyo-related, and the wheel and thumb wheel work normally. Press ⌃⌥⌘G again and it works again.
- [ ] Quit Glyo from the menu. The thumb wheel scrolls sideways normally, without Glyo.
- [ ] Crash test: with the gesture button set, run `pkill -9 Glyo` in Terminal (a hard crash). The thumb wheel may stop scrolling until Glyo starts again. Run `make run`: within a few seconds everything works normally again.
- [ ] Turn the mouse off and on: after a few seconds the gesture button and thumb wheel settings work again by themselves.
- [ ] Logitech hardware → **Restore Device Defaults…** puts the wheel mode and DPI back to how they were before Glyo first changed them.

**G304 (Lightspeed receiver)**
- [ ] Devices → G304: the battery shows (Logitech reports it in rough steps, like 90% then 50%).
- [ ] DPI slider and Report rate (125 to 1000 Hz) change the mouse. If the box says "The mouse kept … DPI. It may be using its onboard profile", tell me: that's the G304's built-in profile mode, and the fix belongs to v2.

## M5 Setup

Setup: `make run`. Both your mice are already known, so setup won't open by itself. Run it by hand from Settings → Devices → **Run Setup Again…**. If you have any other mouse, plug it in: Glyo should open setup for it on its own.

**The drawings**
- [ ] Devices and Buttons pages: the mouse is drawn at a three-quarter angle. You can see its thumb side, and the side buttons and thumb wheel sit on that side. It looks right in both Light and Dark mode (System Settings → Appearance).

**Setup with the G304 (USB receiver)**
- [ ] Devices → G304 → Run Setup Again… The first step shows six shapes plus "Mine's different". **Gaming** is picked, because that's what the G304's file says.
- [ ] Continue. "Scroll the wheel up a little": scroll once and the wheel gets a green check.
- [ ] "Press the Back button": press back. It turns green, and the panel says "Got it: Mouse button 4". Do the same for forward.
- [ ] "Press the DPI button": press it. Nothing happens (it's handled inside the mouse). After about 7 seconds you see "We can't see the DPI button" with Try Again and Skip. Press **Skip**: it gets an orange dashed outline and a cross.
- [ ] Press back again: "That's the Back button again", and nothing new is added.
- [ ] While setup is open, your button actions don't fire (setup has Glyo stand aside). Close setup and they work again.
- [ ] Continue → name it "My G304" → **Save**. A "My G304 is set up" message appears. The Devices page now says "Recognized", and the Buttons page shows back and forward but not DPI.
- [ ] Try **Export…** on the last step: it saves a readable .json file.

**Pressing ahead, extra buttons**
- [ ] Run setup again and pick **Basic** on purpose. When it asks you to scroll, press back instead: Glyo says it found an extra button and suggests **Everyday**. Switch: back is already checked.
- [ ] Click a green-checked part of the drawing: it asks for that button again.

**MX Master**
- [ ] Run setup on the MX Master, pick Productivity. The gesture and SmartShift buttons are already checked (Glyo handles them over Logitech's protocol). Finish it and check the gesture button still works as in M4.

**Rename**
- [ ] Devices → Rename… → "Work mouse". The new name shows in the device list, the Buttons page and the menu bar menu. "Use Original Name" puts it back.

**Mice that send keystrokes** (only if you have a gaming mouse whose extra buttons send keys)
- [ ] Set it up: the panel says "Keystroke F13" (or similar) for that button. Give it an action on the Buttons page: it runs. Pressing the same key on your keyboard still types normally.

**Clean quit**
- [ ] After `make run`, `ls ~/Library/Application\ Support/Glyo/` shows no `diverts-active.json` (Glyo now quits cleanly when stopped).

### Bug fix: smooth scrolling with Logi Options+ running (Nov 11, 2026)

Setup: leave Logi Options+ running, then `make run`.
- [ ] Scroll the MX Master's main wheel up and down on a long web page. It scrolls smoothly and glides on after a flick, the same as with Options+ quit.
- [ ] A fast free-spin flick carries the page far, and stops when you touch the wheel.
- [ ] The trackpad still scrolls exactly as it did before (Glyo leaves it alone).
- [ ] The G304's wheel is still smooth.

### Bug fix: pointer stuck while a scroll glides (Nov 11, 2026)

Setup: `make run`.
- [ ] Flick the MX wheel so the page glides, and move the mouse straight away: the pointer moves freely while the page keeps gliding.
- [ ] Scroll on and off for a minute while moving the pointer between windows: the pointer never sticks.

### Bug fix: the wheel-mode button keeps its choice (Nov 11, 2026)

Setup: `make run`. Settings → Devices → MX Master → Wheel: **SmartShift (auto)**.
- [ ] Scroll slowly: the wheel clicks. Flick it hard: it spins free, then clicks again as it slows.
- [ ] Press the button behind the wheel: it switches to free-spin and stays that way, even after you open and close Settings or change another setting.
- [ ] Quit and start Glyo (or switch the mouse off and on): the wheel goes back to your saved choice.


## M6 Profiles and polish

Setup: `make run`. Have Safari and Figma (or any two apps) open. Glyo asks once for permission to control Music or Spotify the first time you use Now Playing; that's expected.

**Profiles**
- [ ] Settings → Profiles shows **Global** with a "Now" badge. **Add Profile → App → Figma**. Open the Figma card, click **Buttons**, and set the Back button to Mission Control. A banner says "Changes here apply only to Figma". Click **Back to Global**.
- [ ] Switch to Figma and press Back: Mission Control opens. Switch to Safari and press Back: it goes back a page. The switch happens as soon as the app comes forward.
- [ ] In Figma's profile, click **Scrolling** and make it Precise. Scrolling in Figma is short and exact, while Safari keeps your global feel.
- [ ] In the Figma card, **Use Global** next to a change removes just that change.
- [ ] Add a profile for a game or any app, and switch on **Turn Glyo off**. In that app, the wheel scrolls raw (in steps) and buttons do their normal job. Leave the app and Glyo is back.
- [ ] Menu bar: with Figma in front, the menu shows "Profile: Figma" and **Turn Glyo Off in Figma**. Click it: the Profiles page now shows Figma as off. Click again to turn it back on.
- [ ] **Add Profile → Mouse → G304**. Change its Back button. Pressing Back on the G304 uses the new action, while the MX Master's Back is unchanged.
- [ ] Only if you have a second display: **Add Profile → Display**, change its scrolling, and scroll with the pointer on each screen. Each screen uses its own feel.
- [ ] **Import or Export → Export All Profiles…** saves a `.glyoprofile` file. Delete one profile, then **Import Profiles…** that file: it shows what it will add and brings the profile back (under a new name if one with that name already exists).
- [ ] If an exported profile has a script, shell command, app or web link action, import warns about it and offers **Import Without Them**.

**Action ring: apps and fans (revised Nov 13, 2026)**
Your ring is now, clockwise from the top: **Brave, Slack, New tab, Reopen closed tab, Close tab, Show desktop, More, Figma**. Glyo picked Brave because it's your default browser, and Slack and Figma because they come next in your Dock. Copy, Paste and Undo are gone from the ring (still in every action menu).
- [ ] Click Back: the ring opens. Point at each bubble: its name shows, in plain words.
- [ ] Move to **Brave** and click: Brave comes forward (or opens).
- [ ] Rest on **Brave** (or keep moving up past it): a half circle fans out above it with Brave's open windows, **New Tab**, **New Window** and **New Private Window**. Keep moving outward: the bubble you're on lights up and shows its name outside the fan. Click it: it runs. A window bubble brings that window forward.
- [ ] Do the same on **Slack** and **Figma**. Some apps only list their windows, because Glyo only offers "New…" items it finds in the app's File menu. Tell me what each one shows.
- [ ] With a fan open, move back toward the middle, or onto another bubble: the fan folds away.
- [ ] Rest on **More**: Emoji, Last app, Play/Pause, Mission Control and Lock screen fan out to the left. **Last app** jumps back to the app you were in before. Emoji opens your emoji picker. **Lock screen** locks the Mac (I didn't run that one).
- [ ] **New tab**, **Reopen closed tab** and **Close tab** work in Brave.
- [ ] Open the ring near the top of the screen and rest on Brave: the fan turns sideways so it stays on screen.
- [ ] Is the fan easy to hit with your mouse, or are its bubbles too small or too close?
- [ ] Select a word, keep the pointer **on that text**, and open the ring: it opens on Copy, Search, Translate and Define. With the pointer elsewhere, you get your normal ring.
- [ ] Let go in the middle or press Esc: it closes and nothing runs.

**Action ring and thumb wheel: fixes from your Nov 13 test**
- [ ] **Back no longer leaks through.** Click Back while your hand is still moving the mouse, ten times in a row: the ring opens every time and the page never goes back. (Cause: a click that moved more than 14 pt counted as a drag and went to the app as a real Back. Side buttons, and any button that opens the ring, now always click.)
- [ ] **Video tabs in a browser's fan.** Open a YouTube or Netflix video in Brave (or Comet). Rest on Brave in the ring. The first time, the fan ends with **Show Brave tabs**: click it, and macOS asks "Glyo wants to control Brave". Click Allow. Open the ring again: the fan starts with **YouTube · <video name>**. Click it: that tab comes forward, wherever it was.
- [ ] **Reopen what you closed.** Brave's fan also has **Reopen Closed Tab** (or Window), next to New Tab, New Window and New Private Window.
- [ ] **Figma's fan.** Rest on Figma: up to 3 of your most recent Figma files, then Figma's "New…" items (New design file and so on). Click a file: it opens in the Figma app. Tell me if any of them opens in the browser instead.
- [ ] **Add more apps.** Settings → Action Ring → **Apps** shows the apps on your ring. **Add App** lists your open apps, plus Choose from Applications…. Your ring is full, so a new app goes into **More** (the note says so); click × on a chip to take an app off.
- [ ] **Thumb wheel seeks in videos.** Scrolling → Per mouse: click **Allow Brave Browser** (and **Allow Comet**) and allow Glyo when macOS asks. Then play a video on YouTube, Netflix or Hotstar and turn the thumb wheel: it jumps back and forward. On their home, browse, channel and search pages it pages the row under the pointer instead: turn the thumb wheel over a Netflix row, a Hotstar tray or a YouTube shelf and it moves one page per turn, as if you clicked the row's › or ‹ arrow (these sites' rows don't scroll sideways on their own, not even with a trackpad). Off a row, it scrolls sideways as usual. Go from Netflix's browse page into a film and back: within about 2 seconds it switches between paging and seeking. Any other site with a video player (Crunchyroll, a player embedded in another site) seeks too, within about 3 seconds of the page loading; if the arrows don't reach the player, click the video once so it has focus. IINA always seeks. Off switch: **Thumb wheel seeks in videos**.
- [ ] **Wheel turns the volume over a video.** Play a video in the browser (YouTube, Netflix, Crunchyroll, the anime site). With the pointer over the video, scroll up and down: the Mac's volume goes up and down, one step per notch, with the volume HUD, and the page doesn't move. Move the pointer below the video (YouTube's comments, the side list): the page scrolls as usual. Go full screen: the whole screen turns the volume. Spin the wheel freely: the volume climbs steadily, never jumps straight to full. Off switch: Scrolling → Per mouse → **Wheel turns the volume over a video**.

**Action ring: holding instead of clicking**
- [ ] Settings → Action Ring → Open with: pick the gesture button and **Hold**. The Buttons page shows the same thing for that button.
- [ ] Hold, move to a bubble, let go: it runs. A quick tap still does the button's normal click. A fast flick toward a bubble runs it without the ring ever appearing.

**Action ring: scrolling inside it**
- [ ] With the ring open, scroll: the highlight moves bubble by bubble. With a fan open, scrolling moves through the fan instead. The page behind never scrolls while the ring is open.

**Action ring: editing**
- [ ] Settings → Action Ring: click a bubble in the preview to change it (Action, More, Smart or Empty). Pick **Open app…** for an app bubble with its own fan. Drag one bubble onto another to swap them. Change the number of actions (4–8) and the size.
- [ ] **Try It** opens the real ring in the middle of the screen.
- [ ] Choose **Editing: Figma** at the top right and change one bubble. In Figma the ring shows that change; elsewhere it doesn't. **Use the Global Ring** undoes it.

**App menu commands**
- [ ] Buttons → any button → action menu → **App menu command…**. Pick Figma, search "Group", choose Object → Group Selection → **Use This Command**. With two layers selected in Figma, the button groups them.
- [ ] Do the same with **Use it in whichever app is in front** and File → Save: it saves in whatever app you're in.
- [ ] A menu command also works as a ring bubble.

**Polish**
- [ ] Settings → General → **Open Glyo at login**. Log out and back in: Glyo starts. The menu bar also has **Open at Login**, and it matches.
- [ ] Light mode (System Settings → Appearance → Light): every Settings page and the ring look right, with no dark patches or unreadable text. Switch back to Dark and check again.
- [ ] Reduce Motion on (System Settings → Accessibility → Display): pages, the editor and the ring appear without springing or sliding.
- [ ] Full keyboard access (System Settings → Keyboard → Keyboard navigation): Tab moves through the button cards on the Buttons page, Space opens one, Esc closes the editor.
- [ ] Hold ⌥ and click the menu bar icon. The debug section shows a line like "CPU 0.10% since last look · memory 20 MB · launch 230 ms". Leave the mouse alone for a minute, then ⌥-open the menu again: CPU is under 0.5%. Scroll steadily for 10 seconds, then ⌥-open the menu straight away: CPU is under 3%. (Only you can check this one: my test scrolls never reached Glyo.) Memory stays under 60 MB.

## M7 Release

Glide is now called **Glyo**. macOS treats it as a new app, so a few things are asked for again once.

### The rename (do these first)

- [ ] System Settings → Privacy & Security → **Accessibility**: Glyo is in the list and switched on (add it with **+** from `build/Glyo.app` if it's missing). Remove the old **Glide** entry.
- [ ] Same for **Input Monitoring**.
- [ ] Your settings came across: Settings shows your mice, button actions, profiles and action ring as you left them in Glide.
- [ ] Scrolling, a side button, the action ring, the thumb wheel and video seek/volume all work as before.
- [ ] Settings → General → **Open Glyo at login** is on (turn it on again if needed). Remove the old Glide login item if macOS still lists one.
- [ ] Brave: open the ring's Brave bubble. If its tabs are missing, Settings → Scrolling → Per mouse → **Allow** for Brave once more (the Automation permission is per app too).

### The new look

- [ ] Finder and the Dock show the new icon (the white mouse under an arc, on indigo).
- [ ] The menu bar shows the same mark, small. It dims while Glyo is paused (⌃⌥⌘G), and becomes a warning triangle if a permission is missing.
- [ ] Settings → General shows the icon, "Version 1.0.0 (1)", and **License** / **Third-party notices** links that open the files.
- [ ] Settings → General → **Updates** says "This copy of Glyo doesn't update itself" (dev builds never update).

### The published release (built and put on GitHub on Dec 3)

- [ ] Quit the dev Glyo (menu bar → Quit). Download `Glyo-1.0.0.dmg` from https://github.com/ForeignerfromJupiter/glyo/releases/tag/v1.0.0, open it, drag Glyo to Applications, and open it from there: **no** "unidentified developer" or "can't be checked" warning.
- [ ] The installed Glyo asks for its permissions (it's signed differently from the dev build, so once more), then works like the dev build. If a switch is already on but Glyo still asks, macOS is remembering the dev build: run `tccutil reset Accessibility io.github.foreignerfromjupiter.Glyo` and `tccutil reset ListenEvent io.github.foreignerfromjupiter.Glyo`, reopen Glyo and allow again (done on Dec 3).
- [ ] Settings → General → **Updates** shows "Check for updates automatically" (on) and **Check Now**. **Check Now** says Glyo 1.0.0 is the newest version.
- [ ] The menu bar menu has **Check for Updates…**.
- [ ] The GitHub page (README with screenshots), LICENSE and THIRD_PARTY_NOTICES.md read right to you (name, wording, credits).
- [ ] Later, from now on: keep using the installed copy rather than `make run`, so you're on what other people get.

## 1.0.1

The first update. It's the real test that updates work for everyone on 1.0.0.

### The update itself

- [ ] With the installed Glyo 1.0.0 running, menu bar → **Check for Updates…**. Glyo offers 1.0.1 with its release notes.
- [ ] **Install Update** downloads it, quits Glyo and reopens it. Settings → General now says "Version 1.0.1 (2)".
- [ ] Permissions are still on, and scrolling, buttons and the ring work without asking again.

### Request a Feature and Report a Problem

- [ ] The menu bar menu has **Request a Feature…** and **Report a Problem…** under **Help and Feedback**. Settings → General has the same two links.
- [ ] Each opens a small window. **Send on GitHub** stays grey until you type a few words.
- [ ] "Include details about this Mac" shows your Glyo and macOS versions, the Mac model and your mice. Untick it and the details go away.
- [ ] **Send on GitHub** opens the GitHub "new issue" page in your browser with the title, your text and the details filled in, and closes the window. Nothing is sent until you press **Create** there (you can close the page instead).
- [ ] Once there's a feedback email: **Send by Email** appears and opens a filled-in message in Mail.

### Lighter in the background

- [ ] Nothing to see. Turning a permission off in System Settings still shows the warning in the menu bar within about 15 seconds.

## 1.0.3 (released Dec 23, 2026)

### Trackpad slow-down (Dec 23)

1. Settings → Scrolling → Playground → **Compare**. Spin the wheel on A a few times and let the page glide, then switch to B. Try gentle and hard spins, and a free spin.
2. Switch as often as you like, then press **Keep A** or **Keep B**. It tells you which one you picked.
3. Scroll in Brave and Figma: the pick is used there too.
4. If the page stops too early with Trackpad, raise **Glide length** in Feel.
5. Press Compare Again, switch to B, then close Settings without picking: scrolling goes back to what you had.
6. Feel → **Slow-down** shows your pick, and Classic is one click away.
7. Set a key under "Hold a key while scrolling", then pick another preset: the key stays set.

## 1.0.2

### Pointer speed and acceleration (Dec 4)

1. Settings → Devices → your MX: there's a new **Pointer** section. It says "System setting" and describes what System Settings does now.
2. Pick **On**. Move the pointer slowly over small targets, then flick across the screen: slow movements feel steady, fast ones travel far. Do this with acceleration *off* in System Settings → Mouse → Advanced; the MX should still accelerate.
3. Drag **Speed**. The new speed applies when you let go of the slider. 3.0 matches System Settings' fastest.
4. Pick **Off**. The pointer moves in a straight line with your hand. Change "Sensor speed (DPI)" under Logitech hardware to make it faster or slower.
5. Press ⌃⌥⌘G (emergency off): the pointer goes back to how System Settings has it. Press again: Glyo's setting comes back.
6. Quit Glyo: System Settings' pointer comes back. Reopen it: Glyo's setting comes back.
7. With Glyo running and the MX on On (after you dragged Speed), change Tracking speed in System Settings. Within about 3 seconds the MX goes back to Glyo's speed. If you never dragged Speed, the MX follows the new System Settings speed instead.
8. Turn the MX off and on again with Glyo's setting on: within about 3 seconds after it reconnects, Glyo's setting is back.
9. Pick **System setting** again: nothing of Glyo's stays.
10. The G304 keeps its own settings, separate from the MX.

---

## 1.0.4 (released Dec 24, 2026)

A bug-fix version. About 10 minutes with the MX Master 3S. The automatic checks pass; these need a real mouse in a real hand.

**Buttons across apps**
- [ ] Settings → Buttons, "Editing:" set to one app only (for example Figma): give the **gesture button** an action. In that app it does it; in every other app it does what it did before.
- [ ] In that app, hold the gesture button, press ⌘Tab to another app, then let go. The pointer moves freely, and Back, Forward and the wheel all still work.
- [ ] With **Hold and move to pan** on for the middle button: pan a page, and press Back while still holding. The pan ends, Back does its job, and the pointer isn't stuck.
- [ ] Hold Back so the ring opens, press Forward while it's open, let go of both. The ring still works, and so does the next press of each button.

**Setup**
- [ ] Devices → **Run Setup Again**, press a few buttons, close the window halfway. Do that three times. Glyo keeps running.

**Videos**
- [ ] YouTube: the wheel over the player changes the volume, the side wheel skips, and beside the player the page scrolls.
- [ ] Netflix or Hotstar: the side wheel over a row still pages it.

**Other**
- [ ] System Settings → General → Login Items: turn Glyo off. Then in Glyo, Settings → General, turn **Open at Login** on. System Settings opens so you can allow it.
- [ ] Your settings, ring and profiles are all still there after the update.
- [ ] After a day of use, hold ⌥ and open the menu: memory is under 60 MB.

---

## 1.0.5 (released Dec 25, 2026)

- [ ] Scroll a long article with a video in it (a news page, for example) without moving the pointer. The page keeps scrolling when the video slides under the pointer.
- [ ] Let the page come to rest for about a second, then turn the wheel over the video: the volume changes.
- [ ] Scroll again until the video is under the pointer, then move the pointer a little on the video: the wheel changes the volume right away.
- [ ] Scrolling → Per mouse → turn **Finish scrolling the page first** off: the volume takes over at once, as in 1.0.4. Turn it back on.
- [ ] Scrolling → Feel shows **No glide** as the fourth preset, and your own choice is still selected.
- [ ] Optional: with VoiceOver on, the Speed slider reads the same percentage as it shows.

---

## 1.0.6

A new window and a new menu. About 20 minutes, with the MX Master 3S and the G304. The most important things come first, so stop whenever you like. Nobody has seen any of this with a real mouse, a real pointer or a screen that's awake. So say what feels wrong too, not only what's broken.

**1. Get this build (5 minutes)**

Claude gives you a file called `Glyo-1.0.6.dmg` in the chat. It's also in `build/release` in the project folder. It's the real app, signed by you and checked by Apple, only not published: nobody else has it.

First keep a copy of everything, so you can always go back:

- [ ] Glyo in the menu bar → **Quit Glyo**. The icon is gone.
- [ ] In Finder: **Go** → **Go to Folder…**, type `~/Library/Application Support` and press Return. Hold ⌥ and drag the folder **Glyo** to your desktop, so you get a copy. Call it "Glyo settings 1.0.5".

Then the new one:

- [ ] Open `Glyo-1.0.6.dmg` and drag Glyo onto **Applications**. Finder asks about the one that's there: **Replace**.
- [ ] Open Glyo from Applications. It doesn't ask for permissions, and your settings are there.
- [ ] Menu bar → Glyo → **Settings…**, then the gear at the top right: it says you have 1.0.6.

Something is wrong? **Back to 1.0.5:**

1. Quit Glyo from its menu. That also gives you back the Mac's own arrow, and your mouse its own buttons.
2. Get `Glyo-1.0.5.dmg` from https://github.com/foreignerfromjupiter/glyo/releases/tag/v1.0.5, open it, drag Glyo onto **Applications** → **Replace**.
3. In `~/Library/Application Support`, put the folder **Glyo** in the Trash. Copy "Glyo settings 1.0.5" there and call it **Glyo** again.
4. Open Glyo. What you changed in 1.0.6 is gone, and the rest is as it was.

**2. Nothing of yours is lost (2 minutes)**

- [ ] Before you change anything: both mice scroll and every button does its job, as before.
- [ ] Hold Back: your own ring opens, with your apps in it.
- [ ] Glyo doesn't open a window by itself. Your mice aren't new, and the permissions are still there.
- [ ] Menu bar → Glyo → **Settings…** opens the new window on your MX. Close it with Esc. Open Glyo from Applications: the window comes back.

**3. The window (3 minutes)**

- [ ] Click the wheel on the picture. The picture moves in smoothly and the page is there at once. **Whole mouse** goes back.
- [ ] Press Forward, Back and the thumb button on the real mouse, with the pointer over the window: each one opens its page, and its job stays off. Move the pointer off the window: the job works again.
- [ ] Use **Next** a few times, fast. It never gets stuck halfway.
- [ ] On Wheel, pull **Speed** while you scroll in the box under it. You feel it right away. Press **Undo**: it's as it was.
- [ ] Give a button another job, try it in another app, then Undo.
- [ ] Pull the G304's receiver out, and remember which port it was in. (Only switching the mouse off isn't enough: then it's asleep and stays at the top.) Gear → **Mice that aren’t connected**: it's there with the name it has at the top of the window, and what's saved for it. Press **Forget** twice, fast: only that one goes. Then **Undo**, then put the receiver back in the same port: everything of it is as it was. In another port the G304 starts with nothing of its own, and the list says **Saved for another port**. (It's only in the list if something is saved for that mouse alone.)
- [ ] Only if you like: System Settings → Displays → **Larger Text**. The window is smaller, the whole mouse and the pages scroll, and nothing is out of reach. Set it back: the window is as big as before.

**4. Your real mice (3 minutes)**

- [ ] Pointer → **Sensor speed**: pull it, the pointer gets faster. Undo: back to the speed you had.
- [ ] More about the wheel → "clicks, and spins free on a flick": pick another way, and feel the wheel change. Undo.
- [ ] Click the name of the MX → **Put the mouse back to how it was** → Put It Back. Then Undo.
- [ ] Click the G304 at the top: its own picture and its own buttons.
- [ ] At the bottom pick **Only the G304** and change its wheel. The MX stays as it was.

**5. The ring (1 minute)**

- [ ] The ring → **Try It**, then the ring with its button, in the middle of the screen and close to an edge. Near an edge it moves in, and nothing covers the bubbles.
- [ ] Move over the bubbles: each name shows in the middle, and the middle says Cancel again when you're back in it. Flick, rest on an app and let go in the middle: all as before.
- [ ] Rest on an app in the middle of the screen and close to the right edge: the name of each window is easy to read.
- [ ] Drag a bubble onto another on the ring's page: they swap. Undo.

**6. The menu (2 minutes)**

- [ ] Click Glyo in the menu bar: both mice with their battery. Click the G304: it turns grey and scrolls like a plain mouse, and the MX still glides. Click again: it's back.
- [ ] Turn the G304 off in the menu, then switch the MX off and use the G304: after about 6 seconds Glyo works on it. Switch the MX on: the G304 is off again.
- [ ] Hold a button of the G304 while you turn it off and on in the menu: nothing stays stuck.
- [ ] Pause → 15 minutes: the icon goes dim and shows the minutes. **Resume now** ends it. ⌃⌥⌘G pauses right away, and again brings it back.
- [ ] **Turn off, only in** the app you're in: Glyo stops there and works everywhere else. Turn it back on.

**7. How the pointer looks (2 minutes)**

- [ ] Pointer → **How it looks** → pick Ink, then Glass. The arrow changes at once, and so do the hand over a link and the line in text. Shake the mouse: the Mac's big arrow still comes.
- [ ] Turn on **Thread**, **Clicks** and **Scroll**, and use them for a minute. Thread needs a bit more of the processor than we wanted (about 4%): does it feel heavy?
- [ ] Turn on **Spotlight**: everything else goes dark on both screens. Esc ends it.
- [ ] **Back to Normal**: the Mac's own arrow. Then pick one again and quit Glyo from its menu: the Mac's own arrow is back. Open Glyo: yours is back.

**8. With the keyboard (1 minute)**

- [ ] In the window: Cmd-F, type "too fast", Return. You land on the right page. Esc goes to the whole mouse, Esc again closes the window.
- [ ] Cmd-W closes the window, Cmd-M puts it in the Dock. In a field, Cmd-C and Cmd-V work.

**When you have more time**

- [ ] Look at the window in dark and in light, and with Reduce Motion on.
- [ ] Wheel → **Try on a page** → Compare A and B: scroll both and keep one. Undo.
- [ ] Click a mouse's name → **Set up its buttons again**: press each button once, until **Done**. Everything you had set is still there.
- [ ] After **Done** the top right says "… is set up". In **Check this mouse**, each side button you press says under it what the mouse really sends.
- [ ] A mouse Glyo has never met, if you can borrow one: the window opens with its setup, once. Close it: it doesn't come back by itself. "Set Up" in the menu still opens it.
- [ ] System Settings → Privacy & Security → Accessibility: turn Glyo off and on. The window says it needs permission, and notices by itself when it's back.
- [ ] Settings of its own for an app: **Works in** → plus → an app. Change something there, then **Turn Glyo Off Here**. Then forget it: click the three dots beside that button → **Forget …’s Changes…**.
- [ ] The gear → **Save what's different per app to a file…**, then load it again. It says first what it replaces.
- [ ] VoiceOver (⌘F5): go through the whole mouse and the Wheel page, and change Speed with the arrow keys. Every name makes sense.
- [ ] System Settings → Keyboard → **Keyboard navigation** on: Tab reaches every button, and a line shows where you are. (With it off, macOS only lets Tab go to fields.)
- [ ] With an arrow of ours on: close the lid and open it, plug a display in and out, change the resolution. Is the arrow still ours everywhere?
- [ ] An arrow of ours together with a bigger pointer from System Settings → Accessibility → Display. And an app that draws its own pointers.
- [ ] Shift-Command-4, then Space, with Spotlight or Lines on: does the picture get the window you point at?
- [ ] Pause, close the lid until the time is over, open it: Glyo is on again.
- [ ] A mouse at 15% or less: Glyo's icon is red.
- [ ] An external trackpad: it's in the menu with its battery, and Glyo leaves it alone.
- [ ] After a day, hold ⌥ and open the menu: memory is under 60 MB with the window closed.
