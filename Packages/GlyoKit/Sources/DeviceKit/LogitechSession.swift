import Foundation
import GlyoModel
import HIDPP
import os

/// What the app wants from one Logitech mouse right now (PRD F8).
public struct LogitechDesired: Equatable, Sendable {
    public var settings: LogitechSettings
    /// Controls (CIDs) to take over, each with whether it also needs raw movement while held.
    public var divert: [UInt16: Bool]
    public var divertThumbWheel: Bool
    public var reverseThumbWheel: Bool
    /// Take over the main wheel in high resolution ("finer wheel steps", off by default). Only while Glyo smooths
    /// this mouse's scrolling: the steps are fractions of a notch, which only Glyo's scroll engine understands.
    public var divertMainWheel: Bool
    /// Logi Options+ is managing the mouse: write nothing at all (no diverts, no releases, no settings).
    public var standAside = false

    public init(settings: LogitechSettings = LogitechSettings(), divert: [UInt16: Bool] = [:],
                divertThumbWheel: Bool = false, reverseThumbWheel: Bool = false, divertMainWheel: Bool = false) {
        self.settings = settings
        self.divert = divert
        self.divertThumbWheel = divertThumbWheel
        self.reverseThumbWheel = reverseThumbWheel
        self.divertMainWheel = divertMainWheel
    }

    /// Hands everything back to the mouse but keeps hardware settings as they are.
    public var releasingInput: LogitechDesired { LogitechDesired(settings: settings) }

    public static var handsOff: LogitechDesired { handsOff(from: LogitechSettings()) }
    /// With what it would be set to, so a change in the meantime is noticed.
    public static func handsOff(from settings: LogitechSettings) -> LogitechDesired {
        var d = LogitechDesired(settings: settings)
        d.standAside = true
        return d
    }
}

/// Simple conversions for the SmartShift slider.
public enum LogitechWheelMath {
    /// Out of the box, SmartShift lets go at 16 (= 4 wheel turns per second).
    public static let defaultAutoDisengage = 16

    /// The slider shows the raw threshold, 1...100 (quarter turns per second).
    public static func threshold(fromAutoDisengage value: Int) -> Int {
        value >= 0xFF || value == 0 ? defaultAutoDisengage : min(max(value, 1), 100)
    }
}

/// One Logitech mouse Glyo talks to over HID++, for as long as it's connected. Lives on the HID++ work
/// queue only; its input router handles notifications on the input queue.
final class LogitechSession: @unchecked Sendable {   // confined to the HID++ work queue
    let id: String
    let endpoint: HIDPPEndpoint
    let router = SessionInputRouter()
    /// Backups are keyed by the mouse's name, so they survive the mouse moving to another port or slot.
    let backupKey: String

    private(set) var state = LogitechDeviceState()
    private var index: [UInt16: UInt8] = [:]
    private var enhancedSmartShift = false
    private var controls: [ReprogControls.ControlInfo] = []
    private var thumbInfo: ThumbWheel.Info?
    private var thumbInverted = false
    private var unifiedHasPercent = false
    private var diverted: [UInt16: Bool] = [:]
    private var thumbDiverted = false
    /// The main wheel is diverted in high resolution ("finer wheel steps").
    private var mainWheelDiverted = false
    /// The wheel's own invert bit, as last read. Kept when diverting or giving the wheel back, even if a read fails.
    private var wheelInverted = false
    private var applied: LogitechDesired?
    /// What "Put it back" couldn't do. It stays said until it worked, or the mouse is set to something else.
    private var notPutBack: String?
    private let log = Logger(subsystem: "io.github.foreignerfromjupiter.Glyo", category: "logitech")

    init(id: String, endpoint: HIDPPEndpoint, name: String?) {
        self.id = id
        self.endpoint = endpoint
        backupKey = name ?? id
    }

    var hasWheel: Bool { state.wheel != nil }
    var hasDPI: Bool { state.dpi != nil }

    // MARK: Reading

    /// Discovers features and reads every setting Glyo shows. Never assumes a feature index.
    ///
    /// `standAside`: another app (Logi Options+) is managing the mouse, so nothing is written, not even crash recovery.
    func attach(features: [UInt16], journal: DivertJournal, backups: LogitechBackupStore, standAside: Bool = false) {
        for feature in [HIDPPFeature.reprogControlsV4, .smartShiftEnhanced, .smartShift, .hiResWheel, .thumbWheel, .adjustableDPI,
                        .reportRate, .unifiedBattery, .batteryStatus, .wirelessStatus] where features.contains(feature.rawValue) {
            if let i = try? endpoint.featureIndex(of: feature.rawValue) { index[feature.rawValue] = i }
        }
        enhancedSmartShift = index[HIDPPFeature.smartShiftEnhanced.rawValue] != nil

        if let i = index[HIDPPFeature.reprogControlsV4.rawValue], let count = try? endpoint.controlCount(index: i) {
            controls = (0..<min(count, 32)).compactMap { try? endpoint.controlInfo(index: i, at: $0) }
            for c in controls {
                log.info("\(self.id, privacy: .public) control \(String(format: "0x%04X", c.cid), privacy: .public) task \(String(format: "0x%04X", c.taskID), privacy: .public) flags \(String(format: "0x%02X/0x%02X", c.flags.rawValue, c.extraFlags.rawValue), privacy: .public)")
            }
        }
        if let i = index[HIDPPFeature.thumbWheel.rawValue] {
            thumbInfo = try? endpoint.thumbWheelInfo(index: i)
            if let status = try? endpoint.thumbWheelStatus(index: i) {
                thumbInverted = status.inverted
                thumbDiverted = status.diverted
            }
        }
        if let i = index[HIDPPFeature.unifiedBattery.rawValue] {
            unifiedHasPercent = (try? endpoint.unifiedBatteryHasPercent(index: i)) ?? false
        }
        if let i = index[HIDPPFeature.hiResWheel.rawValue], let cap = try? endpoint.hiResCapability(index: i),
           let mode = try? endpoint.hiResMode(index: i) {
            state.hiRes = .init(enabled: mode.contains(.highResolution), multiplier: Int(cap.multiplier))
            wheelInverted = mode.contains(.inverted)
            log.info("\(self.id, privacy: .public) hi-res wheel: multiplier \(cap.multiplier), mode 0x\(String(mode.rawValue, radix: 16), privacy: .public)")
        }
        readWheel()
        readDPI()
        readReportRate()
        readBattery()
        state.hasBackup = backups.backup(for: backupKey) != nil

        router.configure { c in
            c.reprogIndex = index[HIDPPFeature.reprogControlsV4.rawValue]
            c.thumbIndex = index[HIDPPFeature.thumbWheel.rawValue]
            c.batteryIndex = index[HIDPPFeature.batteryStatus.rawValue]
            c.unifiedBatteryIndex = index[HIDPPFeature.unifiedBattery.rawValue]
            c.unifiedHasPercent = unifiedHasPercent
            c.wirelessIndex = index[HIDPPFeature.wirelessStatus.rawValue]
            c.hiResIndex = index[HIDPPFeature.hiResWheel.rawValue]
            c.hiResMultiplier = state.hiRes?.multiplier ?? 1
            if let info = thumbInfo, info.nativeResolution > 0 {
                c.thumbUnitsPerStep = max(Int(info.divertedResolution / info.nativeResolution), 1)
            }
        }

        #if DEBUG
        if UserDefaults.standard.bool(forKey: "GlyoDiagnoseLogitech") { logDiagnosis() }
        #endif

        // Crash recovery (upgrade 2): give back anything a previous run left taken over, before anything else.
        if !standAside, let leftover = journal.entry(for: id) {
            log.notice("\(self.id, privacy: .public): releasing \(leftover.controls.count) control(s) left diverted by a previous run")
            if let i = index[HIDPPFeature.reprogControlsV4.rawValue] {
                for cid in leftover.controls { try? endpoint.setControlReporting(index: i, cid: cid, divert: false, rawXY: false) }
            }
            if leftover.thumbWheel, let i = index[HIDPPFeature.thumbWheel.rawValue] {
                try? endpoint.setThumbWheelReporting(index: i, divert: false, invert: thumbInverted)
                thumbDiverted = false
            }
            if leftover.mainWheel == true { setMainWheel(diverted: false) }
            journal.set(DivertJournal.Entry(), for: id)
        }
        publishControls()
    }

    /// Developer diagnosis (`-GlyoDiagnoseLogitech YES`): who currently has each control. Reads only.
    private func logDiagnosis() {
        if let i = index[HIDPPFeature.reprogControlsV4.rawValue] {
            for c in controls where c.divertable {
                if let r = try? endpoint.controlReporting(index: i, cid: c.cid) {
                    log.notice("DIAG \(String(format: "0x%04X", c.cid), privacy: .public): diverted \(r.diverted), rawXY \(r.rawXY), remap \(String(format: "0x%04X", r.remap), privacy: .public)")
                } else {
                    log.notice("DIAG \(String(format: "0x%04X", c.cid), privacy: .public): no answer")
                }
            }
        }
        if let i = index[HIDPPFeature.thumbWheel.rawValue], let st = try? endpoint.thumbWheelStatus(index: i) {
            log.notice("DIAG thumb wheel: diverted \(st.diverted), inverted \(st.inverted)")
        }
        if let i = index[HIDPPFeature.hiResWheel.rawValue], let m = try? endpoint.hiResMode(index: i) {
            log.notice("DIAG wheel mode 0x\(String(m.rawValue, radix: 16), privacy: .public)")
        }
    }

    /// The mouse reconnected: it forgot temporary diverts, so the next apply redoes them.
    func forgetDiverts() {
        diverted = [:]
        thumbDiverted = false
        mainWheelDiverted = false
        router.configure { $0.mainWheelDiverted = false }
        applied = nil
        router.releaseAll()
        publishControls()
    }

    func readWheel() {
        if let i = index[HIDPPFeature.smartShiftEnhanced.rawValue] {
            let caps = try? endpoint.smartShiftCapabilities(index: i)
            if let s = try? endpoint.smartShift(index: i, enhanced: true) {
                state.wheel = .init(freeSpinning: s.status.freeSpinning, autoDisengage: Int(s.status.autoDisengage),
                                    autoDisengageDefault: caps.map { Int($0.autoDisengageDefault) },
                                    torque: caps?.tunableTorque == true ? s.status.torque.map(Int.init) : nil,
                                    supportsTorque: caps?.tunableTorque == true)
            }
        } else if let i = index[HIDPPFeature.smartShift.rawValue], let s = try? endpoint.smartShift(index: i, enhanced: false) {
            state.wheel = .init(freeSpinning: s.status.freeSpinning, autoDisengage: Int(s.status.autoDisengage),
                                autoDisengageDefault: s.autoDisengageDefault.map(Int.init))
        }
    }

    private func readDPI() {
        guard let i = index[HIDPPFeature.adjustableDPI.rawValue], let current = try? endpoint.dpi(index: i) else { return }
        var choices = (try? endpoint.dpiChoices(index: i)) ?? []
        if !choices.contains(current.dpi) { choices = (choices + [current.dpi]).sorted() }
        state.dpi = .init(current: current.dpi, defaultValue: current.defaultDPI, choices: choices)
    }

    private func readReportRate() {
        guard let i = index[HIDPPFeature.reportRate.rawValue], let ms = try? endpoint.reportRate(index: i) else { return }
        let choices = (try? endpoint.reportRateChoices(index: i)) ?? [ms]
        state.reportRate = .init(currentMs: ms, choicesMs: choices.isEmpty ? [ms] : choices)
    }

    func readBattery() {
        if let i = index[HIDPPFeature.unifiedBattery.rawValue], let b = try? endpoint.unifiedBattery(index: i, hasPercent: unifiedHasPercent) {
            setBattery(b)
        } else if let i = index[HIDPPFeature.batteryStatus.rawValue], let b = try? endpoint.batteryStatus(index: i) {
            setBattery(b)
        }
    }

    func setBattery(_ b: BatteryReading) {
        state.battery = .init(percent: b.percent, level: b.level?.rawValue, charging: b.charging, full: b.full)
    }

    // MARK: Applying

    /// Brings the mouse in line with `desired`. Writes only what differs, backing up originals first.
    func apply(_ desired: LogitechDesired, journal: DivertJournal, backups: LogitechBackupStore) {
        log.debug("\(self.id, privacy: .public): apply standAside \(desired.standAside), wheel \(desired.settings.wheelMode?.rawValue ?? "-", privacy: .public) threshold \(desired.settings.smartShiftThreshold ?? -1), dpi \(desired.settings.dpi ?? -1), diverts \(desired.divert.count)")
        if let applied, !applied.standAside, applied.settings != desired.settings { notPutBack = nil }
        state.problem = notPutBack
        if desired.standAside {
            // Another app owns the diverts now. Handing them "back" would switch off its features, so Glyo
            // just forgets what it held, without writing anything to the mouse. The main wheel is the exception:
            // left diverted, it would send its movement only to Glyo, so it's given back first (normal mode).
            if mainWheelDiverted { setMainWheel(diverted: false) }
            diverted = [:]
            thumbDiverted = false
            mainWheelDiverted = false
            router.configure { $0.mainWheelDiverted = false }
            router.releaseAll()
            journal.set(DivertJournal.Entry(), for: id)
            // Without its settings: they haven't reached the mouse, so they're written when that app is gone.
            applied = .handsOff
            state.problem = "Another mouse app is running, so Glyo leaves this mouse's extra features to it."
            publishControls()
            return
        }
        // Hardware settings are written when the saved setting changes, or when the mouse (re)connects (`applied`
        // is nil then). Not every time the app re-applies: the mouse has its own buttons for these (the wheel-mode
        // button, a DPI button), and re-applying would undo a press the moment anything else changed (Nov 11, 2026).
        let before = applied?.settings
        if before?.wheelMode != desired.settings.wheelMode || before?.smartShiftThreshold != desired.settings.smartShiftThreshold
            || before?.smartShiftTorque != desired.settings.smartShiftTorque {
            applyWheel(desired.settings, backups: backups)
        }
        if before?.dpi != desired.settings.dpi { applyDPI(desired.settings.dpi, backups: backups) }
        if before?.reportRateMs != desired.settings.reportRateMs { applyReportRate(desired.settings.reportRateMs, backups: backups) }
        applyDiverts(desired, journal: journal)
        applied = desired
        state.hasBackup = backups.backup(for: backupKey) != nil
    }

    private func applyWheel(_ s: LogitechSettings, backups: LogitechBackupStore) {
        // Read the wheel fresh: the button behind the wheel changes its mode, and the MX doesn't tell us when its wheel
        // isn't diverted, so the remembered state can be stale. Deciding from a stale "ratchet" sent "keep the mode"
        // to a wheel that was really free-spinning, so no setting changed anything (Nov 11, 2026).
        readWheel()
        guard let wheel = state.wheel, s.wheelMode != nil || s.smartShiftThreshold != nil || s.smartShiftTorque != nil,
              let i = index[enhancedSmartShift ? HIDPPFeature.smartShiftEnhanced.rawValue : HIDPPFeature.smartShift.rawValue] else { return }
        let mode = s.wheelMode ?? wheel.mode
        var wantFree = false
        var wantDisengage = wheel.autoDisengage
        switch mode {
        case .freeSpin:
            wantFree = true
        case .ratchet:
            wantDisengage = 0xFF
        case .smartShift:
            wantDisengage = s.smartShiftThreshold.map { min(max($0, 1), 0xFE) }
                ?? (wheel.autoDisengage >= 0xFF ? (wheel.autoDisengageDefault.flatMap { $0 < 0xFF ? $0 : nil } ?? LogitechWheelMath.defaultAutoDisengage) : wheel.autoDisengage)
        }
        let wantTorque = wheel.supportsTorque ? s.smartShiftTorque.map { min(max($0, 1), 100) } : nil
        log.info("\(self.id, privacy: .public): wheel is \(wheel.freeSpinning ? "free-spin" : "ratchet", privacy: .public) disengage \(wheel.autoDisengage); wants \(wantFree ? "free-spin" : "ratchet", privacy: .public) disengage \(wantDisengage)")
        // The mode is always written when a mode is chosen: this only runs when the saved setting changed or the mouse
        // connected, and then the user's choice wins over whatever the button last did.
        let modeChanges = wantFree != wheel.freeSpinning || s.wheelMode != nil
        let disengageChanges = !wantFree && wantDisengage != wheel.autoDisengage
        let torqueChanges = wantTorque != nil && wantTorque != wheel.torque
        guard modeChanges || disengageChanges || torqueChanges else { return }

        backups.record(for: backupKey) { b in
            if b.wheelMode == nil { b.wheelMode = wheel.freeSpinning ? SmartShift.freeSpin : SmartShift.ratchet }
            if b.autoDisengage == nil { b.autoDisengage = UInt8(clamping: wheel.autoDisengage) }
            if b.torque == nil, let t = wheel.torque { b.torque = UInt8(clamping: t) }
        }
        do {
            try endpoint.setSmartShift(
                index: i, enhanced: enhancedSmartShift,
                // Torque only takes effect when the mode is written too (seen on newer mice), so write it whenever torque changes.
                mode: (modeChanges || torqueChanges) ? (wantFree ? SmartShift.freeSpin : SmartShift.ratchet) : nil,
                autoDisengage: disengageChanges ? UInt8(clamping: wantDisengage) : nil,
                torque: torqueChanges ? wantTorque.map { UInt8(clamping: $0) } : nil
            )
        } catch {
            state.problem = "The mouse didn't accept the wheel setting (\(error))."
        }
        readWheel()
    }

    /// Undo: puts the wheel back exactly as it was before a change. The saved settings can't do that alone, because one
    /// that was never chosen means "leave the wheel alone". False if the mouse didn't answer, or isn't Glyo's right now.
    @discardableResult
    func writeWheel(_ old: LogitechDeviceState.Wheel) -> Bool {
        guard applied?.standAside != true else { return false }
        readWheel()
        guard let now = state.wheel, now.freeSpinning != old.freeSpinning || now.autoDisengage != old.autoDisengage || now.torque != old.torque,
              let i = index[enhancedSmartShift ? HIDPPFeature.smartShiftEnhanced.rawValue : HIDPPFeature.smartShift.rawValue] else { return true }
        do {
            try endpoint.setSmartShift(index: i, enhanced: enhancedSmartShift, mode: old.freeSpinning ? SmartShift.freeSpin : SmartShift.ratchet,
                                       autoDisengage: UInt8(clamping: old.autoDisengage), torque: old.torque.map { UInt8(clamping: $0) })
        } catch {
            state.problem = "The mouse didn't take its old wheel setting back (\(error))."
            return false
        }
        readWheel()
        return true
    }

    /// Undo for the sensor, for the same reason as `writeWheel`. False if the mouse didn't answer.
    @discardableResult
    func writeSensor(_ old: LogitechDeviceState.Sensor) -> Bool {
        guard applied?.standAside != true else { return false }
        do {
            if let dpi = old.dpi, let now = state.dpi, now.current != dpi, let i = index[HIDPPFeature.adjustableDPI.rawValue] {
                try endpoint.setDPI(index: i, dpi)
                readDPI()
            }
            if let ms = old.reportRateMs, let now = state.reportRate, now.currentMs != ms, let i = index[HIDPPFeature.reportRate.rawValue] {
                try endpoint.setReportRate(index: i, ms: ms)
                readReportRate()
            }
        } catch {
            state.problem = "The mouse didn't take its old sensor setting back (\(error))."
            return false
        }
        return true
    }

    private func applyDPI(_ want: Int?, backups: LogitechBackupStore) {
        guard let want, let dpi = state.dpi, want != dpi.current, let i = index[HIDPPFeature.adjustableDPI.rawValue] else { return }
        backups.record(for: backupKey) { if $0.dpi == nil { $0.dpi = dpi.current } }
        do {
            try endpoint.setDPI(index: i, want)
        } catch {
            state.problem = "The mouse didn't accept \(want) DPI (\(error))."
        }
        readDPI()
        if state.problem == nil, state.dpi?.current != want {
            state.problem = "The mouse kept \(state.dpi?.current ?? 0) DPI. It may be using its onboard profile."
        }
    }

    private func applyReportRate(_ want: Int?, backups: LogitechBackupStore) {
        guard let want, let rate = state.reportRate, want != rate.currentMs, let i = index[HIDPPFeature.reportRate.rawValue] else { return }
        backups.record(for: backupKey) { if $0.reportRateMs == nil { $0.reportRateMs = rate.currentMs } }
        do {
            try endpoint.setReportRate(index: i, ms: want)
        } catch {
            state.problem = "The mouse didn't accept that report rate (\(error))."
        }
        readReportRate()
    }

    private func applyDiverts(_ desired: LogitechDesired, journal: DivertJournal) {
        let reprog = index[HIDPPFeature.reprogControlsV4.rawValue]
        let thumbIndex = index[HIDPPFeature.thumbWheel.rawValue]
        var want: [UInt16: Bool] = [:]
        if reprog != nil {
            for (cid, rawXY) in desired.divert {
                guard let info = controls.first(where: { $0.cid == cid }), info.divertable else { continue }
                want[cid] = rawXY && info.supportsRawXY
            }
        }
        let wantThumb = desired.divertThumbWheel && thumbIndex != nil
        let wantMain = desired.divertMainWheel && index[HIDPPFeature.hiResWheel.rawValue] != nil && state.hiRes != nil

        // Upgrade 2: the note lists everything that's diverted now or about to be, before any divert happens.
        let union = Set(want.keys).union(diverted.keys)
        journal.set(DivertJournal.Entry(controls: union.sorted(), thumbWheel: wantThumb || thumbDiverted,
                                        mainWheel: wantMain || mainWheelDiverted), for: id)

        router.configure { c in
            var sign: Int32 = (thumbInfo?.positiveIsForward ?? true) ? -1 : 1
            if desired.reverseThumbWheel { sign = -sign }
            c.thumbSign = sign
        }

        if let reprog {
            for (cid, rawXY) in diverted where want[cid] == nil {
                do {
                    try endpoint.setControlReporting(index: reprog, cid: cid, divert: false, rawXY: rawXY ? false : nil)
                    diverted[cid] = nil
                    router.release(control: cid)
                } catch {
                    log.error("\(self.id, privacy: .public): release \(cid) failed: \(String(describing: error), privacy: .public)")
                }
            }
            for (cid, rawXY) in want where diverted[cid] != rawXY {
                do {
                    try endpoint.setControlReporting(index: reprog, cid: cid, divert: true, rawXY: rawXY)
                    diverted[cid] = rawXY
                } catch {
                    state.problem = "Couldn't take over \(LogitechControlNames.name(for: cid)) (\(error))."
                }
            }
        }
        if let thumbIndex, wantThumb != thumbDiverted {
            do {
                try endpoint.setThumbWheelReporting(index: thumbIndex, divert: wantThumb, invert: thumbInverted)
                thumbDiverted = wantThumb
                if !wantThumb { router.releaseThumbTouch() }
            } catch {
                state.problem = "Couldn't take over the thumb wheel (\(error))."
            }
        }
        if wantMain != mainWheelDiverted { setMainWheel(diverted: wantMain) }
        if diverted.isEmpty, !thumbDiverted { router.releaseAll() }
        journal.set(DivertJournal.Entry(controls: diverted.keys.sorted(), thumbWheel: thumbDiverted,
                                        mainWheel: mainWheelDiverted), for: id)
        publishControls()
    }

    /// Diverts the main wheel in high resolution, or gives it back to macOS in normal resolution. The mouse's
    /// own invert bit is kept. While diverted, the wheel's movement arrives only over HID++ (`SessionInputRouter`).
    private func setMainWheel(diverted on: Bool) {
        guard let i = index[HIDPPFeature.hiResWheel.rawValue] else { return }
        if let current = try? endpoint.hiResMode(index: i) { wheelInverted = current.contains(.inverted) }
        var mode: HiResWheel.Mode = wheelInverted ? .inverted : []
        if on { mode.formUnion([.divert, .highResolution]) }
        // Route first when taking over (so no movement is lost), and stop routing only after giving it back.
        if on { router.configure { $0.mainWheelDiverted = true } }
        do {
            try endpoint.setHiResMode(index: i, mode)
            mainWheelDiverted = on
            state.hiRes?.enabled = on
            log.info("\(self.id, privacy: .public): main wheel \(on ? "diverted in high resolution" : "back to normal", privacy: .public)")
        } catch {
            state.problem = on ? "Couldn't switch on finer wheel steps (\(error))." : "Couldn't give the wheel back (\(error))."
        }
        if !mainWheelDiverted { router.configure { $0.mainWheelDiverted = false } }
    }

    private func publishControls() {
        state.controls = controls.filter { !$0.flags.contains(.virtual) }.map {
            .init(cid: $0.cid, divertable: $0.divertable, rawXY: $0.supportsRawXY, diverted: diverted[$0.cid] != nil)
        }
        state.thumbWheelTouch = thumbInfo.map(\.hasTouch)
        state.thumbWheelDiverted = thumbDiverted
    }

    // MARK: Actions

    func toggleWheelMode(backups: LogitechBackupStore) {
        readWheel()   // the mouse's own wheel button changes the mode without telling Glyo
        guard let wheel = state.wheel else { return }
        var s = applied?.settings ?? LogitechSettings()
        s.wheelMode = wheel.freeSpinning ? (wheel.autoDisengage >= 0xFF ? .ratchet : .smartShift) : .freeSpin
        applyWheel(s, backups: backups)
    }

    func nextDPI(backups: LogitechBackupStore) {
        guard let dpi = state.dpi, !dpi.choices.isEmpty else { return }
        // Step through at most 5 evenly spread values, so it's useful on mice with long DPI lists.
        let stops = dpi.choices.count <= 5 ? dpi.choices : (0..<5).map { dpi.choices[$0 * (dpi.choices.count - 1) / 4] }
        let next = stops.first { $0 > dpi.current } ?? stops[0]
        applyDPI(next, backups: backups)
    }

    /// Writes back the values saved before Glyo's first change. What the mouse didn't take stays saved, so it can be
    /// tried again. False, with the problem said, when something is left.
    @discardableResult
    func restoreDefaults(backups: LogitechBackupStore) -> Bool {
        guard let b = backups.backup(for: backupKey) else { return true }
        // Not ours to write while another app runs the mouse.
        if applied?.standAside == true { return false }
        var left = b, failure: String?
        if b.wheelMode != nil || b.autoDisengage != nil {
            do {
                guard let i = index[enhancedSmartShift ? HIDPPFeature.smartShiftEnhanced.rawValue : HIDPPFeature.smartShift.rawValue] else { throw HIDPPError.timeout }
                try endpoint.setSmartShift(index: i, enhanced: enhancedSmartShift, mode: b.wheelMode, autoDisengage: b.autoDisengage, torque: b.torque)
                (left.wheelMode, left.autoDisengage, left.torque) = (nil, nil, nil)
            } catch { failure = "The mouse didn't take its old wheel setting back (\(error))." }
            readWheel()
        }
        if let dpi = b.dpi {
            do {
                guard let i = index[HIDPPFeature.adjustableDPI.rawValue] else { throw HIDPPError.timeout }
                try endpoint.setDPI(index: i, dpi)
                readDPI()
                if state.dpi?.current == dpi { left.dpi = nil } else { failure = "The mouse kept \(state.dpi?.current ?? 0) DPI. It may be using its onboard profile." }
            } catch { failure = "The mouse didn't take its old sensor setting back (\(error))." }
        }
        if let ms = b.reportRateMs {
            do {
                guard let i = index[HIDPPFeature.reportRate.rawValue] else { throw HIDPPError.timeout }
                try endpoint.setReportRate(index: i, ms: ms)
                left.reportRateMs = nil
                readReportRate()
            } catch { failure = "The mouse didn't take its old report rate back (\(error))." }
        }
        backups.keep(left, for: backupKey)
        state.hasBackup = backups.backup(for: backupKey) != nil
        notPutBack = failure
        state.problem = failure
        applied?.settings = LogitechSettings()
        return failure == nil
    }
}
