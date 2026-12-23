import Foundation
import SwiftUI
import AppKit
import ServiceManagement
import WidgetKit
import MechrevoKit
import os

private let appLog = Logger(subsystem: "local.mechrevo.Toolbox", category: "App")
private let coolerLog = Logger(subsystem: "local.mechrevo.Toolbox", category: "WaterCooler")
private let hidLog = Logger(subsystem: "local.mechrevo.Toolbox", category: "HID")

/// Central `@MainActor` state store driving MechrevoToolbox's menu bar panel, Fan & Power tuning
/// window, Settings, WMI hardware hotkey HUD, sleep/wake restoration, and WidgetKit snapshots.
@MainActor
final class ToolboxModel: ObservableObject {
    // MARK: - Live Hardware State
    @Published var state = ToolboxState()
    @Published var capabilities = HardwareCapabilities()
    @Published var battery: BatteryInfo?
    @Published var machine = MachineInfo.read()
    @Published var driverConnected = false
    @Published var driverError: String?
    @Published var lastError: String?
    @Published var lastStatusMessage: String?

    // MARK: - Editable Tuning State (Persisted in UserDefaults)
    @Published var manualCpuPercent: Int = 45
    @Published var manualGpuPercent: Int = 45
    @Published var linkManualFans: Bool = true
    @Published var cpuCurve: [FanCurvePoint] = FanTableData.defaultBalancedCurve
    @Published var gpuCurve: [FanCurvePoint] = FanTableData.defaultBalancedCurve
    @Published var linkCurveToCPU: Bool = true
    @Published var customProfile: CustomPowerProfile = CustomPowerProfile()

    @Published var kbdEffect: KeyboardLightingEffect = .staticColor
    @Published var kbdLevel: Int = 2
    @Published var kbdColor: LEDColor = .cyan
    // ITE 8291 rich lighting preferences
    @Published var kbdIteEffect: Ite8291Effect = .breathing
    @Published var kbdIteMode: IteKeyboardMode = .solid
    @Published var kbdBrightness: Int = 25        // raw device brightness 0...50
    @Published var kbdSpeed: Int = 5              // 0...11 (device units)
    @Published var kbdPalette: Ite8291Palette = .random
    @Published var kbdDirection: Ite8291Direction = .right
    @Published var kbdReactive: Bool = false
    @Published var kbdPaletteSlot: Int = 1        // 1...7 palette slot editor
    @Published var kbdPaletteColors: [LEDColor] = Ite8291KeyboardController.defaultPaletteColors
    @Published var kbdKeys: [[LEDColor]] = KeyGrid.uniform(.cyan)
    @Published var kbdBrush: LEDColor = .cyan
    @Published var kbdSaveToFlash: Bool = false
    /// Windows "灯效睡眠时间" in minutes; 0 = never turn off lights on idle.
    @Published var kbdSleepMinutes: Int = 0
    @Published var lbSleepMinutes: Int = 0
    /// Windows "校准模式": sweeps a bright column across the per-key grid for alignment checks.
    @Published var kbdCalibrationMode: Bool = false
    @Published var kbdProfiles: [KeyboardLightingProfile?] = Array(repeating: nil, count: 5)
    @Published var kbdFirmware: String?
    @Published var lbFirmware: String?

    // ITE 8233 coastline light bar preferences (host-side state; device cannot read back)
    @Published var lbEnabled: Bool = true
    @Published var lbEffect: Ite8291LightBarEffect = .solid
    @Published var lbBrightness: Int = 80         // 0...100
    @Published var lbSpeed: Int = 5               // 1 (fast) ... 10 (slow)
    @Published var lbColors: [LEDColor] = Ite8291LightBarConfig.defaultPalette
    @Published var lbMultiColor: Bool = false
    @Published var lbDirection: Ite8291LightBarDirection = .none
    @Published var lbSaveToFlash: Bool = false
    @Published var lbShowOnSleepAC: Bool = true

    // External water cooler (CoolingSystem LCT22002, BLE) — device has no state readback, host keeps last values.
    /// System telemetry for the Hardware Overview window (GPU util, CPU load, memory).
    @Published var telemetry = SystemTelemetry()
    /// What the host-side Auto logic currently resolves to (0–100 duty), refreshed on the 3 s tick.
    @Published var coolerAutoPumpDuty: Int = 45
    @Published var coolerAutoFanDuty: Int = 40
    @Published var coolerState: CoolerConnectionState = .idle
    @Published var coolerName: String?
    @Published var coolerFirmware: String?
    @Published var coolerMeterOK: Bool?          // raw sample from the last meter reply
    @Published var coolerFlowFaultConfirmed: Bool = false

    // Windows control-center style gears / light menu.
    // -1 = auto, 0...4 = 40/50/60/90/100%, -2 = custom (host-side stepless duty).
    @Published var coolerPumpProfile: CoolerPumpProfile = .auto
    @Published var coolerFanProfile: Int = -1
    @Published var coolerPumpCustomDuty: Int = 50
    @Published var coolerPumpCustomVoltage: CoolerPumpVoltage = .v7
    @Published var coolerFanCustomDuty: Int = 50
    static let coolerFanCustomTag = -2
    static let coolerFanGears = [40, 50, 60, 90, 100]
    /// Cooler fan / pump write coalescing interval while dragging a custom slider.
    private static let coolerCustomApplyDelay: TimeInterval = 0.15
    @Published var coolerLightProfile: CoolerLightProfile = .cyanStatic
    @Published var coolerLightColor: LEDColor = .cyan
    /// Windows control-center "散热策略" and "水箱灯" checkbox flags.
    @Published var coolerStrategy: CoolerStrategy = .smart
    @Published var coolerTankBreath: Bool = false
    @Published var coolerTankColorful: Bool = true
    @Published var coolerTankRotate: Bool = false
    @Published var coolerTankRainbow: Bool = false

    // Legacy raw controls, kept for mrctl / old preferences. Not shown in the panel.
    @Published var coolerPumpOn: Bool = true
    @Published var coolerPumpDuty: Int = 80
    @Published var coolerPumpVoltage: CoolerPumpVoltage = .v12
    @Published var coolerFanOn: Bool = true
    @Published var coolerFanDuty: Int = 80
    @Published var coolerHeadLEDOn: Bool = true
    @Published var coolerHeadColor: LEDColor = .cyan
    @Published var coolerHeadMode: CoolerLEDMode = .staticColor
    @Published var coolerFanLEDOn: Bool = true
    @Published var coolerFanColor: LEDColor = .cyan
    @Published var coolerFanZone: Int = 1

    @Published var coolerPriming: Bool = false
    @Published var coolerAutoConnect: Bool = false {
        didSet { UserDefaults.standard.set(coolerAutoConnect, forKey: Keys.coolerAutoConnect) }
    }

    @Published var showHUD: Bool = true {
        didSet { UserDefaults.standard.set(showHUD, forKey: Keys.showHUD) }
    }
    @Published var persistBatteryWithPulse: Bool = false {
        didSet { UserDefaults.standard.set(persistBatteryWithPulse, forKey: Keys.persistBatteryPulse) }
    }
    @Published var restoreAfterWake: Bool = true {
        didSet { UserDefaults.standard.set(restoreAfterWake, forKey: Keys.restoreAfterWake) }
    }
    @Published var gpuLowByteMode: GpuFanLowByteMode = .auto {
        didSet {
            UserDefaults.standard.set(gpuLowByteMode.rawValue, forKey: Keys.gpuLowByteMode)
            refresh()
        }
    }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() }
                else { try SMAppService.mainApp.unregister() }
                objectWillChange.send()
            } catch {
                lastError = error.localizedDescription
            }
        }
    }

    // MARK: - Private Internals
    private var device: MechrevoDevice?
    private var wmiListener: WMIEventListener?
    private var pollTimer: Timer?
    private var wakeObserver: NSObjectProtocol?
    private var sleepObserver: NSObjectProtocol?
    private var keysApplyWorkItem: DispatchWorkItem?
    private var softwareEffectTimer: Timer?
    private var lightingIdleTimer: Timer?
    private var lightingEventMonitors: [Any] = []
    private let activityThrottleLock = NSLock()
    private var lastInputMark: Date = .distantPast
    private var lastLightingActivity: Date = Date()
    private var kbdSleptForIdle = false
    private var lbSleptForIdle = false
    private var calibrationSavedMode: IteKeyboardMode?
    private var calibrationSavedEffect: Ite8291Effect?
    private var calibrationTick: Int = 0
    private var softwareTick: Int = 0
    private var lastWMIEventTime: Date = .distantPast
    private var lastWMIEventCode: UInt32 = 0
    private var fanBoostCooldownUntil: Date = .distantPast
    private var perfModeCooldownUntil: Date = .distantPast
    private var perfWriteInProgress = false
    private var kbdBacklightCooldownUntil: Date = .distantPast
    private var lastWidgetSnapshot: WidgetSnapshot?
    private var lastWidgetWrite: Date = .distantPast
    private let refreshQueue = DispatchQueue(label: "com.mechrevo.toolbox.refresh", qos: .utility)
    private let telemetryReader = SystemTelemetryReader()
    private var refreshInFlight = false
    private var refreshQueued = false
    private var isBusyBatteryPulse = false
    private var cooler: WaterCoolerController?
    private var coolerMeterTimer: Timer?
    private var coolerPrimingWork: DispatchWorkItem?
    private var coolerConnectedAt: Date?
    private var lastCoolerMeterSample: Bool?
    /// Last processed meter reply counter; each new sample increments the consecutive counters once.
    private var lastCoolerMeterCount = 0
    private var coolerFlowOKCount = 0
    private var coolerFlowFaultCount = 0
    private var coolerLastAutoPump: CoolerPumpProfile?
    private var coolerLastAutoFan: Int?
    /// Last gear frame actually written for each output; nil = unknown, forces the next auto tick to send.
    private var coolerAppliedPumpProfile: CoolerPumpProfile?
    private var coolerAppliedFanProfile: Int?
    /// Last custom (duty, voltageCode) actually written to each output; nil forces a re-send.
    private var coolerAppliedPumpCustom: Int?
    private var coolerAppliedFanCustom: Int?
    private var coolerPumpApplyWork: DispatchWorkItem?
    private var coolerFanApplyWork: DispatchWorkItem?
    /// One-shot check that flips `coolerFlowFaultConfirmed` as soon as the 8 s connected
    /// window has elapsed after the second consecutive bad sample.
    private var coolerFlowConfirmWork: DispatchWorkItem?
    /// Saved EC fan mode observed at launch, to sync `savedFanMode` after wake restores EC state.
    private var savedFanModeAtLaunch: String?
    private var lastLoggedFanMode: String?
    /// Keyboard lighting HID state is only polled every N refresh ticks (each ITE read costs
    /// a feature-report round-trip); 6 ticks * 2 s = 12 s.
    private let kbdHidPollInterval = 6
    private var kbdHidPollCounter = 0
    private var kbdHidLastLevel = 4
    private var kbdHidLastRainbow = false

    private enum Keys {
        static let manualCpu           = "manualCpuPercent"
        static let manualGpu           = "manualGpuPercent"
        static let linkManual          = "linkManualFans"
        static let cpuCurve            = "cpuFanCurveJSON"
        static let gpuCurve            = "gpuFanCurveJSON"
        static let linkCurve           = "linkCurveToCPU"
        static let customProfile       = "customPowerProfileJSON"
        static let kbdEffect           = "kbdEffect"
        static let kbdLevel            = "kbdLevel"
        static let kbdColor            = "kbdColorHex"
        static let kbdIteEffect        = "kbdIteEffect"
        static let kbdIteMode          = "kbdIteMode"
        static let kbdIteStatic        = "kbdIteStatic"
        static let kbdSleepMinutes     = "kbdSleepMinutes"
        static let lbSleepMinutes      = "lbSleepMinutes"
        static let kbdBrightness       = "kbdBrightnessRaw"
        static let kbdSpeed            = "kbdSpeed"
        static let kbdPalette          = "kbdPalette"
        static let kbdDirection        = "kbdDirection"
        static let kbdReactive         = "kbdReactive"
        static let kbdPaletteColors    = "kbdPaletteColorsJSON"
        static let kbdKeys             = "kbdKeysJSON"
        static let kbdBrush            = "kbdBrushHex"
        static let kbdSaveToFlash      = "kbdSaveToFlash"
        static let kbdProfiles         = "kbdProfilesJSON"
        static let lbEnabled           = "lbEnabled"
        static let lbEffect            = "lbEffect"
        static let lbBrightness        = "lbBrightness"
        static let lbSpeed             = "lbSpeed"
        static let lbColors            = "lbColorsJSON"
        static let lbMultiColor        = "lbMultiColor"
        static let lbDirection         = "lbDirection"
        static let lbSaveToFlash       = "lbSaveToFlash"
        static let lbShowOnSleepAC     = "lbShowOnSleepAC"
        static let showHUD             = "showHotkeyHUD"
        static let persistBatteryPulse = "persistBatteryWithPulse"
        static let restoreAfterWake    = "restoreAfterWake"
        static let gpuLowByteMode      = "gpuFanLowByteMode"
        static let savedFnLock         = "savedFnLock"
        static let savedPerfMode       = "savedPerfMode"
        static let savedFanMode        = "savedFanMode"
        static let coolerAutoConnect   = "coolerAutoConnect"
        static let coolerPumpProfile   = "coolerPumpProfile"
        static let coolerFanProfile    = "coolerFanProfile"
        static let coolerPumpCustomDuty = "coolerPumpCustomDuty"
        static let coolerPumpCustomVoltage = "coolerPumpCustomVoltage"
        static let coolerFanCustomDuty = "coolerFanCustomDuty"
        static let coolerLightProfile  = "coolerLightProfile"
        static let coolerLightColor    = "coolerLightColor"
        static let coolerPumpOn        = "coolerPumpOn"
        static let coolerPumpDuty      = "coolerPumpDuty"
        static let coolerPumpVoltage   = "coolerPumpVoltage"
        static let coolerFanOn         = "coolerFanOn"
        static let coolerFanDuty       = "coolerFanDuty"
        static let coolerHeadLEDOn     = "coolerHeadLEDOn"
        static let coolerHeadColor     = "coolerHeadColor"
        static let coolerHeadMode      = "coolerHeadMode"
        static let coolerFanLEDOn      = "coolerFanLEDOn"
        static let coolerFanColor      = "coolerFanColor"
        static let coolerFanZone       = "coolerFanZone"
        static let coolerStrategy      = "coolerStrategy"
        static let coolerTankBreath    = "coolerTankBreath"
        static let coolerTankColorful  = "coolerTankColorful"
        static let coolerTankRotate    = "coolerTankRotate"
        static let coolerTankRainbow   = "coolerTankRainbow"
    }

    init() {
        loadPreferences()
        savedFanModeAtLaunch = UserDefaults.standard.string(forKey: Keys.savedFanMode)
        connectAndStart()
        observeSleepWake()
        startLightingIdleWatcher()
        if coolerAutoConnect {
            coolerConnect()
        }
    }

    deinit {
        pollTimer?.invalidate()
        coolerMeterTimer?.invalidate()
        softwareEffectTimer?.invalidate()
        lightingIdleTimer?.invalidate()
        for m in lightingEventMonitors { NSEvent.removeMonitor(m) }
        coolerPrimingWork?.cancel()
        coolerFlowConfirmWork?.cancel()
        cooler?.disconnect()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        if let sleepObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver)
        }
    }

    // MARK: - Connection & Lifecycle

    func connectAndStart() {
        do {
            let dev = try MechrevoDevice()
            self.device = dev
            self.capabilities = dev.capabilities
            self.driverConnected = true
            self.driverError = nil
            self.lastError = nil
            // ITE 8291 firmware reads are HID round-trips (~10-100 ms each) — never on the main thread.
            refreshQueue.async { [weak self] in
                let kbdFw = dev.readIte8291Firmware()
                let lbFw = dev.readIte8291LightBarFirmware()
                Task { @MainActor [self] in
                    guard let self else { return }
                    if self.kbdFirmware != kbdFw { self.kbdFirmware = kbdFw }
                    if self.lbFirmware != lbFw { self.lbFirmware = lbFw }
                }
            }

            // Re-apply volatile Fn Lock if user had it enabled previously.
            if UserDefaults.standard.bool(forKey: Keys.savedFnLock) {
                _ = try? dev.setFnLock(true)
            }

            // Subscribe to hardware WMI hotkey notifications (Q-Key, Fn+1, Fn+F6/F7, Camera).
            self.wmiListener = WMIEventListener { [weak self] code in
                Task { @MainActor in
                    self?.handleHardwareWMIEvent(code)
                }
            }
        } catch {
            self.device = nil
            self.driverConnected = false
            self.driverError = error.localizedDescription
        }

        refresh()
        startPolling()
    }

    /// The EC's fan mode is hardware truth (volatile registers reset on boot). At startup only,
    /// reconcile the persisted `savedFanMode` with what the EC reports so a stale "boost" from
    /// an earlier session can never be replayed on wake or reboot. Later changes in the same
    /// session are user intent (and are re-applied by `restoreStateAfterWake`), so they are
    /// left alone after the first poll.
    private func reconcileSavedFanModeAtLaunch(_ live: FanControlMode) {
        guard savedFanModeAtLaunch != nil else { return }
        savedFanModeAtLaunch = nil
        let raw = live.rawValue
        if UserDefaults.standard.string(forKey: Keys.savedFanMode) != raw {
            UserDefaults.standard.set(raw, forKey: Keys.savedFanMode)
            appLog.notice("savedFanMode synced to live EC mode: \(raw, privacy: .public)")
        }
    }

    private func startPolling() {
        pollTimer?.invalidate()
        // `.common` keeps sensor polling alive while the menu-bar panel is tracking a slider.
        let t = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        pollTimer = t
    }

    private func observeSleepWake() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                // Give ACPI EC 1.5 s after resume to finish initializing before restoring state.
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                self?.restoreStateAfterWake()
            }
        }
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                // Control Center option: only keep the coastline light bar lit during sleep while on AC.
                guard let self, !self.lbShowOnSleepAC, let dev = self.device, self.capabilities.supportsLightBar else { return }
                var cfg = self.currentLightBarConfig()
                cfg.isOn = false
                try? dev.setIte8291LightBar(cfg)
            }
        }
    }

    private func restoreStateAfterWake() {
        guard restoreAfterWake else { refresh(); return }
        if device == nil { connectAndStart() }
        guard let dev = device else { return }

        if UserDefaults.standard.bool(forKey: Keys.savedFnLock) {
            _ = try? dev.setFnLock(true)
        }
        if let modeRaw = UserDefaults.standard.string(forKey: Keys.savedPerfMode),
           let savedMode = PerformanceMode(rawValue: modeRaw) {
            perfWriteInProgress = true
            perfModeCooldownUntil = Date().addingTimeInterval(3.0)
            _ = try? dev.setPerformanceMode(savedMode, customProfile: savedMode == .custom ? customProfile : nil)
            perfWriteInProgress = false
        }
        if let fanRaw = UserDefaults.standard.string(forKey: Keys.savedFanMode),
           let savedFan = FanControlMode(rawValue: fanRaw) {
            switch savedFan {
            case .auto:   break
            case .boost:  _ = try? dev.setFanBoost(true)
            case .manual: _ = try? dev.setManualFanSpeed(cpuPercent: manualCpuPercent, gpuPercent: linkManualFans ? manualCpuPercent : manualGpuPercent)
            case .curve:  _ = try? dev.setFanCurve(cpuPoints: cpuCurve, gpuPoints: gpuCurve, linkGpuToCpu: linkCurveToCPU)
            }
        }
        reapplyKeyboardLighting()
        if capabilities.supportsLightBar {
            try? dev.setIte8291LightBar(currentLightBarConfig())
        }
        if coolerAutoConnect {
            if let c = cooler, c.state == .ready { applyCoolerAll() } else { setupCoolerIfNeeded().start() }
        }
        refresh()
    }

    // MARK: - Polling & Widget Snapshot

    /// Non-blocking refresh: all blocking EC / HID / IOKit reads run on a serial
    /// background queue; results are published to the main actor only when values
    /// actually changed. Back-to-back requests coalesce into at most one queued run,
    /// so the 2 s poll timer plus user actions can never stall the UI.
    func refresh() {
        // A performance-mode write touches 8+ EC registers in sequence. Reading EC
        // mid-sequence decodes transient register combinations as fake modes and makes
        // the panel highlight jump between tiers. Defer polls until the write finishes.
        guard !perfWriteInProgress else {
            refreshQueued = true
            return
        }
        guard !refreshInFlight else {
            refreshQueued = true
            return
        }
        refreshInFlight = true
        let dev = device
        let gpuMode = gpuLowByteMode
        // Poll the ITE 8291 keyboard-lighting state through HID only every ~12 s (or first tick):
        // each query opens an IOHIDManager/IOHIDDevice pair and costs 2 * 15 ms sleeps.
        let pollKbdHid: Bool
        if kbdHidPollCounter <= 0 {
            kbdHidPollCounter = kbdHidPollInterval
            pollKbdHid = true
        } else {
            kbdHidPollCounter -= 1
            pollKbdHid = false
        }
        let cachedKbdLevel = kbdHidLastLevel
        let cachedKbdRainbow = kbdHidLastRainbow
        let telemetryReader = self.telemetryReader
        refreshQueue.async { [weak self] in
            let batt = BatteryInfo.read()
            let tele = telemetryReader.read()
            var newState: ToolboxState?
            var readError: String?
            if let dev {
                do {
                    newState = try dev.readState(gpuLowByteMode: gpuMode, readKeyboardHID: pollKbdHid)
                    if !pollKbdHid, var st = newState, dev.capabilities.keyboardBackend == .ite8291HID {
                        st.kbdLevel = cachedKbdLevel
                        st.kbdRainbow = cachedKbdRainbow
                        newState = st
                    }
                }
                catch { readError = error.localizedDescription }
            }
            Task { @MainActor [self] in
                guard let self else { return }
                if dev != nil {
                    if let newState, !self.perfWriteInProgress {
                        if self.state != newState { self.state = newState }
                        if !self.driverConnected { self.driverConnected = true }
                        if self.driverError != nil { self.driverError = nil }
                        if pollKbdHid {
                            self.kbdHidLastLevel = newState.kbdLevel
                            self.kbdHidLastRainbow = newState.kbdRainbow
                        }
                        self.reconcileSavedFanModeAtLaunch(newState.fanControlMode)
                        if self.lastLoggedFanMode != newState.fanControlMode.rawValue {
                            self.lastLoggedFanMode = newState.fanControlMode.rawValue
                            appLog.notice("fan mode \(newState.fanControlMode.rawValue, privacy: .public), perf \(newState.performanceMode.rawValue, privacy: .public)")
                        }
                    } else if let readError, self.lastError != readError {
                        self.lastError = readError
                    }
                }
                if self.battery != batt { self.battery = batt }
                if self.telemetry != tele { self.telemetry = tele }
                self.publishWidgetSnapshot()
                self.refreshInFlight = false
                if self.refreshQueued {
                    self.refreshQueued = false
                    self.refresh()
                }
            }
        }
    }

    private func publishWidgetSnapshot() {
        var snap = WidgetSnapshot()
        if driverConnected {
            snap.performanceMode = state.performanceMode.rawValue
            snap.fanMode = state.fanControlMode.rawValue
            snap.fanBoost = state.fanBoost
            snap.chargeLimitPercent = state.chargeLimitPercent
            snap.cpuTempC = state.sensors.cpuTempC
            snap.gpuTempC = state.sensors.gpuTempC
            snap.cpuFanRPM = state.sensors.cpuFanRPM
            snap.gpuFanRPM = state.sensors.gpuFanRPM
            snap.cpuFanDutyPercent = state.sensors.cpuFanDutyPercent
            snap.gpuFanDutyPercent = state.sensors.gpuFanDutyPercent
        }
        // Only reload WidgetKit timelines when meaningful fields changed (ignores timestamp churn).
        var comparableNew = snap; comparableNew.updatedAt = .distantPast
        var comparableOld = lastWidgetSnapshot; comparableOld?.updatedAt = .distantPast
        guard comparableOld != comparableNew else { return }
        // RPM/duty jitter alone must not rewrite widget.json + reload timelines every 2 s.
        // Write immediately on significant changes, otherwise at most every 30 s.
        let significant = isSignificantWidgetChange(old: lastWidgetSnapshot, new: snap)
        let stale = Date().timeIntervalSince(lastWidgetWrite) >= 30
        guard significant || stale else { return }
        snap.write()
        lastWidgetSnapshot = snap
        lastWidgetWrite = Date()
        WidgetCenter.shared.reloadTimelines(ofKind: "MechrevoStatus")
    }

    private func isSignificantWidgetChange(old: WidgetSnapshot?, new: WidgetSnapshot) -> Bool {
        guard let old else { return true }
        if old.performanceMode != new.performanceMode { return true }
        if old.fanMode != new.fanMode { return true }
        if old.fanBoost != new.fanBoost { return true }
        if old.chargeLimitPercent != new.chargeLimitPercent { return true }
        func tempJump(_ a: Int?, _ b: Int?) -> Bool {
            guard let a, let b else { return a != b }
            return abs(a - b) >= 3
        }
        return tempJump(old.cpuTempC, new.cpuTempC) || tempJump(old.gpuTempC, new.gpuTempC)
    }

    // MARK: - Actions: Performance Mode & Custom Power

    func setPerformanceMode(_ mode: PerformanceMode, showFeedbackHUD: Bool = false) {
        guard let dev = device else { return }
        perfWriteInProgress = true
        // EC emits delayed WMI echoes after mode register writes; 3 s swallows them
        // so an echo can never be mistaken for a second physical Q-Key press.
        perfModeCooldownUntil = Date().addingTimeInterval(3.0)
        fanBoostCooldownUntil = Date().addingTimeInterval(2.5)
        defer {
            perfWriteInProgress = false
            refresh()
        }
        do {
            try dev.setPerformanceMode(mode, customProfile: mode == .custom ? customProfile : nil)
            UserDefaults.standard.set(mode.rawValue, forKey: Keys.savedPerfMode)
            lastError = nil
            if showFeedbackHUD && showHUD {
                HUD.shared.show(.performance(mode))
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func applyCustomPowerProfile() {
        guard let dev = device else { return }
        let safe = customProfile.validated()
        customProfile = safe
        savePreferences()
        perfWriteInProgress = true
        perfModeCooldownUntil = Date().addingTimeInterval(3.0)
        fanBoostCooldownUntil = Date().addingTimeInterval(2.5)
        defer { perfWriteInProgress = false }
        do {
            try dev.applyCustomPowerProfile(safe)
            UserDefaults.standard.set(PerformanceMode.custom.rawValue, forKey: Keys.savedPerfMode)
            lastError = nil
            lastStatusMessage = L("Applied PL1 %dW · PL2 %dW · PL4 %dW", safe.pl1Watts, safe.pl2Watts, safe.pl4Watts)
            refresh()
            if showHUD { HUD.shared.show(.performance(.custom)) }
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: - Actions: Fan Control

    func setFanMode(_ mode: FanControlMode) {
        switch mode {
        case .auto:   setFanAuto()
        case .boost:  setFanBoost(true)
        case .manual: applyManualFanSpeed()
        case .curve:  applyFanCurve()
        }
    }

    func setFanAuto(showFeedbackHUD: Bool = false) {
        guard let dev = device else { return }
        fanBoostCooldownUntil = Date().addingTimeInterval(2.5)
        do {
            try dev.setFanAuto()
            UserDefaults.standard.set(FanControlMode.auto.rawValue, forKey: Keys.savedFanMode)
            lastError = nil
            lastStatusMessage = L("Restored automatic EC fan control")
            refresh()
            if showFeedbackHUD && showHUD { HUD.shared.show(.fanMode(.auto)) }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func setFanBoost(_ on: Bool, showFeedbackHUD: Bool = false) {
        guard let dev = device else { return }
        fanBoostCooldownUntil = Date().addingTimeInterval(2.5)
        do {
            try dev.setFanBoost(on)
            UserDefaults.standard.set((on ? FanControlMode.boost : FanControlMode.auto).rawValue, forKey: Keys.savedFanMode)
            lastError = nil
            refresh()
            if showFeedbackHUD && showHUD { HUD.shared.show(.fanBoost(on)) }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func applyManualFanSpeed() {
        guard let dev = device else { return }
        let cpu = min(100, max(0, manualCpuPercent))
        let gpu = linkManualFans ? cpu : min(100, max(0, manualGpuPercent))
        manualCpuPercent = cpu
        manualGpuPercent = gpu
        savePreferences()
        fanBoostCooldownUntil = Date().addingTimeInterval(2.5)
        do {
            try dev.setManualFanSpeed(cpuPercent: cpu, gpuPercent: gpu)
            UserDefaults.standard.set(FanControlMode.manual.rawValue, forKey: Keys.savedFanMode)
            lastError = nil
            lastStatusMessage = L("Manual fan speed applied: CPU %d%% · GPU %d%%", cpu, gpu)
            refresh()
            if showHUD {
                HUD.shared.show(.fanMode(.manual, detail: "CPU \(cpu)% · GPU \(gpu)%"))
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func applyFanCurve() {
        guard let dev = device else { return }
        savePreferences()
        fanBoostCooldownUntil = Date().addingTimeInterval(2.5)
        do {
            try dev.setFanCurve(cpuPoints: cpuCurve, gpuPoints: gpuCurve, linkGpuToCpu: linkCurveToCPU)
            UserDefaults.standard.set(FanControlMode.curve.rawValue, forKey: Keys.savedFanMode)
            lastError = nil
            lastStatusMessage = L("Custom 16-step fan curve written to EC")
            refresh()
            if showHUD { HUD.shared.show(.fanMode(.curve)) }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func loadCurvePreset(_ preset: String) {
        switch preset {
        case "quiet":
            cpuCurve = FanTableData.defaultQuietCurve
            gpuCurve = FanTableData.defaultQuietCurve
        case "aggressive":
            cpuCurve = FanTableData.defaultAggressiveCurve
            gpuCurve = FanTableData.defaultAggressiveCurve
        default:
            cpuCurve = FanTableData.defaultBalancedCurve
            gpuCurve = FanTableData.defaultBalancedCurve
        }
        savePreferences()
    }

    // MARK: - Actions: Battery Charge Limit

    func setBatteryChargeLimit(_ percent: Int) {
        guard let dev = device, !isBusyBatteryPulse else { return }
        let pulse = persistBatteryWithPulse
        if pulse {
            isBusyBatteryPulse = true
            lastStatusMessage = L("Persisting charge limit to EC firmware (2.5 s)…")
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let result = Result { try dev.setBatteryChargeLimit(percent, persistWithPulse: true) }
                Task { @MainActor in
                    guard let self else { return }
                    self.isBusyBatteryPulse = false
                    switch result {
                    case .success:
                        self.lastError = nil
                        self.lastStatusMessage = percent >= 100
                            ? L("Battery charge limit disabled (100%)")
                            : L("Battery charge limit set to %d%%", percent)
                    case .failure(let err):
                        self.lastError = err.localizedDescription
                    }
                    self.refresh()
                }
            }
        } else {
            do {
                try dev.setBatteryChargeLimit(percent, persistWithPulse: false)
                lastError = nil
                refresh()
            } catch {
                lastError = error.localizedDescription
            }
        }
    }

    // MARK: - Actions: Quick Switches & Keyboard Lighting

    func setFnLock(_ on: Bool) {
        guard let dev = device else { return }
        do {
            try dev.setFnLock(on)
            UserDefaults.standard.set(on, forKey: Keys.savedFnLock)
            lastError = nil
            refresh()
            if showHUD { HUD.shared.show(.fnLock(on)) }
        } catch { lastError = error.localizedDescription }
    }

    func setWinKeyLock(_ on: Bool) {
        guard let dev = device else { return }
        do {
            try dev.setWinKeyLock(on)
            lastError = nil
            refresh()
        } catch { lastError = error.localizedDescription }
    }

    func setUsbAlwaysOn(_ on: Bool) {
        guard let dev = device else { return }
        do {
            try dev.setUsbAlwaysOn(on)
            lastError = nil
            refresh()
        } catch { lastError = error.localizedDescription }
    }

    func setAcAutoBoot(_ on: Bool) {
        guard let dev = device else { return }
        do {
            try dev.setAcAutoBoot(on)
            lastError = nil
            refresh()
        } catch { lastError = error.localizedDescription }
    }

    func setCameraEnabled(_ on: Bool) {
        guard let dev = device else { return }
        do {
            try dev.setCameraEnabled(on)
            lastError = nil
            refresh()
            if showHUD { HUD.shared.show(.camera(on)) }
        } catch { lastError = error.localizedDescription }
    }

    func applyKeyboardLighting(effect: KeyboardLightingEffect? = nil, level: Int? = nil, color: LEDColor? = nil, showFeedbackHUD: Bool = false) {
        if let effect { kbdEffect = effect }
        if let level { kbdLevel = min(4, max(0, level)) }
        if let color { kbdColor = color }
        savePreferences()

        guard let dev = device else { return }
        kbdBacklightCooldownUntil = Date().addingTimeInterval(0.6)
        do {
            let eff = (kbdLevel == 0) ? .off : (kbdEffect == .off ? .staticColor : kbdEffect)
            try dev.setKeyboardLighting(effect: eff, brightnessLevel: kbdLevel, color: kbdColor)
            lastError = nil
            refresh()
            if showFeedbackHUD && showHUD {
                HUD.shared.show(.keyboardBacklight(level: eff == .off ? 0 : kbdLevel))
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func applyIteLighting(
        effect: Ite8291Effect? = nil,
        mode: IteKeyboardMode? = nil,
        staticMode: Bool? = nil,
        level: Int? = nil,
        brightness: Int? = nil,
        speed: Int? = nil,
        palette: Ite8291Palette? = nil,
        direction: Ite8291Direction? = nil,
        reactive: Bool? = nil,
        color: LEDColor? = nil,
        saveToFlash: Bool? = nil,
        showFeedbackHUD: Bool = false
    ) {
        if let effect { kbdIteEffect = effect }
        if let mode { kbdIteMode = mode }
        if let staticMode { kbdIteMode = staticMode ? .solid : .effect }
        if let level {
            kbdLevel = min(4, max(0, level))
            kbdBrightness = Ite8291KeyboardController.brightness(forLevel: kbdLevel)
        }
        if let brightness {
            kbdBrightness = min(50, max(0, brightness))
            kbdLevel = Ite8291KeyboardController.level(forBrightness: kbdBrightness)
        }
        if let speed { kbdSpeed = min(11, max(0, speed)) }
        if let palette { kbdPalette = palette }
        if let direction { kbdDirection = direction }
        if let reactive { kbdReactive = reactive }
        if let color { kbdColor = color }
        if let saveToFlash { kbdSaveToFlash = saveToFlash }
        savePreferences()
        if kbdCalibrationMode { kbdCalibrationMode = false; softwareEffectTimer?.invalidate(); softwareEffectTimer = nil }
        noteLightingActivity()
        updateSoftwareEffectTimer()

        guard let dev = device else { return }
        kbdBacklightCooldownUntil = Date().addingTimeInterval(0.4)
        // A lighting write changes device state; poll HID on the next refresh so the cached
        // kbdLevel / kbdRainbow do not stay stale until the next 12 s poll.
        kbdHidPollCounter = 0
        do {
            try applyIteLightingHardware(dev)
            lastError = nil
            refresh()
            if showFeedbackHUD && showHUD {
                HUD.shared.show(.keyboardBacklight(level: kbdLevel))
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func applyIteLightingHardware(_ dev: MechrevoDevice) throws {
        if kbdBrightness == 0 {
            try dev.setIte8291Off()
            return
        }
        switch kbdIteMode {
        case .solid:
            try dev.setIte8291Static(color: kbdColor, brightness: kbdBrightness, save: kbdSaveToFlash)
        case .perKey:
            try dev.setIte8291Keys(kbdKeys, brightness: kbdBrightness, save: kbdSaveToFlash)
        case .effect:
            if kbdIteEffect.isSoftware {
                try dev.setIte8291Keys(softwareFrame(), brightness: kbdBrightness, save: false)
                return
            }
            for (i, c) in kbdPaletteColors.prefix(7).enumerated() {
                try? dev.setIte8291PaletteColor(slot: i + 1, color: c)
            }
            if kbdIteEffect == .breathing {
                try dev.setIte8291Breathing(color: kbdColor, brightness: kbdBrightness, speed: kbdSpeed, save: kbdSaveToFlash)
            } else {
                try dev.setIte8291Lighting(
                    effect: kbdIteEffect,
                    brightness: kbdBrightness,
                    speed: kbdSpeed,
                    palette: kbdPalette,
                    direction: kbdDirection,
                    reactive: kbdReactive,
                    save: kbdSaveToFlash
                )
            }
        }
    }

    // MARK: - Windows-style Idle Sleep Timer, Software Effects & Calibration

    private func startLightingIdleWatcher() {
        lastLightingActivity = Date()
        lightingIdleTimer?.invalidate()
        lightingIdleTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkLightingIdleSleep() }
        }
        refreshLightingIdleMonitors()
    }

    /// Global `.mouseMoved` monitors fire 60–120 times/s (and twice inside our own
    /// popover, via both global and local monitors). Hopping to the main actor on
    /// every event flooded SwiftUI's render loop and made the panel feel laggy.
    /// Only install input monitors when an idle sleep timer is armed, and throttle
    /// them to at most one main-actor hop per 0.5 s.
    private func refreshLightingIdleMonitors() {
        for m in lightingEventMonitors { NSEvent.removeMonitor(m) }
        lightingEventMonitors.removeAll()
        guard kbdSleepMinutes > 0 || lbSleepMinutes > 0 else { return }

        let mask: NSEvent.EventTypeMask = [.keyDown, .mouseMoved, .leftMouseDown, .rightMouseDown, .scrollWheel]
        let onEvent: (NSEvent) -> Void = { [weak self] _ in
            guard let self else { return }
            self.activityThrottleLock.lock()
            let now = Date()
            let shouldHop = now.timeIntervalSince(self.lastInputMark) >= 0.5
            if shouldHop { self.lastInputMark = now }
            self.activityThrottleLock.unlock()
            guard shouldHop else { return }
            Task { @MainActor [weak self] in self?.noteLightingActivity() }
        }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: onEvent) {
            lightingEventMonitors.append(m)
        }
        if let m = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { ev in
            onEvent(ev)
            return ev
        }) {
            lightingEventMonitors.append(m)
        }
    }

    func noteLightingActivity() {
        lastLightingActivity = Date()
        guard kbdSleptForIdle || lbSleptForIdle else { return }
        kbdSleptForIdle = false
        lbSleptForIdle = false
        applyIteLighting()
        applyIteLightBar()
    }

    private func checkLightingIdleSleep() {
        guard let dev = device else { return }
        let idle = Date().timeIntervalSince(lastLightingActivity)
        if kbdSleepMinutes > 0 && !kbdSleptForIdle && idle >= Double(kbdSleepMinutes) * 60 {
            try? dev.setIte8291Off()
            kbdSleptForIdle = true
        }
        if lbSleepMinutes > 0 && !lbSleptForIdle && idle >= Double(lbSleepMinutes) * 60 {
            var cfg = currentLightBarConfig()
            cfg.isOn = false
            cfg.saveToFlash = false
            try? dev.setIte8291LightBar(cfg)
            lbSleptForIdle = true
        }
    }

    func setKbdSleepMinutes(_ minutes: Int) {
        kbdSleepMinutes = minutes
        lastLightingActivity = Date()
        kbdSleptForIdle = false
        refreshLightingIdleMonitors()
        savePreferences()
    }

    func setLbSleepMinutes(_ minutes: Int) {
        lbSleepMinutes = minutes
        lastLightingActivity = Date()
        lbSleptForIdle = false
        refreshLightingIdleMonitors()
        savePreferences()
    }

    /// Windows "校准模式": sweeps a bright column across the 6x21 key grid at 8 FPS.
    func toggleKbdCalibrationMode() {
        if kbdCalibrationMode {
            kbdCalibrationMode = false
            softwareEffectTimer?.invalidate()
            softwareEffectTimer = nil
            if let saved = calibrationSavedMode {
                kbdIteMode = saved
                kbdIteEffect = calibrationSavedEffect ?? kbdIteEffect
            }
            calibrationSavedMode = nil
            calibrationSavedEffect = nil
            applyIteLighting()
            return
        }
        calibrationSavedMode = kbdIteMode
        calibrationSavedEffect = kbdIteEffect
        kbdCalibrationMode = true
        calibrationTick = 0
        if let dev = device, kbdBrightness > 0 {
            try? dev.setIte8291Keys(calibrationFrame(), brightness: kbdBrightness, save: false)
        }
        softwareEffectTimer?.invalidate()
        softwareEffectTimer = Timer.scheduledTimer(withTimeInterval: 0.125, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tickSoftwareEffect() }
        }
    }

    private func tickSoftwareEffect() {
        guard let dev = device, kbdBrightness > 0 else { return }
        if kbdCalibrationMode {
            calibrationTick += 1
            try? dev.setIte8291Keys(calibrationFrame(), brightness: kbdBrightness, save: false)
            return
        }
        guard kbdIteMode == .effect && kbdIteEffect.isSoftware else {
            softwareEffectTimer?.invalidate()
            softwareEffectTimer = nil
            return
        }
        softwareTick += 1
        try? dev.setIte8291Keys(softwareFrame(), brightness: kbdBrightness, save: false)
    }

    private func updateSoftwareEffectTimer() {
        let wantsTimer = kbdCalibrationMode || (kbdIteMode == .effect && kbdIteEffect.isSoftware)
        guard wantsTimer else {
            softwareEffectTimer?.invalidate()
            softwareEffectTimer = nil
            return
        }
        guard softwareEffectTimer == nil else { return }
        softwareEffectTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tickSoftwareEffect() }
        }
    }

    private func calibrationFrame() -> [[LEDColor]] {
        let col = (calibrationTick / 2) % KeyGrid.cols
        return (0..<KeyGrid.rows).map { r in
            (0..<KeyGrid.cols).map { c in c == col ? .white : LEDColor(r: 0, g: 0, b: 0) }
        }
    }

    /// Software per-key frame for the two Windows OEM effects without a published hardware opcode.
    /// Kept as explicit loops + small helpers so the Swift type checker stays fast on older CI toolchains.
    private func softwareFrame() -> [[LEDColor]] {
        let scale = Double(max(4, kbdBrightness)) / 50.0
        let speed = Double(max(1, 12 - kbdSpeed)) * 0.16
        let t = Double(softwareTick) * speed
        let reverse = kbdDirection == .left || kbdDirection == .down
        var frame: [[LEDColor]] = []
        frame.reserveCapacity(KeyGrid.rows)
        for r in 0..<KeyGrid.rows {
            var row: [LEDColor] = []
            row.reserveCapacity(KeyGrid.cols)
            for c in 0..<KeyGrid.cols {
                let x = reverse ? Double(KeyGrid.cols - 1 - c) : Double(c)
                let y = reverse ? Double(KeyGrid.rows - 1 - r) : Double(r)
                row.append(softwarePixel(row: r, col: c, x: x, y: y, scale: scale, t: t))
            }
            frame.append(row)
        }
        return frame
    }

    private func softwarePixel(row r: Int, col c: Int, x: Double, y: Double,
                               scale: Double, t: Double) -> LEDColor {
        if kbdIteEffect == .sine {
            return softwareSinePixel(x: x, y: y, scale: scale, t: t)
        }
        return softwareGamePixel(row: r, col: c, x: x, y: y, scale: scale)
    }

    private func softwareSinePixel(x: Double, y: Double, scale: Double, t: Double) -> LEDColor {
        let wave = sin(x * 0.35 + t) + sin(y * 0.7 - t * 0.8)
        let lum = (wave + 2.0) / 4.0 * scale
        let phase = x * 0.22 + y * 0.38 + t * 0.6
        let red = UInt8(min(255, max(0, (0.5 + 0.5 * sin(phase)) * lum * 255)))
        let green = UInt8(min(255, max(0, (0.5 + 0.5 * sin(phase + 2.094)) * lum * 255)))
        let blue = UInt8(min(255, max(0, (0.5 + 0.5 * sin(phase + 4.188)) * lum * 255)))
        return LEDColor(r: red, g: green, b: blue)
    }

    private func softwareGamePixel(row r: Int, col c: Int, x: Double, y: Double,
                                   scale: Double) -> LEDColor {
        // "Game": lively clustered sparks with WASD / arrow highlights.
        let hash = sin(x * 12.9898 + y * 78.233 + floor(Double(softwareTick) / 3) * 37.719) * 43758.5453
        let frac = hash - floor(hash)
        let cluster = (r >= 2 && r <= 4 && c >= 2 && c <= 5) || (r >= 3 && r <= 5 && c >= 13 && c <= 17)
        guard frac > (cluster ? 0.42 : 0.74) else { return LEDColor(r: 0, g: 0, b: 0) }
        let rgb = softwareSparkRGB(frac: frac)
        let red = UInt8(min(255, rgb.0 * scale * 255))
        let green = UInt8(min(255, rgb.1 * scale * 255))
        let blue = UInt8(min(255, rgb.2 * scale * 255))
        return LEDColor(r: red, g: green, b: blue)
    }

    private func softwareSparkRGB(frac: Double) -> (Double, Double, Double) {
        let hue = frac * 6.0
        let segment = Int(hue) % 6
        let local = frac - Double(Int(hue))
        switch segment {
        case 0: return (1, frac, 0)
        case 1: return (1 - local, 1, 0)
        case 2: return (0, 1, frac)
        case 3: return (0, 1 - local, 1)
        case 4: return (frac, 0, 1)
        default: return (1, 0, 1 - local)
        }
    }

    func setItePaletteColor(slot: Int, color: LEDColor) {
        guard (1...7).contains(slot) else { return }
        var arr = kbdPaletteColors
        while arr.count < 7 { arr.append(.white) }
        arr[slot - 1] = color
        kbdPaletteColors = arr
        savePreferences()
        guard let dev = device else { return }
        do {
            try dev.setIte8291PaletteColor(slot: slot, color: color)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Writes the active keyboard lighting setup into the keyboard's flash once (persists across power cycles).
    func saveIteLightingToFlash() {
        guard let dev = device else { return }
        let previous = kbdSaveToFlash
        kbdSaveToFlash = true
        do {
            try applyIteLightingHardware(dev)
            kbdSaveToFlash = previous
            lastError = nil
        } catch {
            kbdSaveToFlash = previous
            lastError = error.localizedDescription
        }
    }

    private var colorApplyWorkItem: DispatchWorkItem?

    /// Live color-picker preview: updates state immediately, writes to the keyboard after a short debounce.
    func previewIteColor(_ color: LEDColor) {
        kbdColor = color
        colorApplyWorkItem?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.applyIteLighting() }
        colorApplyWorkItem = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: w)
    }

    // MARK: - ITE 8291 Per-Key Editor & Profiles

    func paintIteKey(row: Int, col: Int, color: LEDColor? = nil) {
        guard (0..<KeyGrid.rows).contains(row), (0..<KeyGrid.cols).contains(col) else { return }
        var grid = kbdKeys
        while grid.count < KeyGrid.rows { grid.append([LEDColor](repeating: .white, count: KeyGrid.cols)) }
        for r in 0..<KeyGrid.rows where grid[r].count < KeyGrid.cols {
            grid[r].append(contentsOf: [LEDColor](repeating: .white, count: KeyGrid.cols - grid[r].count))
        }
        grid[row][col] = color ?? kbdBrush
        kbdKeys = grid
        kbdIteMode = .perKey
        scheduleIteKeysApply()
    }

    func fillIteKeys(_ color: LEDColor) {
        kbdKeys = KeyGrid.uniform(color)
        kbdIteMode = .perKey
        applyIteLighting()
    }

    func applyIteKeyPattern(_ kind: KeyPattern) {
        kbdKeys = KeyGrid.pattern(kind)
        kbdIteMode = .perKey
        applyIteLighting()
    }

    private func scheduleIteKeysApply() {
        keysApplyWorkItem?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.applyIteLighting() }
        keysApplyWorkItem = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: w)
    }

    func saveKbdProfile(slot: Int) {
        guard (1...5).contains(slot) else { return }
        let p = KeyboardLightingProfile(
            mode: kbdIteMode,
            effect: kbdIteEffect,
            speed: kbdSpeed,
            brightness: kbdBrightness,
            palette: kbdPalette,
            direction: kbdDirection,
            reactive: kbdReactive,
            color: kbdColor,
            keys: kbdKeys,
            paletteColors: kbdPaletteColors,
            saveToFlash: kbdSaveToFlash
        )
        if kbdProfiles.count < 5 {
            kbdProfiles.append(contentsOf: Array(repeating: nil, count: 5 - kbdProfiles.count))
        }
        kbdProfiles[slot - 1] = p
        savePreferences()
    }

    func loadKbdProfile(slot: Int) {
        guard (1...5).contains(slot), kbdProfiles.indices.contains(slot - 1), let p = kbdProfiles[slot - 1] else { return }
        kbdIteMode = p.mode
        kbdIteEffect = p.effect
        kbdSpeed = min(11, max(0, p.speed))
        kbdBrightness = min(50, max(0, p.brightness))
        kbdLevel = Ite8291KeyboardController.level(forBrightness: kbdBrightness)
        kbdPalette = p.palette
        kbdDirection = p.direction
        kbdReactive = p.reactive
        kbdColor = p.color
        kbdKeys = p.keys
        kbdPaletteColors = p.paletteColors
        kbdSaveToFlash = p.saveToFlash
        applyIteLighting()
    }

    func deleteKbdProfile(slot: Int) {
        guard (1...5).contains(slot), kbdProfiles.indices.contains(slot - 1) else { return }
        kbdProfiles[slot - 1] = nil
        savePreferences()
    }

    // MARK: - External Water Cooler (BLE, CoolingSystem LCT22002)

    private func setupCoolerIfNeeded() -> WaterCoolerController {
        if let c = cooler { return c }
        let c = WaterCoolerController()
        c.autoReconnect = true
        c.onUpdate = { [weak self] in
            DispatchQueue.main.async { self?.syncCoolerState() }
        }
        cooler = c
        return c
    }

    private func syncCoolerState() {
        guard let c = cooler else { return }
        let prev = coolerState
        func setIfChanged<T: Equatable>(_ published: inout T, _ value: T) {
            if published != value { published = value }
        }
        setIfChanged(&coolerState, c.state)
        setIfChanged(&coolerName, c.deviceName)
        setIfChanged(&coolerFirmware, c.firmware)
        setIfChanged(&coolerMeterOK, c.meterOK)
        if c.state == .ready {
            if prev != .ready {
                coolerConnectedAt = Date()
                lastCoolerMeterSample = nil
                lastCoolerMeterCount = c.meterSampleCount
                coolerFlowOKCount = 0
                coolerFlowFaultCount = 0
                coolerFlowFaultConfirmed = false
                coolerLastAutoPump = nil
                coolerLastAutoFan = nil
                applyCoolerAll()
                startCoolerMeterTimer()
            }
            // Windows control center confirms FAULT only after two consecutive bad
            // samples and at least 8 s of connected time. Count every fresh meter reply
            // (not only value changes), so two identical bad samples both register.
            if c.meterSampleCount != lastCoolerMeterCount, let ok = c.meterOK {
                lastCoolerMeterCount = c.meterSampleCount
                lastCoolerMeterSample = ok
                if ok {
                    coolerFlowOKCount += 1
                    coolerFlowFaultCount = 0
                } else if coolerPumpProfile != .off {
                    coolerFlowFaultCount += 1
                    coolerFlowOKCount = 0
                } else {
                    // Pump is off: flow errors are expected and ignored.
                    coolerFlowFaultCount = 0
                    coolerFlowOKCount = 0
                }
            }
            updateCoolerFlowFaultConfirmed()
        } else {
            stopCoolerMeterTimer()
            coolerFlowConfirmWork?.cancel()
            coolerFlowConfirmWork = nil
            if prev == .ready {
                coolerPriming = false
                coolerPrimingWork?.cancel()
                coolerPrimingWork = nil
                coolerConnectedAt = nil
                coolerFlowFaultConfirmed = false
                lastCoolerMeterSample = nil
                lastCoolerMeterCount = 0
                coolerFlowOKCount = 0
                coolerFlowFaultCount = 0
            }
        }
    }

    /// Recompute the confirmed flow fault from the latest sample, the pump state and the
    /// connected duration; schedule a one-shot recheck when the 8 s window is still pending.
    private func updateCoolerFlowFaultConfirmed() {
        guard let c = cooler, c.state == .ready else {
            coolerFlowConfirmWork?.cancel(); coolerFlowConfirmWork = nil
            if coolerFlowFaultConfirmed { coolerFlowFaultConfirmed = false }
            return
        }
        let elapsed = coolerConnectedAt.map { Date().timeIntervalSince($0) } ?? 0
        let pumpRunning = coolerPumpProfile != .off
        let badSample = (c.meterOK == false)
        let confirmed = badSample && pumpRunning && coolerFlowFaultCount >= 2 && elapsed >= 8
        if coolerFlowFaultConfirmed != confirmed { coolerFlowFaultConfirmed = confirmed }
        if confirmed || !badSample || !pumpRunning || coolerFlowFaultCount < 2 {
            coolerFlowConfirmWork?.cancel()
            coolerFlowConfirmWork = nil
            return
        }
        if elapsed < 8, coolerFlowConfirmWork == nil {
            let w = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.coolerFlowConfirmWork = nil
                self.updateCoolerFlowFaultConfirmed()
            }
            coolerFlowConfirmWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + (8 - elapsed), execute: w)
        }
    }

    func coolerConnect() {
        let c = setupCoolerIfNeeded()
        coolerAutoConnect = true
        c.start()
    }

    func coolerDisconnect() {
        coolerAutoConnect = false
        coolerPrimingWork?.cancel(); coolerPrimingWork = nil
        coolerPriming = false
        stopCoolerMeterTimer()
        cooler?.disconnect()
        coolerState = .idle
        coolerName = nil
        coolerFirmware = nil
        coolerMeterOK = nil
        coolerFlowFaultConfirmed = false
        coolerConnectedAt = nil
        lastCoolerMeterSample = nil
        lastCoolerMeterCount = 0
        coolerFlowOKCount = 0
        coolerFlowFaultCount = 0
        coolerAppliedPumpProfile = nil
        coolerAppliedFanProfile = nil
        coolerAppliedPumpCustom = nil
        coolerAppliedFanCustom = nil
        coolerPumpApplyWork?.cancel(); coolerPumpApplyWork = nil
        coolerFanApplyWork?.cancel(); coolerFanApplyWork = nil
        coolerFlowConfirmWork?.cancel(); coolerFlowConfirmWork = nil
    }

    private func startCoolerMeterTimer() {
        coolerMeterTimer?.invalidate()
        // 3 s heartbeat also drives host-side auto gears, same as the Windows controller.
        // Added to `.common` so the heartbeat keeps ticking while a menu / picker tracks.
        let t = Timer(timeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let c = self.cooler, c.state == .ready else { return }
                c.queryMeter()
                self.applyCoolerAutoProfilesIfNeeded()
                self.updateCoolerFlowFaultConfirmed()
            }
        }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common)
        coolerMeterTimer = t
    }

    private func stopCoolerMeterTimer() {
        coolerMeterTimer?.invalidate()
        coolerMeterTimer = nil
    }

    /// Cooler auto logic uses the hottest of CPU / GPU temperature (same source as Windows).
    var coolerTemperature: Int {
        max(0, max(state.sensors.cpuTempC ?? 0, state.sensors.gpuTempC ?? 0))
    }

    /// Window thresholds used by the Windows control center (kept here so the UI can show them).
    static let coolerPumpAutoThresholdC = 76
    static let coolerFanAutoThresholdsC = [43, 56, 69, 81]

    /// Auto gear follows the Windows thresholds: pump > 76 °C -> Max, with 2–3 °C hysteresis.
    /// A missing temperature reading (0 °C) keeps the last known auto gear, like Windows
    /// (`SelectAutomaticPumpProfileIfUsable` returns null for unusable temperatures).
    private func resolvedPumpProfile() -> CoolerPumpProfile {
        if coolerPumpProfile != .auto {
            let duty = coolerPumpEffectiveDuty
            if coolerAutoPumpDuty != duty { coolerAutoPumpDuty = duty }
            return coolerPumpProfile
        }
        let t = coolerTemperature
        if t <= 0, let last = coolerLastAutoPump {
            return last
        }
        var target: CoolerPumpProfile = t >= Self.coolerPumpAutoThresholdC ? .turbo : .cruise
        if t > 0, let last = coolerLastAutoPump, target != last {
            if target == .turbo && t < 78 { target = last }
            if target == .cruise && t > 73 { target = last }
        }
        coolerLastAutoPump = target
        let duty = target == .turbo ? 100 : 45
        if coolerAutoPumpDuty != duty { coolerAutoPumpDuty = duty }
        return target
    }

    /// Auto fan steps at 43 / 56 / 69 / 81 °C -> 40 / 50 / 60 / 90 / 100%.
    private func resolvedFanProfile() -> Int {
        if coolerFanProfile != -1 {
            let duty = coolerFanEffectiveDuty
            if coolerAutoFanDuty != duty { coolerAutoFanDuty = duty }
            return coolerFanProfile
        }
        let t = coolerTemperature
        if t <= 0, let last = coolerLastAutoFan {
            return last
        }
        let bounds = Self.coolerFanAutoThresholdsC
        var target = 0
        for b in bounds where t >= b { target += 1 }
        if t > 0, let last = coolerLastAutoFan, target != last {
            if target > last {
                if t < bounds[target - 1] + 2 { target = last }
            } else if target < last {
                if t > bounds[last - 1] - 3 { target = last }
            }
        }
        coolerLastAutoFan = target
        let duty = Self.coolerFanGears[max(0, min(target, Self.coolerFanGears.count - 1))]
        if coolerAutoFanDuty != duty { coolerAutoFanDuty = duty }
        return target
    }

    /// Next fan threshold above the current temperature, and the gear it selects.
    /// Returns nil when the fan is not in Auto or already at the top gear.
    var coolerNextAutoFanStep: (thresholdC: Int, duty: Int)? {
        guard coolerFanIsAuto else { return nil }
        let t = coolerTemperature
        let bounds = Self.coolerFanAutoThresholdsC
        let gears = Self.coolerFanGears
        for (i, b) in bounds.enumerated() where t < b {
            return (b, gears[min(i + 1, gears.count - 1)])
        }
        return nil
    }

    /// Next pump threshold (76 °C -> Max) when pump Auto is not yet at Max.
    /// Uses the effective duty so the 73–77 °C hysteresis band is not reported as "top gear".
    var coolerNextAutoPumpStep: (thresholdC: Int, duty: Int)? {
        guard coolerPumpIsAuto, coolerPumpEffectiveDuty < 100 else { return nil }
        return (Self.coolerPumpAutoThresholdC, 100)
    }

    private var coolerPumpCustomKey: Int {
        min(100, max(0, coolerPumpCustomDuty)) * 100 + coolerPumpCustomVoltage.rawValue
    }
    private var coolerFanCustomKey: Int { min(100, max(0, coolerFanCustomDuty)) }

    // MARK: Cooler slider state (stepless duty, 0–100)

    var coolerPumpIsAuto: Bool { coolerPumpProfile == .auto }
    var coolerFanIsAuto: Bool { coolerFanProfile == -1 }

    /// Voltage rail shown next to a manual pump gear. Custom shows its selected rail;
    /// fixed 45% / 60% gears run on the 7 V rail; Max uses the device's native gear (no rail shown).
    var coolerPumpGearVoltage: String? {
        switch coolerPumpProfile {
        case .custom: return coolerPumpCustomVoltage.title
        case .cruise, .balanced: return CoolerPumpVoltage.v7.title
        case .turbo, .off, .auto: return nil
        }
    }

    /// Duty shown on the pump slider: the live auto gear, or the current manual / custom duty.
    var coolerPumpEffectiveDuty: Int {
        switch coolerPumpProfile {
        case .auto:
            let p = coolerLastAutoPump ?? (coolerTemperature >= 76 ? .turbo : .cruise)
            return p == .turbo ? 100 : 45
        case .custom:   return min(100, max(0, coolerPumpCustomDuty))
        case .cruise:   return 45
        case .balanced: return 60
        case .turbo:    return 100
        case .off:      return 0
        }
    }

    /// Duty shown on the fan slider: the live auto gear, or the current manual / custom duty.
    var coolerFanEffectiveDuty: Int {
        let gears = Self.coolerFanGears
        if coolerFanProfile == -1 {
            let idx = min(max(coolerLastAutoFan ?? 0, 0), gears.count - 1)
            return gears[idx]
        }
        if coolerFanProfile == Self.coolerFanCustomTag { return min(100, max(0, coolerFanCustomDuty)) }
        guard coolerFanProfile >= 0, coolerFanProfile < gears.count else { return gears[0] }
        return gears[coolerFanProfile]
    }

    /// Auto pill: turning Auto off seeds the manual slider from the current effective duty.
    func setCoolerPumpAuto(_ on: Bool) {
        if on {
            applyCoolerPumpProfile(.auto)
        } else {
            let seed = coolerPumpEffectiveDuty
            coolerPumpCustomDuty = seed
            applyCoolerPumpCustom(duty: seed)
        }
    }

    func setCoolerFanAuto(_ on: Bool) {
        if on {
            applyCoolerFanProfile(-1)
        } else {
            let seed = coolerFanEffectiveDuty
            coolerFanCustomDuty = seed
            applyCoolerFanCustom(duty: seed)
        }
    }

    /// Writes one pump gear frame. `.custom` sends the stepless duty/voltage frame.
    private func writeCoolerPump(_ profile: CoolerPumpProfile) {
        guard let c = cooler, c.state == .ready else { return }
        if profile == .custom {
            let duty = min(100, max(0, coolerPumpCustomDuty))
            c.setPump(on: true, duty: duty, voltage: coolerPumpCustomVoltage)
            coolerAppliedPumpCustom = coolerPumpCustomKey
            coolerAppliedPumpProfile = .custom
            coolerLog.notice("pump custom -> duty \(duty, privacy: .public)% volt \(self.coolerPumpCustomVoltage.volts, privacy: .public)V")
        } else {
            if profile != .auto {
                c.setPumpProfile(profile)
                coolerAppliedPumpProfile = profile
                coolerLog.notice("pump gear -> \(profile.title, privacy: .public)")
            }
        }
    }

    /// Writes one fan gear frame. `-2` sends the stepless custom duty; `-1` is host-only auto.
    private func writeCoolerFan(_ profile: Int) {
        guard let c = cooler, c.state == .ready else { return }
        if profile == Self.coolerFanCustomTag {
            let duty = min(100, max(0, coolerFanCustomDuty))
            c.setFan(on: true, duty: duty)
            coolerAppliedFanCustom = coolerFanCustomKey
            coolerAppliedFanProfile = Self.coolerFanCustomTag
            coolerLog.notice("fan custom -> duty \(duty, privacy: .public)%")
        } else if profile >= 0 {
            c.setFanProfile(profile)
            coolerAppliedFanProfile = profile
            coolerLog.notice("fan gear -> \(profile, privacy: .public)")
        }
    }

    private func applyCoolerAutoProfilesIfNeeded() {
        guard let c = cooler, c.state == .ready else { return }
        guard coolerPumpProfile == .auto || coolerFanProfile == -1 else { return }
        let pump = resolvedPumpProfile()
        let fan = resolvedFanProfile()
        if pump != coolerAppliedPumpProfile {
            if pump == .custom {
                writeCoolerPump(.custom)
            } else {
                c.setPumpProfile(pump)
                coolerAppliedPumpProfile = pump
                coolerLog.notice("pump auto -> \(pump.title, privacy: .public)")
            }
        }
        if fan != coolerAppliedFanProfile {
            if fan == Self.coolerFanCustomTag {
                writeCoolerFan(fan)
            } else {
                c.setFanProfile(fan)
                coolerAppliedFanProfile = fan
                coolerLog.notice("fan auto -> gear \(fan, privacy: .public)")
            }
        }
    }

    /// Restore host-side pump / fan / LED settings after the handshake (device has no readback).
    private func applyCoolerAll() {
        guard let c = cooler, c.state == .ready else { return }
        let pump = resolvedPumpProfile()
        if pump == .custom { writeCoolerPump(.custom) } else { c.setPumpProfile(pump); coolerAppliedPumpProfile = pump }
        let fan = resolvedFanProfile()
        if fan == Self.coolerFanCustomTag { writeCoolerFan(fan) } else { c.setFanProfile(fan); coolerAppliedFanProfile = fan }
        applyCoolerLightProfile(persist: false)
        c.queryMeter()
        savePreferences()
        coolerLog.notice("restored pump=\(pump.title, privacy: .public) fan=\(fan, privacy: .public)")
    }

    func applyCoolerPumpProfile(_ profile: CoolerPumpProfile) {
        coolerPumpApplyWork?.cancel(); coolerPumpApplyWork = nil
        coolerPumpProfile = profile
        coolerLastAutoPump = nil
        coolerAppliedPumpCustom = nil
        if profile != .auto {
            writeCoolerPump(profile)
        } else {
            // Auto re-resolves on the next 3 s tick; reset the applied marker so it re-sends.
            coolerAppliedPumpProfile = nil
        }
        if profile == .off { coolerFlowFaultCount = 0 }
        updateCoolerFlowFaultConfirmed()
        savePreferences()
    }

    func applyCoolerFanProfile(_ profile: Int) {
        coolerFanApplyWork?.cancel(); coolerFanApplyWork = nil
        coolerFanProfile = profile
        coolerLastAutoFan = nil
        coolerAppliedFanCustom = nil
        if profile != -1 {
            writeCoolerFan(profile)
        } else {
            coolerAppliedFanProfile = nil
        }
        savePreferences()
    }

    /// Stepless pump duty (0...100%) + voltage rail. Switches the pump selector to Custom and
    /// coalesces writes while dragging.
    func applyCoolerPumpCustom(duty: Int? = nil, voltage: CoolerPumpVoltage? = nil) {
        if let duty { coolerPumpCustomDuty = min(100, max(0, duty)) }
        if let voltage { coolerPumpCustomVoltage = voltage }
        coolerPumpProfile = .custom
        coolerLastAutoPump = nil
        updateCoolerFlowFaultConfirmed()
        savePreferences()
        coolerPumpApplyWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.coolerPumpApplyWork = nil
            guard self.coolerPumpProfile == .custom else { return }
            self.writeCoolerPump(.custom)
        }
        coolerPumpApplyWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.coolerCustomApplyDelay, execute: w)
    }

    /// Stepless fan duty (0...100%). Switches the fan selector to Custom and coalesces writes.
    func applyCoolerFanCustom(duty: Int) {
        coolerFanCustomDuty = min(100, max(0, duty))
        coolerFanProfile = Self.coolerFanCustomTag
        coolerLastAutoFan = nil
        savePreferences()
        coolerFanApplyWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.coolerFanApplyWork = nil
            guard self.coolerFanProfile == Self.coolerFanCustomTag else { return }
            self.writeCoolerFan(Self.coolerFanCustomTag)
        }
        coolerFanApplyWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.coolerCustomApplyDelay, execute: w)
    }

    func applyCoolerLightProfile(persist: Bool = true) {
        guard let c = cooler, c.state == .ready else { return }
        c.applyLightProfile(coolerLightProfile, color: coolerLightColor)
        if persist { savePreferences() }
    }

    func setCoolerLightProfile(_ profile: CoolerLightProfile) {
        coolerLightProfile = profile
        applyCoolerLightProfile()
    }

    func previewCoolerLightColor(_ color: LEDColor) {
        coolerLightColor = color
        savePreferences()
        scheduleCoolerApply { [weak self] in self?.applyCoolerLightProfile(persist: false) }
    }

    /// Windows "散热策略": maps one dropdown choice to pump + fan controls.
    func setCoolerStrategy(_ strategy: CoolerStrategy) {
        coolerStrategy = strategy
        switch strategy {
        case .quieter:
            applyCoolerPumpProfile(.cruise)
            applyCoolerFanProfile(0)
        case .quiet:
            applyCoolerPumpProfile(.cruise)
            applyCoolerFanProfile(1)
        case .balanced:
            applyCoolerPumpProfile(.balanced)
            applyCoolerFanProfile(2)
        case .max:
            applyCoolerPumpProfile(.turbo)
            applyCoolerFanProfile(4)
        case .smart:
            applyCoolerPumpProfile(.auto)
            applyCoolerFanProfile(-1)
        }
        savePreferences()
    }

    /// Windows "重设" button (0x1F frame).
    func coolerReset() {
        guard let ok = cooler?.resetAll(), ok else {
            lastStatusMessage = L("Cooler reset failed")
            return
        }
        coolerLastAutoPump = nil
        coolerLastAutoFan = nil
        coolerAppliedPumpProfile = nil
        coolerAppliedFanProfile = nil
        coolerAppliedPumpCustom = nil
        coolerAppliedFanCustom = nil
        setCoolerStrategy(.smart)
        lastStatusMessage = L("Cooler reset")
    }

    /// Windows "水箱灯" four checkboxes; firmware exposes one head mode at a time,
    /// so priority is Rainbow > Rotate > Colorful > Breath > Off.
    func setCoolerTankFlags(breath: Bool, colorful: Bool, rotate: Bool, rainbow: Bool) {
        coolerTankBreath = breath
        coolerTankColorful = colorful
        coolerTankRotate = rotate
        coolerTankRainbow = rainbow
        let profile: CoolerLightProfile
        if rainbow { profile = .fanRainbow }
        else if rotate { profile = .rotateSpot }
        else if colorful { profile = .colorful }
        else if breath { profile = coolerLightColor == .cyan ? .cyanBreath : .customBreath }
        else { profile = .off }
        setCoolerLightProfile(profile)
        savePreferences()
    }

    // MARK: Legacy raw controls (mrctl / older preferences)

    func applyCoolerPump() {
        coolerPumpDuty = min(100, max(0, coolerPumpDuty))
        cooler?.setPump(on: coolerPumpOn, duty: coolerPumpDuty, voltage: coolerPumpVoltage)
        savePreferences()
    }

    func applyCoolerFan() {
        coolerFanDuty = min(100, max(0, coolerFanDuty))
        cooler?.setFan(on: coolerFanOn, duty: coolerFanDuty)
        savePreferences()
    }

    func applyCoolerHeadLED() {
        cooler?.setHeadLED(on: coolerHeadLEDOn, color: coolerHeadColor, mode: coolerHeadMode)
        savePreferences()
    }

    func applyCoolerFanLED() {
        cooler?.setFanLED(on: coolerFanLEDOn, color: coolerFanColor, mode: UInt8(min(6, max(1, coolerFanZone))))
        savePreferences()
    }

    func setCoolerHeadColor(_ color: LEDColor) {
        coolerHeadColor = color
        coolerHeadLEDOn = true
        applyCoolerHeadLED()
    }

    func setCoolerFanColor(_ color: LEDColor) {
        coolerFanColor = color
        coolerFanLEDOn = true
        applyCoolerFanLED()
    }

    private var coolerApplyWorkItem: DispatchWorkItem?

    private func scheduleCoolerApply(_ work: @escaping () -> Void) {
        coolerApplyWorkItem?.cancel()
        let w = DispatchWorkItem(block: work)
        coolerApplyWorkItem = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: w)
    }

    /// Live color-picker preview for the pump-head LED.
    func previewCoolerHeadColor(_ color: LEDColor) {
        coolerHeadColor = color
        coolerHeadLEDOn = true
        savePreferences()
        scheduleCoolerApply { [weak self] in self?.applyCoolerHeadLED() }
    }

    /// Live color-picker preview for the fan LED.
    func previewCoolerFanColor(_ color: LEDColor) {
        coolerFanColor = color
        coolerFanLEDOn = true
        savePreferences()
        scheduleCoolerApply { [weak self] in self?.applyCoolerFanLED() }
    }

    func coolerStartPriming() {
        guard let c = cooler, c.state == .ready else { return }
        c.startPriming()
        coolerPriming = true
        coolerPrimingWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.coolerPriming = false
            self.coolerPrimingWork = nil
            self.cooler?.stopPriming()
        }
        coolerPrimingWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 68, execute: w)
    }

    func coolerStopPriming() {
        coolerPrimingWork?.cancel(); coolerPrimingWork = nil
        coolerPriming = false
        cooler?.stopPriming()
    }

    func coolerSleep() {
        cooler?.sleep()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.coolerDisconnect()
        }
    }

    func coolerLineOff() {
        cooler?.lineOff()
    }

    // MARK: - ITE 8233 Coastline Light Bar

    func currentLightBarConfig() -> Ite8291LightBarConfig {
        var colors = lbColors
        while colors.count < 7 { colors.append(.white) }
        return Ite8291LightBarConfig(
            isOn: lbEnabled,
            effect: lbEffect,
            brightness: lbBrightness,
            speed: lbSpeed,
            colors: Array(colors.prefix(7)),
            usePalette: lbMultiColor,
            direction: lbDirection,
            saveToFlash: lbSaveToFlash
        )
    }

    func applyIteLightBar(
        enabled: Bool? = nil,
        effect: Ite8291LightBarEffect? = nil,
        brightness: Int? = nil,
        speed: Int? = nil,
        colors: [LEDColor]? = nil,
        multiColor: Bool? = nil,
        direction: Ite8291LightBarDirection? = nil,
        saveToFlash: Bool? = nil,
        showOnSleepAC: Bool? = nil
    ) {
        if let enabled { lbEnabled = enabled }
        if let effect { lbEffect = effect }
        if let brightness { lbBrightness = min(100, max(0, brightness)) }
        if let speed { lbSpeed = min(10, max(1, speed)) }
        if let colors { lbColors = Array(colors.prefix(7)) }
        if let multiColor { lbMultiColor = multiColor }
        if let direction { lbDirection = direction }
        if let saveToFlash { lbSaveToFlash = saveToFlash }
        if let showOnSleepAC { lbShowOnSleepAC = showOnSleepAC }
        savePreferences()
        noteLightingActivity()

        guard let dev = device, capabilities.supportsLightBar else { return }
        do {
            try dev.setIte8291LightBar(currentLightBarConfig())
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    func setIteLightBarColor(_ color: LEDColor) {
        var arr = lbColors
        while arr.count < 7 { arr.append(.white) }
        arr[0] = color
        applyIteLightBar(colors: arr, multiColor: false)
    }

    func setIteLightBarPaletteColor(slot: Int, color: LEDColor) {
        guard (1...7).contains(slot) else { return }
        var arr = lbColors
        while arr.count < 7 { arr.append(.white) }
        arr[slot - 1] = color
        applyIteLightBar(colors: arr)
    }

    private var lbApplyWorkItem: DispatchWorkItem?

    private func scheduleLightBarApply() {
        lbApplyWorkItem?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.applyIteLightBar() }
        lbApplyWorkItem = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: w)
    }

    /// Live color-picker preview for the light bar single color.
    func previewIteLightBarColor(_ color: LEDColor) {
        var arr = lbColors
        while arr.count < 7 { arr.append(.white) }
        arr[0] = color
        lbColors = arr
        lbMultiColor = false
        savePreferences()
        scheduleLightBarApply()
    }

    /// Live color-picker preview for a light bar palette slot (1...7).
    func previewIteLightBarPaletteColor(slot: Int, color: LEDColor) {
        guard (1...7).contains(slot) else { return }
        var arr = lbColors
        while arr.count < 7 { arr.append(.white) }
        arr[slot - 1] = color
        lbColors = arr
        savePreferences()
        scheduleLightBarApply()
    }

    private func reapplyKeyboardLighting() {
        guard let dev = device else { return }
        if capabilities.keyboardBackend == .ite8291HID {
            do {
                try applyIteLightingHardware(dev)
            } catch {
                lastError = error.localizedDescription
            }
        } else if kbdLevel > 0 {
            applyKeyboardLighting()
        }
    }

    private func applyKeyboardLevelFromHotkey(_ lvl: Int, showFeedbackHUD: Bool) {
        if capabilities.keyboardBackend == .ite8291HID {
            applyIteLighting(level: lvl, showFeedbackHUD: showFeedbackHUD)
        } else {
            applyKeyboardLighting(
                effect: lvl == 0 ? .off : (kbdEffect == .off ? .staticColor : kbdEffect),
                level: lvl,
                showFeedbackHUD: showFeedbackHUD
            )
        }
    }

    // MARK: - WMI Hardware Hotkey Dispatch

    private func handleHardwareWMIEvent(_ code: UInt32) {
        let now = Date()
        if code == lastWMIEventCode && now.timeIntervalSince(lastWMIEventTime) < 0.25 {
            return
        }
        lastWMIEventTime = now
        lastWMIEventCode = code

        guard let dev = device else { return }

        if UniwillWMIEvent.fanBoostCodes.contains(code) {
            // Tongfang EC emits 67 (0x43) / 167 (0xA7) echoes whenever 0x0751 bit 6 changes.
            // Swallow echoes during cooldown to guarantee a ping-pong loop can never occur.
            guard now >= fanBoostCooldownUntil else {
                refresh()
                return
            }
            fanBoostCooldownUntil = now.addingTimeInterval(2.5)

            // Read live 0x0751 first: if hardware (Fn+1) or external mrctl ALREADY flipped
            // Fan Boost, only sync UI + HUD without writing back to EC!
            let liveBoost: Bool
            if let r0751 = try? dev.connection.readEC(ECReg.fanBoostClamp) {
                liveBoost = (r0751 & ECMask.fanBoostClamp) != 0
            } else {
                liveBoost = state.fanBoost
            }

            if liveBoost != state.fanBoost {
                refresh()
                if showHUD { HUD.shared.show(.fanBoost(liveBoost)) }
            } else {
                setFanBoost(!liveBoost, showFeedbackHUD: true)
            }
        } else if (dev.capabilities.projectID == 0x1A ? UniwillWMIEvent.modernModeSwitchCodes : UniwillWMIEvent.modeSwitchCodes).contains(code) {
            guard now >= perfModeCooldownUntil, !perfWriteInProgress else {
                refresh()
                return
            }
            perfModeCooldownUntil = now.addingTimeInterval(3.0)

            let oldMode = state.performanceMode
            // Targeted 4-register read instead of a full readState (which includes HID
            // round-trips and ~15 kernel calls) so the hotkey path never stalls the UI.
            let conn = dev.connection
            if let customByte = try? conn.readEC(ECReg.customMode),
               let r0751 = try? conn.readEC(ECReg.fanBoostClamp),
               let r07AB = try? conn.readEC(ECReg.modeIndex),
               let r045B = try? conn.readEC(ECReg.turboTrigger) {
                let liveMode: PerformanceMode
                if customByte == 65 {
                    liveMode = .custom
                } else if (r0751 & 0xBF) == 0xA0 || r045B == 1 {
                    liveMode = .office
                } else if (r0751 & 0x10) != 0 || (r07AB & 0x1E) == 0x10 {
                    liveMode = .turbo
                } else {
                    liveMode = .balanced
                }
                if liveMode != oldMode {
                    // Firmware already switched performance mode autonomously (it updates
                    // 0x0751 / 0x07AB on the key press), but it does not apply the
                    // Q-Key LED overrides or the custom power limits. Re-issue the full
                    // mode sequence for the live mode so LED + limits stay in sync.
                    setPerformanceMode(liveMode, showFeedbackHUD: showHUD)
                    return
                }
            }
            setPerformanceMode(oldMode.nextCycle, showFeedbackHUD: true)
        } else if code == UniwillWMIEvent.kbdBrightEcho {
            refresh()
            if showHUD { HUD.shared.show(.keyboardBacklight(level: state.kbdLevel)) }
        } else if code == UniwillWMIEvent.kbdBrightUp {
            guard now >= kbdBacklightCooldownUntil else { return }
            applyKeyboardLevelFromHotkey(min(4, kbdLevel + 1), showFeedbackHUD: true)
        } else if code == UniwillWMIEvent.kbdBrightDown {
            guard now >= kbdBacklightCooldownUntil else { return }
            applyKeyboardLevelFromHotkey(max(0, kbdLevel - 1), showFeedbackHUD: true)
        } else if code == UniwillWMIEvent.kbdBrightCycle {
            guard now >= kbdBacklightCooldownUntil else { return }
            applyKeyboardLevelFromHotkey((kbdLevel + 1) % 5, showFeedbackHUD: true)
        } else if UniwillWMIEvent.kbdBrightDirectRange.contains(code) {
            guard now >= kbdBacklightCooldownUntil else { return }
            applyKeyboardLevelFromHotkey(Int(code - 59), showFeedbackHUD: true)
        } else if code == UniwillWMIEvent.cameraShutter {
            refresh()
            if showHUD { HUD.shared.show(.camera(state.cameraEnabled)) }
        }
    }

    // MARK: - Diagnostics Text

    func buildDiagnosticsReport() -> String {
        var lines: [String] = []
        lines.append("Mechrevo Toolbox Diagnostics")
        lines.append("Model: \(machine.model)")
        if let board = machine.board { lines.append("Board: \(board)") }
        if let cpu = machine.cpuBrand { lines.append("CPU: \(cpu)") }
        if let oc = machine.opencoreVersion { lines.append("OpenCore: \(oc)") }
        lines.append("Driver: \(driverConnected ? "Connected" : "Disconnected") (\(capabilities.serviceClass), v\(capabilities.driverVersion))")
        lines.append("Transports: \(capabilities.driverCaps.summary)")
        lines.append(String(format: "Uniwill ProjectID: 0x%02X (%d)", capabilities.projectID, capabilities.projectID))
        lines.append("Universal Fan Ctrl (0x078E bit 6): \(capabilities.supportsUniversalFanCtrl ? "Yes" : "No")")
        lines.append("Keyboard Backend: \(capabilities.keyboardBackend.rawValue)")
        if let resolved = state.sensors.resolvedGpuLowByte {
            lines.append(String(format: "GPU Fan Low Byte: 0x%04X (mode: %@)", resolved, gpuLowByteMode.rawValue))
        }
        if let dev = device {
            lines.append("")
            lines.append("EC Register Snapshot:")
            for item in dev.readDiagnosticSnapshot() {
                let hexVal = item.value.map { String(format: "0x%02X (%3d)", $0, $0) } ?? "ERR"
                let padded = item.name.padding(toLength: 24, withPad: " ", startingAt: 0)
                lines.append(String(format: "  0x%04X  %@  %@", item.addr, padded, hexVal))
            }
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Persistence

    private func loadPreferences() {
        let d = UserDefaults.standard
        if d.object(forKey: Keys.manualCpu) != nil { manualCpuPercent = d.integer(forKey: Keys.manualCpu) }
        if d.object(forKey: Keys.manualGpu) != nil { manualGpuPercent = d.integer(forKey: Keys.manualGpu) }
        if d.object(forKey: Keys.linkManual) != nil { linkManualFans = d.bool(forKey: Keys.linkManual) }
        if d.object(forKey: Keys.linkCurve) != nil { linkCurveToCPU = d.bool(forKey: Keys.linkCurve) }
        if d.object(forKey: Keys.showHUD) != nil { showHUD = d.bool(forKey: Keys.showHUD) }
        if d.object(forKey: Keys.persistBatteryPulse) != nil { persistBatteryWithPulse = d.bool(forKey: Keys.persistBatteryPulse) }
        if d.object(forKey: Keys.restoreAfterWake) != nil { restoreAfterWake = d.bool(forKey: Keys.restoreAfterWake) }

        if let raw = d.string(forKey: Keys.gpuLowByteMode), let mode = GpuFanLowByteMode(rawValue: raw) {
            gpuLowByteMode = mode
        }
        if let raw = d.string(forKey: Keys.kbdEffect), let eff = KeyboardLightingEffect(rawValue: raw) {
            kbdEffect = eff
        }
        if d.object(forKey: Keys.kbdLevel) != nil { kbdLevel = d.integer(forKey: Keys.kbdLevel) }
        if let hex = d.string(forKey: Keys.kbdColor), let c = LEDColor(hex: hex) { kbdColor = c }
        if let raw = d.string(forKey: Keys.kbdIteEffect), let eff = Ite8291Effect(rawValue: UInt8(raw) ?? 0) {
            kbdIteEffect = eff
        }
        if let raw = d.string(forKey: Keys.kbdIteMode), let m = IteKeyboardMode(rawValue: raw) {
            kbdIteMode = m
        } else if d.object(forKey: Keys.kbdIteStatic) != nil, !d.bool(forKey: Keys.kbdIteStatic) {
            kbdIteMode = .effect
        }
        if d.object(forKey: Keys.kbdBrightness) != nil {
            kbdBrightness = min(50, max(0, d.integer(forKey: Keys.kbdBrightness)))
            kbdLevel = Ite8291KeyboardController.level(forBrightness: kbdBrightness)
        } else {
            kbdBrightness = Ite8291KeyboardController.brightness(forLevel: kbdLevel)
        }
        if d.object(forKey: Keys.kbdSpeed) != nil { kbdSpeed = min(11, max(0, d.integer(forKey: Keys.kbdSpeed))) }
        if let raw = d.string(forKey: Keys.kbdPalette), let p = Ite8291Palette(rawValue: UInt8(raw) ?? 255) {
            kbdPalette = p
        }
        if let raw = d.string(forKey: Keys.kbdDirection), let dir = Ite8291Direction(rawValue: UInt8(raw) ?? 255) {
            kbdDirection = dir
        }
        if d.object(forKey: Keys.kbdReactive) != nil { kbdReactive = d.bool(forKey: Keys.kbdReactive) }
        if d.object(forKey: Keys.kbdSaveToFlash) != nil { kbdSaveToFlash = d.bool(forKey: Keys.kbdSaveToFlash) }
        if d.object(forKey: Keys.kbdSleepMinutes) != nil {
            kbdSleepMinutes = min(60, max(0, d.integer(forKey: Keys.kbdSleepMinutes)))
        }
        if d.object(forKey: Keys.lbSleepMinutes) != nil {
            lbSleepMinutes = min(60, max(0, d.integer(forKey: Keys.lbSleepMinutes)))
        }
        if let hex = d.string(forKey: Keys.kbdBrush), let c = LEDColor(hex: hex) { kbdBrush = c }
        if let data = d.data(forKey: Keys.kbdPaletteColors),
           let decoded = try? JSONDecoder().decode([LEDColor].self, from: data), decoded.count == 7 {
            kbdPaletteColors = decoded
        }
        if let data = d.data(forKey: Keys.kbdKeys),
           let decoded = try? JSONDecoder().decode([[LEDColor]].self, from: data),
           decoded.count == KeyGrid.rows, decoded.allSatisfy({ $0.count == KeyGrid.cols }) {
            kbdKeys = decoded
        }
        if let data = d.data(forKey: Keys.kbdProfiles),
           let decoded = try? JSONDecoder().decode([KeyboardLightingProfile?].self, from: data) {
            var slots = decoded
            while slots.count < 5 { slots.append(nil) }
            kbdProfiles = Array(slots.prefix(5))
        }

        // Light bar
        if d.object(forKey: Keys.lbEnabled) != nil { lbEnabled = d.bool(forKey: Keys.lbEnabled) }
        if let raw = d.string(forKey: Keys.lbEffect), let e = Ite8291LightBarEffect(rawValue: UInt8(raw) ?? 0) {
            lbEffect = e
        }
        if d.object(forKey: Keys.lbBrightness) != nil { lbBrightness = min(100, max(0, d.integer(forKey: Keys.lbBrightness))) }
        if d.object(forKey: Keys.lbSpeed) != nil { lbSpeed = min(10, max(1, d.integer(forKey: Keys.lbSpeed))) }
        if let data = d.data(forKey: Keys.lbColors),
           let decoded = try? JSONDecoder().decode([LEDColor].self, from: data), !decoded.isEmpty {
            lbColors = Array(decoded.prefix(7))
        }
        if d.object(forKey: Keys.lbMultiColor) != nil { lbMultiColor = d.bool(forKey: Keys.lbMultiColor) }
        if let raw = d.string(forKey: Keys.lbDirection), let dir = Ite8291LightBarDirection(rawValue: UInt8(raw) ?? 255) {
            lbDirection = dir
        }
        if d.object(forKey: Keys.lbSaveToFlash) != nil { lbSaveToFlash = d.bool(forKey: Keys.lbSaveToFlash) }
        if d.object(forKey: Keys.lbShowOnSleepAC) != nil { lbShowOnSleepAC = d.bool(forKey: Keys.lbShowOnSleepAC) }

        // Water cooler
        if d.object(forKey: Keys.coolerAutoConnect) != nil { coolerAutoConnect = d.bool(forKey: Keys.coolerAutoConnect) }
        if let raw = d.string(forKey: Keys.coolerPumpProfile), let p = CoolerPumpProfile(rawValue: Int(raw) ?? 0) { coolerPumpProfile = p }
        if d.object(forKey: Keys.coolerFanProfile) != nil {
            coolerFanProfile = min(4, max(Self.coolerFanCustomTag, d.integer(forKey: Keys.coolerFanProfile)))
        }
        if d.object(forKey: Keys.coolerPumpCustomDuty) != nil {
            coolerPumpCustomDuty = min(100, max(0, d.integer(forKey: Keys.coolerPumpCustomDuty)))
        }
        if let raw = d.string(forKey: Keys.coolerPumpCustomVoltage), let v = CoolerPumpVoltage(rawValue: Int(raw) ?? -1) {
            coolerPumpCustomVoltage = v
        }
        if d.object(forKey: Keys.coolerFanCustomDuty) != nil {
            coolerFanCustomDuty = min(100, max(0, d.integer(forKey: Keys.coolerFanCustomDuty)))
        }
        if let raw = d.string(forKey: Keys.coolerLightProfile), let p = CoolerLightProfile(rawValue: raw) { coolerLightProfile = p }
        if let raw = d.string(forKey: Keys.coolerStrategy), let s = CoolerStrategy(rawValue: raw) { coolerStrategy = s }
        if d.object(forKey: Keys.coolerTankBreath) != nil { coolerTankBreath = d.bool(forKey: Keys.coolerTankBreath) }
        if d.object(forKey: Keys.coolerTankColorful) != nil { coolerTankColorful = d.bool(forKey: Keys.coolerTankColorful) }
        if d.object(forKey: Keys.coolerTankRotate) != nil { coolerTankRotate = d.bool(forKey: Keys.coolerTankRotate) }
        if d.object(forKey: Keys.coolerTankRainbow) != nil { coolerTankRainbow = d.bool(forKey: Keys.coolerTankRainbow) }
        if let hex = d.string(forKey: Keys.coolerLightColor), let c = LEDColor(hex: hex) { coolerLightColor = c }
        if d.object(forKey: Keys.coolerPumpOn) != nil { coolerPumpOn = d.bool(forKey: Keys.coolerPumpOn) }
        if d.object(forKey: Keys.coolerPumpDuty) != nil { coolerPumpDuty = min(100, max(0, d.integer(forKey: Keys.coolerPumpDuty))) }
        if let raw = d.string(forKey: Keys.coolerPumpVoltage), let v = CoolerPumpVoltage(rawValue: Int(raw) ?? -1) { coolerPumpVoltage = v }
        if d.object(forKey: Keys.coolerFanOn) != nil { coolerFanOn = d.bool(forKey: Keys.coolerFanOn) }
        if d.object(forKey: Keys.coolerFanDuty) != nil { coolerFanDuty = min(100, max(0, d.integer(forKey: Keys.coolerFanDuty))) }
        if d.object(forKey: Keys.coolerHeadLEDOn) != nil { coolerHeadLEDOn = d.bool(forKey: Keys.coolerHeadLEDOn) }
        if let hex = d.string(forKey: Keys.coolerHeadColor), let c = LEDColor(hex: hex) { coolerHeadColor = c }
        if let raw = d.string(forKey: Keys.coolerHeadMode), let m = CoolerLEDMode(rawValue: UInt8(raw) ?? 255) { coolerHeadMode = m }
        if d.object(forKey: Keys.coolerFanLEDOn) != nil { coolerFanLEDOn = d.bool(forKey: Keys.coolerFanLEDOn) }
        if let hex = d.string(forKey: Keys.coolerFanColor), let c = LEDColor(hex: hex) { coolerFanColor = c }
        if d.object(forKey: Keys.coolerFanZone) != nil { coolerFanZone = min(6, max(1, d.integer(forKey: Keys.coolerFanZone))) }

        if let data = d.data(forKey: Keys.cpuCurve),
           let decoded = try? JSONDecoder().decode([FanCurvePoint].self, from: data), decoded.count == 8 {
            cpuCurve = decoded
        }
        if let data = d.data(forKey: Keys.gpuCurve),
           let decoded = try? JSONDecoder().decode([FanCurvePoint].self, from: data), decoded.count == 8 {
            gpuCurve = decoded
        }
        if let data = d.data(forKey: Keys.customProfile),
           let decoded = try? JSONDecoder().decode(CustomPowerProfile.self, from: data) {
            customProfile = decoded.validated()
        }
    }

    private var preferencesDirty = false
    private var preferencesSaveWork: DispatchWorkItem?

    /// Coalesces preference writes: sliders and per-key painting call this many times per
    /// second, and each full write serializes the 6x21 key grid + profiles + curves JSON.
    func savePreferences() {
        preferencesDirty = true
        preferencesSaveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.flushPreferences() }
        preferencesSaveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }

    /// Writes pending preferences immediately (termination, wake restore).
    func flushPreferences() {
        preferencesSaveWork?.cancel()
        preferencesSaveWork = nil
        guard preferencesDirty else { return }
        preferencesDirty = false
        savePreferencesNow()
    }

    private func savePreferencesNow() {
        let d = UserDefaults.standard
        d.set(manualCpuPercent, forKey: Keys.manualCpu)
        d.set(manualGpuPercent, forKey: Keys.manualGpu)
        d.set(linkManualFans, forKey: Keys.linkManual)
        d.set(linkCurveToCPU, forKey: Keys.linkCurve)
        d.set(kbdEffect.rawValue, forKey: Keys.kbdEffect)
        d.set(kbdLevel, forKey: Keys.kbdLevel)
        d.set(kbdColor.hexString, forKey: Keys.kbdColor)
        d.set(String(kbdIteEffect.rawValue), forKey: Keys.kbdIteEffect)
        d.set(kbdIteMode.rawValue, forKey: Keys.kbdIteMode)
        d.set(kbdBrightness, forKey: Keys.kbdBrightness)
        d.set(kbdSpeed, forKey: Keys.kbdSpeed)
        d.set(String(kbdPalette.rawValue), forKey: Keys.kbdPalette)
        d.set(String(kbdDirection.rawValue), forKey: Keys.kbdDirection)
        d.set(kbdReactive, forKey: Keys.kbdReactive)
        d.set(kbdSaveToFlash, forKey: Keys.kbdSaveToFlash)
        d.set(kbdSleepMinutes, forKey: Keys.kbdSleepMinutes)
        d.set(lbSleepMinutes, forKey: Keys.lbSleepMinutes)
        d.set(kbdBrush.hexString, forKey: Keys.kbdBrush)
        if let data = try? JSONEncoder().encode(kbdPaletteColors) { d.set(data, forKey: Keys.kbdPaletteColors) }
        if let data = try? JSONEncoder().encode(kbdKeys) { d.set(data, forKey: Keys.kbdKeys) }
        if let data = try? JSONEncoder().encode(kbdProfiles) { d.set(data, forKey: Keys.kbdProfiles) }
        d.set(lbEnabled, forKey: Keys.lbEnabled)
        d.set(String(lbEffect.rawValue), forKey: Keys.lbEffect)
        d.set(lbBrightness, forKey: Keys.lbBrightness)
        d.set(lbSpeed, forKey: Keys.lbSpeed)
        d.set(lbMultiColor, forKey: Keys.lbMultiColor)
        d.set(String(lbDirection.rawValue), forKey: Keys.lbDirection)
        d.set(lbSaveToFlash, forKey: Keys.lbSaveToFlash)
        d.set(lbShowOnSleepAC, forKey: Keys.lbShowOnSleepAC)
        if let data = try? JSONEncoder().encode(lbColors) { d.set(data, forKey: Keys.lbColors) }
        // Water cooler
        d.set(String(coolerPumpProfile.rawValue), forKey: Keys.coolerPumpProfile)
        d.set(coolerFanProfile, forKey: Keys.coolerFanProfile)
        d.set(coolerPumpCustomDuty, forKey: Keys.coolerPumpCustomDuty)
        d.set(String(coolerPumpCustomVoltage.rawValue), forKey: Keys.coolerPumpCustomVoltage)
        d.set(coolerFanCustomDuty, forKey: Keys.coolerFanCustomDuty)
        d.set(coolerLightProfile.rawValue, forKey: Keys.coolerLightProfile)
        d.set(coolerStrategy.rawValue, forKey: Keys.coolerStrategy)
        d.set(coolerTankBreath, forKey: Keys.coolerTankBreath)
        d.set(coolerTankColorful, forKey: Keys.coolerTankColorful)
        d.set(coolerTankRotate, forKey: Keys.coolerTankRotate)
        d.set(coolerTankRainbow, forKey: Keys.coolerTankRainbow)
        d.set(coolerLightColor.hexString, forKey: Keys.coolerLightColor)
        d.set(coolerPumpOn, forKey: Keys.coolerPumpOn)
        d.set(coolerPumpDuty, forKey: Keys.coolerPumpDuty)
        d.set(String(coolerPumpVoltage.rawValue), forKey: Keys.coolerPumpVoltage)
        d.set(coolerFanOn, forKey: Keys.coolerFanOn)
        d.set(coolerFanDuty, forKey: Keys.coolerFanDuty)
        d.set(coolerHeadLEDOn, forKey: Keys.coolerHeadLEDOn)
        d.set(coolerHeadColor.hexString, forKey: Keys.coolerHeadColor)
        d.set(String(coolerHeadMode.rawValue), forKey: Keys.coolerHeadMode)
        d.set(coolerFanLEDOn, forKey: Keys.coolerFanLEDOn)
        d.set(coolerFanColor.hexString, forKey: Keys.coolerFanColor)
        d.set(coolerFanZone, forKey: Keys.coolerFanZone)
        if let data = try? JSONEncoder().encode(cpuCurve) { d.set(data, forKey: Keys.cpuCurve) }
        if let data = try? JSONEncoder().encode(gpuCurve) { d.set(data, forKey: Keys.gpuCurve) }
        if let data = try? JSONEncoder().encode(customProfile) { d.set(data, forKey: Keys.customProfile) }
    }
}
