# HID++ 2.0 feature notes (facts only)

Collected Nov 9, 2026 for M4. This file holds byte layouts and nothing else: no code from any source was copied. Write the Swift from these tables.

**Source tags**

| Tag | Source | Use |
| --- | --- | --- |
| [L-xNNNN] | Logitech HID++ 2.0 feature docs mirrored at lekensteyn.nl/files/logitech/ (x0000 root, x1b04 **v2**, x2110 v0, x2121 v0, x2201 v1) | Primary |
| [LM path] | LinearMouse @ `93d38f1981427fde98ceca105c794dae32c58b7e` (MIT) | Fact reference |
| [lrb file] | libratbag @ `8235b5bb6032dea15901ab58a8218956f4494d08` (MIT) | Fact reference |
| [openlogi] | `openlogi-hid` crate on docs.rs (MIT OR Apache-2.0), read online | Fact reference |
| [Solaar dump] | Solaar `docs/devices/*.txt` device dumps @ `e7304c4` | Device data |
| [Solaar, confirm] / [logiops, confirm] / [Linux, confirm] | GPL sources, read for confirmation only | Confirm only |

Conventions below: "byte N" means parameter byte N, so byte 0 is packet offset 4. "BE" means big-endian (MSB first). All HID++ multi-byte fields seen so far are BE. "fn N" means function N, sent as `(N << 4) | swID` in packet byte 3.

---

## 10. HID++ 2.0 framing (general)

| Packet offset | Field |
| --- | --- |
| 0 | Report ID: `0x10` short (7 bytes total, 3 param bytes), `0x11` long (20 bytes, 16 param bytes), `0x12` very long (64 bytes) [LM HIDPPProtocol.swift] |
| 1 | Device index: `0xFF` for a directly connected device (USB or Bluetooth); receiver slot `1…6` for a device behind a receiver. Direct-device replies may come back with index `0x00` or `0xFF` [LM HIDPPProtocol.swift, HIDPPTransport.swift] |
| 2 | Feature index (from the root lookup). `0xFF` means a 2.0 error report |
| 3 | High nibble = function or event number, low nibble = software ID |
| 4… | Parameters |

- **Software ID:** a 4-bit tag the host picks (`1…15`) and puts in the low nibble of byte 3. The device echoes it in the reply. LinearMouse uses `0x8`; the Linux driver uses `0x1` [LM HIDPPProtocol.swift] [Linux, confirm].
- **Events vs. replies:** device-initiated events carry software ID **0** in the low nibble, and the high nibble is the event number. A reply matches a request when the feature index and the whole byte 3 (function + our nonzero swID) match [LM HIDPPTransport.swift] [Linux, confirm]. Pick a nonzero swID so an event can never be mistaken for a reply.
- **Report length:** LinearMouse sends long (`0x11`) when the device's max output report size is at least 20, otherwise short [LM HIDPPTransport.swift]. Bluetooth Logitech mice are commonly long-only (see the uncertain list).
- **2.0 error report:** offset 2 = `0xFF`, 3 = feature index of the failed request, 4 = the failed request's byte 3 (function + swID), 5 = error code [LM HIDPPTransport.swift] [Linux, confirm].

| 2.0 error code | Meaning [lrb hidpp-generic.h] |
| --- | --- |
| 0x00 | No error |
| 0x01 | Unknown |
| 0x02 | Invalid argument |
| 0x03 | Out of range |
| 0x04 | Hardware error |
| 0x05 | Logitech internal / "not allowed" (Linux names it not allowed) |
| 0x06 | Invalid feature index |
| 0x07 | Invalid function ID |
| 0x08 | Busy (retry; Linux retries up to 3 times) |
| 0x09 | Unsupported |

- **1.0 error report:** offset 2 = `0x8F`, 3 = sub-ID of the failed request, 4 = register address, 5 = error code. Codes `0x01…0x0C`: invalid sub-ID, invalid address, invalid value, connect fail, too many devices, already exists, busy, unknown device, resource error, request unavailable, invalid param value, wrong PIN [lrb hidpp-generic.h].

### Root 0x0000 (always index 0) and Feature Set 0x0001

| Feature | fn | Request | Reply |
| --- | --- | --- | --- |
| 0x0000 | 0 getFeature | 0–1 featureID (BE) | 0 featureIndex (0 = not present), 1 featureType flags (obsolete / hidden / engineering, high bits), 2 featureVersion [L-x0000] [lrb hidpp20.c] |
| 0x0000 | 1 getProtocolVersion | 0 = 0, 1 = 0, 2 pingData (nonzero, random) | 0 protocol major, 1 protocol minor / targetSw, 2 echoes pingData [L-x0000] |
| 0x0000 | event 0 | — | noOperation (no data; ignore) [L-x0000] |
| 0x0001 | 0 getCount | — | 0 count (does not include root) [lrb hidpp20.c] |
| 0x0001 | 1 getFeatureID | 0 index | 0–1 featureID (BE), 2 type, 3 version [lrb hidpp20.c] |

Ping (fn 1 with a nonzero pingData) is the documented way to check a device is alive and to resync after a timeout [L-x0000].

### Reconnect: 0x1D4B Wireless Device Status, event 0

| Byte | Meaning [Solaar, confirm] |
| --- | --- |
| 0 | status (1 = reconnection) |
| 1 | request: 1 = device asks software to reconfigure it |
| 2 | reason: 1 = power switch turned on |

On this event, re-apply all temporary state (diverts, wheel modes). Temporary diverts and remaps are reset by a HID++ configuration reset [L-x1b04].

---

## 1. 0x1B04 Reprog Controls V4

MX Master 3S reports **V5**, MX Master 4 V6 [Solaar dump]. The public Logitech doc we have is only **v2** (adds rawXY). The extra bits for v3 and later (forceRawXY, analytics, raw wheel) come from Solaar/LinearMouse naming and are marked as such.

| fn | Name | Request | Reply |
| --- | --- | --- | --- |
| 0 | getCount | — | 0 count [L-x1b04] |
| 1 | getCidInfo | 0 index (0-based) | 0–1 CID (BE), 2–3 TID (task ID, BE), 4 flags (low byte), 5 position, 6 group, 7 gmask (bit n = group n+1), 8 additional flags (high byte) [L-x1b04] [LM LogitechHIDPPDeviceMetadataProvider.swift] |
| 2 | getCidReporting | 0–1 CID (BE) | 0–1 CID, 2 reporting flags (low byte), 3–4 remap CID (BE; 0 = mapped to itself), 5 reporting flags (high byte, newer versions) [L-x1b04] [LM …MetadataProvider.swift] |
| 3 | setCidReporting | 0–1 CID, 2 flags + valid bits (low), 3–4 remap (BE; **0 = don't change**), 5 flags + valid bits (high, newer versions) | Echo of the request [L-x1b04] |

**getCidInfo flags (byte 4 = bits 0–7, byte 8 = bits 8–15)**

| Bit | Mask (16-bit) | Name | Meaning |
| --- | --- | --- | --- |
| 0 | 0x0001 | mouse | It is a mouse button [L-x1b04] |
| 1 | 0x0002 | fkey | On the F-key row [L-x1b04] |
| 2 | 0x0004 | hotkey | Non-standard key [L-x1b04] |
| 3 | 0x0008 | fntog | Affected by Fn toggle [L-x1b04] |
| 4 | 0x0010 | reprog | Can be remapped [L-x1b04] |
| 5 | 0x0020 | divert | Can be temporarily diverted [L-x1b04] |
| 6 | 0x0040 | persist | Can be persistently diverted [L-x1b04] |
| 7 | 0x0080 | virtual | Not a physical control (flags 0x80, pos 0, gmask 0) [L-x1b04] |
| 8 | 0x0100 | rawXY | Can divert raw XY while held (gesture button) [L-x1b04] |
| 9 | 0x0200 | forceRawXY | Can force raw XY diversion [LM] [Solaar, confirm] |
| 10 | 0x0400 | analyticsKeyEvents | Can report analytics key events [Solaar, confirm] |
| 11 | 0x0800 | rawWheel | Can divert raw wheel [Solaar, confirm] |
| 12–15 | — | unused | |

**get/setCidReporting flags (byte 2 = bits 0–7, byte 5 = bits 8–15).** Each flag's "valid" bit sits one bit above it. On set, a flag is applied only when its valid bit is 1; valid = 0 leaves it alone [L-x1b04] [Solaar, confirm].

| Bit | Mask | Name | Notes |
| --- | --- | --- | --- |
| 0 | 0x0001 | divert | Temporary divert (events go to HID++ event 0) [L-x1b04] |
| 1 | 0x0002 | dvalid | Set only [L-x1b04] |
| 2 | 0x0004 | persist | Persistent divert (survives reset; Glide must never use it) [L-x1b04] |
| 3 | 0x0008 | pvalid | [L-x1b04] |
| 4 | 0x0010 | rawXY | Divert the control **and** raw mouse motion while it is held [L-x1b04] |
| 5 | 0x0020 | rvalid | [L-x1b04] |
| 6 | 0x0040 | forceRawXY | [LM] [Solaar, confirm] |
| 7 | 0x0080 | fvalid | Inferred from the "one bit above" pattern [Solaar, confirm] |
| 8 | 0x0100 | analyticsKeyEvents | [Solaar, confirm] |
| 9 | 0x0200 | avalid | Inferred (Solaar has seen 0x200 set on an M510) |
| 10 | 0x0400 | rawWheel | [Solaar, confirm] |
| 11 | 0x0800 | wvalid | Inferred |

- Divert on: byte 2 = `0x03`. Divert off: byte 2 = `0x02`. Remap `0x0000`, byte 5 omitted (LinearMouse) [LM …MetadataProvider.swift].
- Divert + rawXY on: byte 2 = `0x33` (divert, dvalid, rawXY, rvalid). Off: `0x22`.
- Solaar deliberately does not send byte 5, in case older devices misbehave [Solaar, confirm]. Send it only when touching analytics or raw wheel.
- Temporary divert, rawXY and remap reset on a HID++ configuration reset (remap goes back to the control's own CID) [L-x1b04].

**Events**

| Event | Name | Layout |
| --- | --- | --- |
| 0 | divertedButtons | 0–1 CID1, 2–3 CID2, 4–5 CID3, 6–7 CID4 (all BE). Lists the diverted controls held **now**: 0–4 entries, packed in press order, zero-filled. A release is an event with that CID missing; all-zero = none held. Not sent on config changes [L-x1b04] |
| 1 | divertedRawXY | 0–1 dx, 2–3 dy (BE, **signed** int16). Only while a rawXY-diverted control is held; press/release still come through event 0 [L-x1b04] (signedness: [Solaar, confirm] [LM]) |
| 2 | analyticsKeyEvents | Exists (address 0x20) [Solaar, confirm]. Layout unknown |
| ? | raw wheel | Layout and event number unknown |

**Cursor while rawXY is diverted:** the doc says all raw mouse motion goes to software while the control is held. So the cursor stops moving and Glide receives dx/dy instead. Normal motion comes back on release [L-x1b04]. This is the MX "gesture button" model. Whether forceRawXY diverts motion *without* a press is unconfirmed.

**Known CIDs**

| CID | Control | TID / notes |
| --- | --- | --- |
| 0x0050 | Left button | Never divert [LM] |
| 0x0051 | Right button | Never divert [LM] |
| 0x0052 | Middle button | [Solaar, confirm] [LM] |
| 0x0053 | Back | [Solaar, confirm] [LM] |
| 0x0056 | Forward | [Solaar, confirm] [LM] |
| 0x00C3 | Gesture (thumb) button | TID 0x00A9 "gesture button navigation" on MX Master [Solaar, confirm] [LM] |
| 0x00C4 | SmartShift / mode-shift button (top) | [Solaar, confirm] |
| 0x00D7 | Virtual gesture button | Flags: divert + virtual + rawXY + forceRawXY, group 3 [Solaar dump] [LM] |
| 0x00D0 | Alternate gesture button CID (other models) | [LM] |
| 0x00CE/0x00CF, 0x00D9/0x00DB | Alternate back/forward (other models) | [LM] |

MX Master 3S exposes exactly 8 controls: 0x50, 0x51, 0x52, 0x53, 0x56, 0xC3, 0xC4, 0xD7. 0x52–0xC4 are reprog + divert + rawXY [Solaar dump]. The thumb wheel is **not** a CID; it is feature 0x2150. Watch out: Solaar lists *feature* `0x00C3` (DFU control) on the 3S. That is a feature ID, not CID 0x00C3.

---

## 2. 0x2110 SmartShift and 0x2111 SmartShift Enhanced

**Which one:** MX Master 3S (fw RBM 22.00.B0003) reports **0x2110 V0** [Solaar dump]. MX Master 4 reports **0x2111 V0** [Solaar dump]. openlogi claims 3S uses 0x2111, which conflicts. Probe 0x2111 first, then fall back to 0x2110 (logiops does the same) [logiops, confirm]. G304 has neither.

The function numbers differ: 0x2111 inserts getCapabilities at fn 0, so every other function moves up one [openlogi] [logiops, confirm] [Solaar, confirm].

**0x2110 [L-x2110]**

| fn | Name | Request | Reply |
| --- | --- | --- | --- |
| 0 | getRatchetControlMode | — | 0 wheelMode, 1 autoDisengage, 2 autoDisengageDefault |
| 1 | setRatchetControlMode | 0 wheelMode, 1 autoDisengage, 2 autoDisengageDefault | Echo |

**0x2111 [logiops, confirm] [openlogi] [Solaar, confirm]**

| fn | Name | Request | Reply |
| --- | --- | --- | --- |
| 0 | getCapabilities | — | 0 flags (bit 0 = tunable torque supported), 1 default autoDisengage, 2 default torque, 3 max force |
| 1 | getRatchetControlMode | — | 0 wheelMode, 1 autoDisengage, 2 current torque (1–100 %, 0 if unsupported) |
| 2 | setRatchetControlMode | 0 wheelMode, 1 autoDisengage, 2 torque | Echo (assumed) |

**Values**

| Field | Values |
| --- | --- |
| wheelMode | 0 = don't change (set only), **1 = freespin**, 2 = ratchet (SmartShift or fixed ratchet). Reading 2 does not mean the ratchet is engaged right now: it stays 2 while auto-disengaged [L-x2110] |
| autoDisengage | 0x00 = don't change (set only); 0x01–0xFE = release the ratchet above N/4 wheel turns per second; **0xFF = ratchet always engaged** [L-x2110] |
| autoDisengageDefault (2110 only) | Same encoding. Stored in NVM; copied into autoDisengage on HID reset [L-x2110] |
| torque (2111) | 1–100 (% of max force). Solaar writes `00 00 <torque>` to change only torque, which implies 0 = don't change for mode and autoDisengage on 2111 too. On MX Master 4 a torque change only takes effect if wheelMode is rewritten too [Solaar, confirm] |

- Out-of-box (2110): mode 2, autoDisengage 16, default 16 [L-x2110].
- A nonzero wheelMode write drives the motor right away. Changing only autoDisengage does not, except that in ratchet mode, writing 0xFF engages immediately. autoDisengage has no effect in freespin [L-x2110].
- wheelMode and autoDisengageDefault live in NVM (persist across power-off) [L-x2110]. Restore the user's original values on quit.
- No events. A mode change makes 0x2121 send its ratchetSwitch event 1 [L-x2110].

---

## 3. 0x2121 Hi-res wheel [L-x2121 v0]

MX Master 3S: V1, multiplier **15**, hasInvert, hasSwitch [Solaar dump].

| fn | Name | Request | Reply |
| --- | --- | --- | --- |
| 0 | getWheelCapability | — | 0 multiplier N (one ratchet notch = N counts), 1 capabilities: bit 3 = hasInvert, bit 2 = hasSwitch (ratchet switch); others reserved |
| 1 | getWheelMode | — | 0 mode: bit 0 = target (0 HID, 1 HID++ events), bit 1 = resolution (0 low, 1 high), bit 2 = invert |
| 2 | setWheelMode | 0 mode (same bits) | 0 mode echo |
| 3 | getRatchetSwitchState | — | 0 bit 0: 0 = free wheel, 1 = ratchet engaged |

- No "valid" bits: set writes all three. Read-modify-write (LinearMouse does this) [LM HiResWheel.swift].
- The capability layout for v1 may add a "ratchets per rotation" byte. Not in v0 doc, and logiops reads only bytes 0–1 [logiops, confirm]. Unconfirmed.
- Resolution applies to both native HID and diverted output. **Invert applies only to native HID**, never to HID++ events [L-x2121].
- **Divert (target = 1)** stops native wheel reports. If Glide dies with it set, the wheel is dead until reset/reconnect. Put it on the crash-safe divert list.

**Events**

| Event | Name | Layout |
| --- | --- | --- |
| 0 | wheelMovement (only when target = 1) | 0: bit 4 = resolution (1 = high), bits 0–3 = periods (sampling periods merged, capped at 15; normally 1). 1–2 deltaV (BE, **signed** int16; positive = wheel moved away from user) [L-x2121] [Solaar, confirm] [logiops, confirm] |
| 1 | ratchetSwitch | 0 bit 0: 0 = free wheel, 1 = ratchet. Also fires on SmartShift mode changes [L-x2121] [L-x2110] |

**macOS and native hi-res:** with resolution = 1 and target = HID, the device sends N counts per notch in its normal HID wheel report. The device does not use the HID Resolution Multiplier usage for this. Linux reads the multiplier over HID++ and divides itself [Linux, confirm]. macOS does not know the multiplier, so each count acts like a full notch and native scrolling gets about **15× faster** on the 3S. LinearMouse makes hi-res an opt-in setting ("finer vertical wheel steps"). When it is on, LinearMouse divides incoming scroll deltas by the multiplier, and can re-quantize them back to whole notches [LM LogitechHighResolutionWheelNormalizer.swift, SmoothedScrollingTransformer.swift]. The ~15× figure is inferred from that design; verify it live.

---

## 4. 0x2150 Thumb wheel

The Logitech doc (`x2150_thumbwheel_v0.pdf`) was not reachable. Facts are cross-checked from [logiops, confirm], [openlogi] and [Solaar, confirm]. MX Master 3S: V0 [Solaar dump].

| fn | Name | Request | Reply |
| --- | --- | --- | --- |
| 0 | getThumbwheelInfo | — | 0–1 nativeRes (BE u16; counts per revolution in native mode), 2–3 divertedRes (BE u16; counts per revolution when diverted), 4 defaultDirection (bit 0: 1 = positive when turned right/forward, 0 = positive left/back), 5 capabilities (bit 0 timestamp, bit 1 touch, bit 2 proximity, bit 3 single tap), 6–7 timeElapsed (BE u16; unit unknown) |
| 1 | getThumbwheelStatus | — | 0 reporting mode (0 native HID, 1 diverted), 1 bit 0 = inverted, bit 1 = touch now, bit 2 = proximity now |
| 2 | setThumbwheelReporting | 0 mode (0 native, 1 diverted), 1 invert (bit 0) | 0 mode, 1 bit 0 invert |

- No "don't change" or valid bits were found: set writes both mode and invert. Read the status first. Solaar writes `[mode, invert]` as a pair with masks `01 00` / `00 01` [Solaar, confirm]. Any "clear" bits are not documented in what we could reach.
- Invert presumably affects only native HID, like 0x2121 (unconfirmed).

**Event 0 (only when diverted)**

| Byte | Field |
| --- | --- |
| 0–1 | rotation: BE **signed** int16, change since the last report, in divertedRes units [logiops, confirm] [openlogi] [Solaar, confirm] |
| 2–3 | timestamp (BE u16; unit unknown, likely ms) [logiops, confirm] |
| 4 | rotationStatus: 0 inactive, 1 start, 2 active, 3 stop [logiops, confirm] |
| 5 | flags: bit 1 (0x02) touch, bit 2 (0x04) proximity, bit 3 (0x08) single tap [openlogi]; bit 0 unknown |

---

## 5. 0x2201 Adjustable DPI [L-x2201 v1]

MX Master 3S: V2. G304/G305: V1 [Solaar dump].

| fn | Name | Request | Reply |
| --- | --- | --- | --- |
| 0 | getSensorCount | — | 0 count |
| 1 | getSensorDpiList | 0 sensorIdx | 0 sensorIdx, then BE u16 entries from byte 1 until `0x0000` |
| 2 | getSensorDpi | 0 sensorIdx | 0 sensorIdx, 1–2 current DPI (BE), 3–4 default DPI (BE; v0 returns 0) |
| 3 | setSensorDpi | 0 sensorIdx, 1–2 DPI (BE) | 0 sensorIdx, 1–2 DPI echo (v0 does not echo; libratbag accepts 0) [lrb hidpp20.c] |

**DPI list encoding**

| Word | Meaning |
| --- | --- |
| `0x0000` | End of list |
| `0x0001…0xDFFF` | A DPI value (valid range 1–57343) |
| `0xE000` | Unused |
| `0xE001…0xFFFF` | "Hyphen" (top 3 bits 111). Low 13 bits = step. Means "range from the previous value to the next value in this step" |

- List form: up to 6 ascending values + `0x0000`, e.g. `0190 0320 0640 0000` = 400/800/1600 [L-x2201].
- Range form: low, `0xE0xx` step, high, `0x0000`, e.g. `0190 E064 0514 0000` = 400…1300 step 100 [L-x2201].
- libratbag takes any value above 0xE000 as `step = value − 0xE000` and stops at the first zero word [lrb hidpp20.c].
- LinearMouse pages through longer lists by sending `00 00 <page>` and appending each reply's bytes 1… until a `00 00` pair. That paging scheme is not in the v1 doc [LM AdjustableDPI.swift].
- G304/G305: onboard profiles (0x8100) may override DPI. Switch the device to host mode first (0x8100 fn 1 setOnboardMode: 1 = onboard, 2 = host) [lrb hidpp20.c] [Solaar, confirm].
- **0x2202 Extended Adjustable DPI** exists (X/Y separate DPI plus lift-off distance; Solaar reads with fn 5 and writes with fn 6) [Solaar, confirm]. Neither test mouse has it. Skip it.

---

## 6. 0x1000 Battery Status (G304) [lrb hidpp20.c] [Linux, confirm]

| fn / event | Request | Reply |
| --- | --- | --- |
| fn 0 getBatteryLevelStatus | — | 0 level % (discharge level), 1 next reported level %, 2 status |
| fn 1 getBatteryCapability | — | 0 number of levels, 1 flags (bit 0 OSD disabled, bit 1 mileage, bit 2 rechargeable) |
| event 0 | — | Same 3 bytes as fn 0 |

Status: 0 discharging, 1 recharging, 2 charging in final stage, 3 charge complete, 4 recharging below optimal speed, 5 invalid battery type, 6 thermal error, 7 other charging error [lrb hidpp20.h] [Linux, confirm]. The level is coarse (G304 reports 90 → next 50) [Solaar dump].

## 7. 0x1004 Unified Battery (MX Master 3S, V3) [Linux, confirm] [LM]

| fn / event | Reply |
| --- | --- |
| fn 0 getCapabilities | 0 supported-levels bitmask (bit 0 critical, 1 low, 2 good, 3 full), 1 flags (bit 0 rechargeable, **bit 1 state-of-charge % supported**) |
| fn 1 getStatus | 0 state of charge % (valid only if cap bit 1), 1 level bitmask (same bits), 2 charging status, 3 external power status |
| event 0 | Same layout as getStatus |

Charging status: 0 discharging, 1 charging, 2 charging slow, 3 complete, 4 error [Linux, confirm]. External power: 0 = none, nonzero = connected (exact values unconfirmed). If % is unsupported, map the level bits to roughly full 90 / good 50 / low 20 / critical 5 (Solaar's approximation) [Solaar, confirm].

## 8. 0x8060 Report Rate (G304) [lrb hidpp20.c/.h]

| fn | Request | Reply |
| --- | --- | --- |
| 0 getReportRateList | — | 0 bitmask: bit n set = (n+1) ms supported (bit 0 = 1 ms … bit 7 = 8 ms) |
| 1 getReportRate | — | 0 current interval in ms |
| 2 setReportRate | 0 interval in ms | — |

It may need onboard profiles off (host mode) to take effect [Solaar, confirm]. G304 runs at 8 ms (125 Hz) or 1 ms (1000 Hz) [Solaar dump].

**0x8061 Extended Report Rate** (newer gaming mice, not on our test devices): fn 1 = supported list as a 2-byte bitmask (bit 0 8 ms, 1 4 ms, 2 2 ms, 3 1 ms, 4 500 µs, 5 250 µs, 6 125 µs); fn 2 = get (byte 0 = index); fn 3 = set (byte 0 = index) [Solaar, confirm].

## 9. 0x0007 Device Friendly Name (MX Master 3S, V0)

| fn | Request | Reply |
| --- | --- | --- |
| 0 getFriendlyNameLen | — | 0 current name length; per memory also 1 max length, 2 default name length (unconfirmed) |
| 1 getFriendlyName | 0 byte offset | 0 offset echo, 1… up to 15 name bytes (UTF-8) [Solaar, confirm] |
| 2 setFriendlyName | 0 offset, 1… chunk (unconfirmed) | Name length (unconfirmed) |
| 3 resetFriendlyName | — | Name length (unconfirmed) |

Reading is safe. No open-source tool we checked writes it, and LinearMouse only reads names (0x0005/0x0007) [LM HIDPPProtocol.swift]. Treat writing as unsupported until tested. On BLE this name is probably what macOS shows, so read-only is the safe choice.

## 11. Detecting Logi Options+ on macOS

Checked on this Mac (Options+ 2.9.1013853 is installed) plus the Homebrew `logi-options+` cask.

| Component | Bundle ID / label | Executable / path |
| --- | --- | --- |
| **Device agent (owns HID++, does the diverts)** | `com.logi.cp-dev-mgr` (also the launchd label) | `logioptionsplus_agent` in `/Library/Application Support/Logitech.localized/LogiOptionsPlus/logioptionsplus_agent.app`; started by `/Library/LaunchAgents/com.logi.optionsplus.plist` (RunAtLoad, KeepAlive on crash, `--launchd`) [local install] |
| Settings UI | `com.logi.optionsplus` | `/Applications/logioptionsplus.app` [local install] [Homebrew cask] |
| Updater | `com.logi.optionsplus.updater` | `logioptionsplus_updater` (inside the agent bundle); LaunchAgent `com.logi.optionsplus.updater.plist` [local install] |
| Plugin service (Actions SDK) | `com.logi.pluginservice` | `/Applications/Utilities/LogiPluginService.app` (processes `LogiPluginService`, `LogiPluginServiceNative`, `LogiPluginServiceExt`) [local install] |
| Driver host | `com.logi.optionsplus.driverhost` | [Homebrew cask] |

- Detect it by checking running apps for `com.logi.cp-dev-mgr` (the one that matters) or `com.logi.optionsplus`, and watch launch/terminate notifications. Fall back to a process-name check for `logioptionsplus_agent` in case a launchd-started agent doesn't appear among running apps.
- KeepAlive means killing the agent just restarts it. To stop it for good, the user has to uninstall.
- For the G304, also consider Logitech G HUB (believed to be `com.logi.ghub`, agent `lghub_agent`; unverified).

---

## Device feature lists

**MX Master 3S, Bluetooth `046d:b034`** [Solaar dump, fw RBM 22.00.B0003, protocol 4.5]. libratbag lists it only by name: `bluetooth:046d:b034`, driver hidpp20, nothing else [lrb data/devices/logitech-MX-Master-3S.device].

| Idx | Feature | Ver | | Idx | Feature | Ver |
| --- | --- | --- | --- | --- | --- | --- |
| 0 | 0x0000 Root | 0 | | 10 | 0x1814 Change Host | 1 |
| 1 | 0x0001 Feature Set | 0 | | 11 | 0x1815 Hosts Info | 2 |
| 2 | 0x0003 FW Version | 4 | | 12 | 0x2250 XY Stats | 1 |
| 3 | 0x0005 Device Name | 0 | | 13 | **0x2201 Adjustable DPI** | 2 |
| 4 | 0x1D4B Wireless Status | 0 | | 14 | **0x2110 SmartShift** | 0 |
| 5 | 0x0020 Reset | 0 | | 15 | **0x2121 Hi-res Wheel** | 1 |
| 6 | 0x0021 Crypto ID | 1 | | 16 | **0x2150 Thumb Wheel** | 0 |
| 7 | **0x0007 Friendly Name** | 0 | | 17 | 0x2251 Wheel Stats | 0 |
| 8 | **0x1004 Unified Battery** | 3 | | 18 | 0x00C3 DFU Control | 0 |
| 9 | **0x1B04 Reprog Controls V4** | 5 | | 19–35 | Internal/hidden (0x1802, 0x1803, 0x1806, 0x1816, 0x1805, 0x1830, 0x1891, 0x18A1, 0x1E00, 0x1E02, 0x1602, 0x1EB0, 0x1861, 0x9300, 0x9001, 0x1E22, 0x9205) | — |

Feature indexes are per device and per firmware. Always look them up with getFeature and never hard-code them.

**G304 / G305, Lightspeed `046d:4074`** [Solaar dump, fw RQM 68.02.B0021, protocol 4.2]. libratbag: `usb:046d:4074`, driver hidpp20, `Leds=0`, `Quirk=G305`. The quirk: reading the user-profile sector before it was ever written gives ERR_INVALID_ARGUMENT, so fall back to the ROM profiles [lrb data/devices/logitech-g305.device, hidpp20.c].

| Idx | Feature | Ver |
| --- | --- | --- |
| 0 / 1 / 2 / 3 | Root / Feature Set / FW Version (V2) / Device Name | 0 |
| 4 | 0x1D4B Wireless Status | 0 |
| 5 | **0x1000 Battery Status** | 0 |
| 6 | 0x8070 Color LED Effects (no LEDs per libratbag) | 6 |
| 7 | **0x8100 Onboard Profiles** | 0 |
| 8 | 0x8110 Mouse Button Spy | 0 |
| 9 | **0x8060 Report Rate** | 0 |
| 10 | 0x8090 Mode Status | 1 |
| 11 | 0x00C2 DFU Control Signed | 0 |
| 12–25 | Internal/hidden (0x1802, 0x1803, 0x1806, 0x1811, 0x1805, 0x1830, 0x1890, 0x1DF3, 0x1E00, 0x1EB0, 0x1861, 0x18B1, 0x1E22, 0x1801) | — |
| 26 | **0x2201 Adjustable DPI** | 1 |

**G304 has no 0x1B04, 0x2121, 0x2110 or 0x1004.** Its buttons can't be diverted over HID++. Glide handles them with the normal event tap (they're plain HID buttons 1–5). DPI and report rate are the only useful HID++ writes, and both may need host mode (0x8100).

---

## Uncertain / needs live verification

1. **SmartShift feature on the 3S:** Solaar's dump says 0x2110 V0. openlogi says 0x2111. Probe both on Ashik's 3S (newer firmware may differ).
2. **0x1B04 v3+ bits:** forceRawXY/fvalid (0x40/0x80), analytics (0x100/avalid 0x200), rawWheel (0x400/wvalid 0x800), and getCidReporting byte 5 come from Solaar/LinearMouse naming, not a Logitech doc. Event 2 (analytics) and the raw-wheel event layouts are unknown.
3. **forceRawXY behavior:** whether it diverts motion with no button held (used by virtual CID 0x00D7).
4. **dx/dy signedness** in 1B04 event 1 isn't stated in the v2 doc (signed per Solaar/LM; nearly certain).
5. **0x2121 v1 capability byte 2** ("ratchets per rotation"?) on the 3S. Read and log the raw reply.
6. **~15× native speed-up on macOS** with hi-res on and target = HID. Inferred from LinearMouse's normalizer. Measure on the 3S.
7. **0x2150:** timestamp unit, flags bit 0, any clear/reset bits, whether invert affects diverted events, and the 3S's capability bits (tap/touch/proximity likely absent).
8. **0x0007** fn 0 extra bytes and the fn 2/3 layouts; whether writes work at all on BLE.
9. **0x1004** external-power values beyond 0/nonzero.
10. **Long-only reports over Bluetooth:** check `MaxOutputReportSize` on the 3S's vendor (0xFF00/0xFF43) interface before choosing 0x10 vs 0x11.
11. **2201 V2 changes** (3S) beyond v1, and the 3S's real DPI list (expect a range form). Also LinearMouse's list paging (`00 00 <page>`) is not in the v1 doc.
12. **Options+ detection:** confirm `com.logi.cp-dev-mgr` shows up among running apps when started by launchd; G HUB IDs unverified.
13. **0x8100 host mode on G304:** confirm 2201/8060 writes stick without switching to host mode.

## Verified live on Ashik's MX Master 3S (Bluetooth, Nov 9, 2026)

Captured by Glide (`Tests/DeviceKitTests/Fixtures/mx-master-3s-bluetooth-m4.json`). Logi Options+ was still running at the time.

- Long reports (0x11) work over Bluetooth; HID++ 4.5; 36 features.
- **SmartShift is 0x2110** (no 0x2111) on this firmware: ratchet, autoDisengage 12, default 10. (Resolves uncertain item 1.)
- 0x1B04: 8 controls exactly as listed above. 0x52/0x53/0x56/0xC3/0xC4 have flags 0x31 and extra flags 0x05 (rawXY + analytics). 0xD7 is flags 0xA0 / 0x03.
- 0x2121 capability: `0f 1c 18 18` (multiplier 15, bits 2, 3 and 4 set, then 0x18 0x18). Mode read `01`: the wheel was **diverted to HID++ by Options+**.
- 0x2150 info: native 18, diverted 120 per revolution, defaultDirection 0, capabilities 0x0F (timestamp, touch, proximity, single tap), timeElapsed 0x03E8. Status: native, not inverted. (Partly resolves item 7.)
- 0x2201: range form 200…8000 step 50 (`00 c8 e0 32 1f 40`); current 2350, default 1000. (Resolves item 11 for the 3S.)
- 0x1004: capabilities `0f 03` (percent supported); status 55 %, level bits 0x08, discharging.
- Options+ detection: `com.logi.cp-dev-mgr` **does** appear in NSWorkspace's running apps when started by launchd. (Resolves item 12.)
