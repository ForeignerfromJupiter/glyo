# Pointer speed and acceleration: plan (Dec 4, 2026)

Ashik's ask: handle pointer speed and acceleration in more depth, slowly and steadily. **Phases 1 and 2 are done (Dec 4):** see "What we found" and "What's built" below. Custom curves aren't possible for an app (see below).

## Ground rules

- **Never from Mac Mouse Fix.** Its license allows ideas only: don't open its files and don't reuse its numbers. LinearMouse's pointer files were inspired by it, so they aren't copied without asking Ashik (CLAUDE.md).
- **Sources:** Apple's public SDK headers, libinput (MIT; its math may be adapted with a notice), and our own measurements.
- **Glyo changes nothing about the pointer until you change a setting.** Every new option is per mouse and starts at "macOS" (untouched).
- **Restore on quit, pause and crash**, like Logitech diverts: Glyo saves the original values in a journal before writing, and the emergency shortcut puts them back.
- The real-time thread isn't involved. macOS applies the curve itself, so Glyo only writes settings from the main thread.

## What Glyo does today

Nothing with the pointer itself. The only pointer control is Logitech hardware DPI (Devices → Logitech hardware), which changes how many counts the sensor sends per inch.

## How macOS does it (checked on this Mac, Dec 4)

The public SDK (`IOKit/hidsystem/IOHIDEventSystemClient.h`, `IOHIDServiceClient.h`) lets an app list each pointing device ("service") and read or set its properties. Read on Ashik's Mac, without any special permission:

| Device | `HIDPointerAccelerationType` | `HIDMouseAcceleration` | `HIDPointerAcceleration` |
|---|---|---|---|
| MX Master 3S (Bluetooth LE) | `HIDMouseAcceleration` | 196608 = **3.0** (16.16 fixed point; same as System Settings → Mouse → Tracking speed, `com.apple.mouse.scaling` = 3) | 45056 = 0.6875 |
| Built-in trackpad | `HIDTrackpadAcceleration` | none | none |

- **Writing works from an ordinary app.** Writing the MX's current speed back with `IOHIDServiceClientSetProperty` returned success and left it unchanged (a no-op test, so nothing changed for you).
- **Speed is per device.** That means Glyo can give each mouse its own speed. System Settings has one slider for all mice.
- **Custom curves:** `IOHIDParameter.h` names parametric curve keys (`HIDTrackingAccelCurves` with gain linear/parabolic/cubic/quartic and tangent speeds, `HIDAccelIndex`). None are set on these devices today. Whether macOS accepts curves written by an app is **not verified yet**.
- **"Pointer acceleration" off:** System Settings → Mouse → Advanced has an on/off switch. Which property or preference it writes (and whether it can be set per device) is **not verified yet**. Next check: toggle it, then read the properties again (needs you, since it's your system setting).

## What we found (Dec 4, with Ashik's acceleration switched off)

- **The System Settings switch** writes `com.apple.mouse.linear = 1` and pushes `HIDUseLinearScalingMouseAcceleration = 1` to the HID system. The mouse's speed (`HIDMouseAcceleration` = 3.0) doesn't change. macOS's pointer filter then uses a plain multiplier: the MX's accelerator became `IOHIDSimpleAccelerator` with multiplier 3.0 (`hidutil dump services`). Every count from the mouse moves the pointer 3 times as far, slow or fast, so hand tremor is tripled too. That's why it felt unstable.
- **How macOS picks the method** (Apple's open-source `IOHIDPointerScrollFilter.cpp`, APSL, read for facts only): per mouse, the type key `HIDPointerAccelerationType` names which value to read. A negative value means no accelerator (raw 1:1). Linear scaling only applies when the type is `HIDMouseAcceleration` and the linear flag is set. Otherwise it uses user curves (`HIDUserPointerAccelCurves`), then the device's curves (`HIDAccelCurves`), then the acceleration table.
- **What an app may write.** The public SDK only has the "simple" HID client. It may set `HIDMouseAcceleration`, `HIDPointerAcceleration` and `HIDPointerAccelerationType` on a mouse, but macOS refuses new keys such as `HIDUserPointerAccelCurves` and `HIDUseLinearScalingMouseAcceleration` (the client type that can set them is private). **So custom curves are not possible for Glyo** without private API; we stop at speed + on/off, as phase 4 below allowed.
- **Checked live on the MX, each undone within a second:**
  - `HIDMouseAcceleration = -1` → no accelerator at all (1:1).
  - Type `HIDPointerAcceleration` with value 3.0 → `IOHIDPointerAccelerator` + `IOHIDTableAcceleration` (macOS's normal curve), even with the system switch off.
  - `HIDMouseAcceleration = 1.0` → linear multiplier 1.0.

## Why slow moves feel slow, and what helps (Dec 25)

Read from `hidutil dump services` with the MX on *On*, speed 3. The curve's first stretch is nearly flat: output = 0.41 × input up to 2.6 in/s, then 2.0 × and 4.9 ×, with a ceiling from about 206 in/s. macOS prints negative offsets as 0, so the pieces only join up once those are worked out again. macOS assumes 400 counts per inch, so at 3400 DPI the flat stretch ends at a real hand speed of about 0.3 in/s.

Speed 3 is the slider's maximum, so **DPI is the way to lift slow moves**. Calculated from the curve, 3400 → 4000 gives +18% at the slowest, up to about +70% near 0.3 in/s, +20 to 35% at normal speeds and about +5% when very fast. Ashik tried 4000 and it feels better (Dec 25). Pointer speeds above 3 are untested.

## What's built (Dec 4)

- Devices → a mouse → **Pointer**: Acceleration *System setting* (default; Glyo writes nothing) / *On* (macOS's curve for this mouse, with Glyo's speed slider 0–3, even when the system switch is off) / *Off* (1:1; the speed then comes from DPI, which Logitech mice set under Logitech hardware, now labelled "Sensor speed (DPI)").
- `PointerSettings` (GlyoModel) per mouse, `PointerPlan` + `PointerTuner` (DeviceKit). Main thread only; the RT thread isn't involved.
- **Undo:** the original values go to `pointer-journal.json` before the first write. They're put back on any pause (including emergency off and safe mode), on quit, while Logi Options+ runs, and at the next launch after a crash.
- **Re-apply:** every 3 s, only while some mouse has Glyo's values, Glyo reads them back. If System Settings wrote over them, Glyo writes them again and treats the new system values as the ones to restore.
- Tests: `PointerPlanTests` (fixed point, what each mode writes, drift, journal, old settings files).

## What libinput does (MIT, a good model)

From libinput's pointer-acceleration docs:
- **Flat:** one constant factor. Device movement maps 1:1 (times speed) to pointer movement.
- **Adaptive:** speed is measured across recent events in the same direction (a sharp turn or a pause starts over). Slow movement is slowed down (down to 0.3×) for precision; normal speed is 1:1; fast movement speeds up linearly to a maximum (3.5×). Speed is normalised to 1000 DPI, so different mice feel alike.
- **Custom:** the user gives output speed at evenly spaced input speeds (units per ms). Values between points are interpolated, and values past the last point are extrapolated. The factor is output speed ÷ input speed.

That's the vocabulary for Glyo's settings: a speed, plus a curve shape that can be flat, the macOS default, or custom.

## Proposed settings (per mouse, Devices page)

1. **Pointer speed.** A slider with the same scale as System Settings, but per mouse. Default: follow System Settings.
2. **Acceleration:** *macOS* (default, untouched) / *Off* (linear: the same hand movement always travels the same distance, which is good for design and games) / *Custom* (later).
3. **Custom curve (later).** A small editor like the scroll curve: presets (Gentle, macOS-like, Precise for design work, Gaming flat) and drag points. Shown as "how far the pointer moves" against "how fast your hand moves".
4. On Logitech mice, show DPI next to speed with a one-line note: DPI is the sensor, speed is macOS's multiplier.

## How we'll measure (so "feels right" becomes numbers)

A debug "pointer lab" in the Playground:
- read the mouse's raw counts (DeviceKit already reads raw HID input for learn mode) and the pointer's movement at the same time;
- plot gain (pointer pixels ÷ counts) against hand speed (counts per ms), for each macOS speed setting and for Glyo's options;
- record a few standard moves: slow precise, normal, fast across the screen. This gives us macOS's real curve on your Mac, so presets can be defined relative to it, and lets every change be checked against numbers.

## Phases

1. **Verify (needs Ashik, about 5 minutes):** toggle System Settings → Mouse → Advanced → Pointer acceleration and change Tracking speed; I re-read the properties to see what changes. This decides how "Off" is built.
2. **Speed per mouse + Acceleration Off.** Write the properties from the main thread; journal the originals; restore on quit, pause, crash and emergency off; re-apply when a mouse reconnects (macOS resets per-device values then). Tests: fixed-point conversion, journal and restore, re-apply on reconnect. Off by default. Then a live test on your MX and G304.
3. **Pointer lab** (debug only): measure macOS's curve and our "Off".
4. **Custom curves**, if macOS accepts app-written parametric curves (phase 1 tells us). If it doesn't, we stop at speed + Off and write down why. Rewriting pointer movement in Glyo's event tap is **not** planned: moving the pointer ourselves adds lag and fights macOS. Curve math is tested like the scroll engine's (interpolation, extrapolation, libinput's custom-profile examples).
