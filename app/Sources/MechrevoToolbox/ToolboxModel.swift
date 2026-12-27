import Foundation
import SwiftUI
import AppKit
import ServiceManagement
import WidgetKit
import MechrevoKit
import os

let appLog = Logger(subsystem: "local.mechrevo.Toolbox", category: "App")
let coolerLog = Logger(subsystem: "local.mechrevo.Toolbox", category: "WaterCooler")

/// Serializes ITE HID lighting traffic off the main thread.
///
/// Each ITE 8291 key-grid write costs 13 feature/output reports paced by 15 ms sleeps
/// (~195 ms) and a full 8291 effect write costs up to 8 reports at 20 ms (~160 ms). Running
/// those on the main actor stalled the panel and menu bar on every color change and on every
/// software-effect frame (10 FPS). All writes now go through one serial queue; effect frames
/// are coalesced so a slow HID link drops stale frames instead of building a backlog.
final class LightingWriter: @unchecked Sendable {
    struct Frame: Sendable {
        let device: MechrevoDevice
        let keys: [[LEDColor]]
        let brightness: Int
    }

    private let queue = DispatchQueue(label: "com.mechrevo.toolbox.lighting", qos: .userInitiated)
    private let lock = NSLock()
    private var pendingFrame: Frame?
    private var draining = false

    /// Queues a one-shot write. Runs after any in-flight work and supersedes a pending frame.
    func submit(_ work: @escaping @Sendable () -> Void) {
        lock.lock()
        pendingFrame = nil
        lock.unlock()
        queue.async(execute: work)
    }

    /// Queues the newest effect frame; intermediate frames are dropped while the link is busy.
    func submitFrame(_ frame: Frame) {
        lock.lock()
        pendingFrame = frame
        let start = !draining
        if start { draining = true }
        lock.unlock()
        guard start else { return }
        queue.async { [weak self] in
            while let next = self?.takePending() {
                try? next.device.setIte8291Keys(next.keys, brightness: next.brightness, save: false)
            }
        }
    }

    private func takePending() -> Frame? {
        lock.lock()
        defer { lock.unlock() }
        let frame = pendingFrame
        pendingFrame = nil
        if frame == nil { draining = false }
        return frame
    }
}

/// Immutable snapshot of the keyboard lighting preferences, applied to the keyboard off-main.
struct IteLightingPlan: Sendable {
    var brightness: Int
    var mode: IteKeyboardMode
    var color: LEDColor
    var effect: Ite8291Effect
    var speed: Int
    var palette: Ite8291Palette
    var direction: Ite8291Direction
    var reactive: Bool
    var save: Bool
    var keys: [[LEDColor]]
    var paletteColors: [LEDColor]
    var softwareFrame: [[LEDColor]]?
}

/// Applies a lighting snapshot to the ITE 8291 keyboard. Runs on the lighting queue.
func applyIteLightingPlan(_ plan: IteLightingPlan, to dev: MechrevoDevice) throws {
    if plan.brightness == 0 {
        try dev.setIte8291Off()
        return
    }
    switch plan.mode {
    case .solid:
        try dev.setIte8291Static(color: plan.color, brightness: plan.brightness, save: plan.save)
    case .perKey:
        try dev.setIte8291Keys(plan.keys, brightness: plan.brightness, save: plan.save)
    case .effect:
        if plan.effect.isSoftware {
            try dev.setIte8291Keys(plan.softwareFrame ?? plan.keys, brightness: plan.brightness, save: false)
            return
        }
        for (i, c) in plan.paletteColors.prefix(7).enumerated() {
            try? dev.setIte8291PaletteColor(slot: i + 1, color: c)
        }
        if plan.effect == .breathing {
            try dev.setIte8291Breathing(color: plan.color, brightness: plan.brightness, speed: plan.speed, save: plan.save)
        } else {
            try dev.setIte8291Lighting(
                effect: plan.effect,
                brightness: plan.brightness,
                speed: plan.speed,
                palette: plan.palette,
                direction: plan.direction,
                reactive: plan.reactive,
                save: plan.save
            )
        }
    }
}

/// Central `@MainActor` state store driving MechrevoToolbox's menu bar panel, Fan & Power tuning
/// window, Settings, WMI hardware hotkey HUD, sleep/wake restoration, and WidgetKit snapshots.
@MainActor
final class ToolboxModel: ObservableObject {
    /// Shared instance so AppDelegate CLI actions (--set-limit=, --open-power)
    /// work even before the menu-bar popover is first displayed.
    static let shared = ToolboxModel()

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
    static let coolerCustomApplyDelay: TimeInterval = 0.15
    @Published var coolerLightProfile: CoolerLightProfile = .cyanStatic
    @Published var coolerLightColor: LEDColor = .cyan
    /// Windows control-center "散热策略" and "水箱灯" checkbox flags.
    @Published var coolerStrategy: CoolerStrategy = .smart
    /// When true, performance mode automatically picks the cooling strategy and pump voltage.
    @Published var coolerFollowsPerfMode: Bool = true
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
    // Written from the split extensions (stored properties cannot live in extensions).
    var coolerApplyWorkItem: DispatchWorkItem?
    var lbApplyWorkItem: DispatchWorkItem?
    var preferencesDirty = false
    var preferencesSaveWork: DispatchWorkItem?
    var device: MechrevoDevice?
    var wmiListener: WMIEventListener?
    var pollTimer: Timer?
    var wakeObserver: NSObjectProtocol?
    var sleepObserver: NSObjectProtocol?
    var keysApplyWorkItem: DispatchWorkItem?
    var softwareEffectTimer: Timer?
    var lightingIdleTimer: Timer?
    var lightingEventMonitors: [Any] = []
    let activityThrottleLock = NSLock()
    var lastInputMark: Date = .distantPast
    var lastLightingActivity: Date = Date()
    var kbdSleptForIdle = false
    var lbSleptForIdle = false
    var calibrationSavedMode: IteKeyboardMode?
    var calibrationSavedEffect: Ite8291Effect?
    var calibrationTick: Int = 0
    var softwareTick: Int = 0
    var lastWMIEventTime: Date = .distantPast
    var lastWMIEventCode: UInt32 = 0
    var fanBoostCooldownUntil: Date = .distantPast
    var perfModeCooldownUntil: Date = .distantPast
    var perfWriteInProgress = false
    var kbdBacklightCooldownUntil: Date = .distantPast
    var lastWidgetSnapshot: WidgetSnapshot?
    var lastWidgetWrite: Date = .distantPast
    let refreshQueue = DispatchQueue(label: "com.mechrevo.toolbox.refresh", qos: .utility)
    let telemetryReader = SystemTelemetryReader()
    /// Serial queue for ITE HID lighting writes (never touched from the main actor).
    let lightingWriter = LightingWriter()
    /// True while a window that displays battery / system telemetry (Hardware Overview,
    /// Settings) is on screen. Keeps the 2 s poll from reading `AppleSmartBattery` and
    /// IOAccelerator statistics when nobody is looking at them.
    var detailedPollingRequested = false
    /// True while the menu bar panel is on screen; shares the 2 s detailed polling path
    /// with Hardware Overview / Settings so the power and utilization gauges stay live.
    var panelVisible = false
    var refreshInFlight = false
    var refreshQueued = false
    var isBusyBatteryPulse = false
    var cooler: WaterCoolerController?
    var coolerMeterTimer: Timer?
    var coolerPrimingWork: DispatchWorkItem?
    var coolerConnectedAt: Date?
    var lastCoolerMeterSample: Bool?
    /// Last processed meter reply counter; each new sample increments the consecutive counters once.
    var lastCoolerMeterCount = 0
    var coolerFlowOKCount = 0
    var coolerFlowFaultCount = 0
    var coolerLastAutoPump: CoolerPumpProfile?
    var coolerLastAutoFan: Int?
    /// Last gear frame actually written for each output; nil = unknown, forces the next auto tick to send.
    var coolerAppliedPumpProfile: CoolerPumpProfile?
    var coolerAppliedFanProfile: Int?
    /// Last custom (duty, voltageCode) actually written to each output; nil forces a re-send.
    var coolerAppliedPumpCustom: Int?
    var coolerAppliedFanCustom: Int?
    var coolerPumpApplyWork: DispatchWorkItem?
    var coolerFanApplyWork: DispatchWorkItem?
    /// One-shot check that flips `coolerFlowFaultConfirmed` as soon as the 8 s connected
    /// window has elapsed after the second consecutive bad sample.
    var coolerFlowConfirmWork: DispatchWorkItem?
    /// Saved EC fan mode observed at launch, to sync `savedFanMode` after wake restores EC state.
    var savedFanModeAtLaunch: String?
    var lastLoggedFanMode: String?
    /// Keyboard lighting HID state is only polled every N refresh ticks (each ITE read costs
    /// a feature-report round-trip); 6 ticks * 2 s = 12 s.
    let kbdHidPollInterval = 6
    var kbdHidPollCounter = 0
    var kbdHidLastLevel = 4
    var kbdHidLastRainbow = false

    enum Keys {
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
        static let coolerFollowsPerfMode = "coolerFollowsPerfMode"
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
    func reconcileSavedFanModeAtLaunch(_ live: FanControlMode) {
        guard savedFanModeAtLaunch != nil else { return }
        savedFanModeAtLaunch = nil
        let raw = live.rawValue
        if UserDefaults.standard.string(forKey: Keys.savedFanMode) != raw {
            UserDefaults.standard.set(raw, forKey: Keys.savedFanMode)
            appLog.notice("savedFanMode synced to live EC mode: \(raw, privacy: .public)")
        }
    }

    func startPolling() {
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

    func observeSleepWake() {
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
                guard let self, !self.lbShowOnSleepAC, self.device != nil, self.capabilities.supportsLightBar else { return }
                var cfg = self.currentLightBarConfig()
                cfg.isOn = false
                cfg.saveToFlash = false
                self.submitLightBar(cfg)
            }
        }
    }

    func restoreStateAfterWake() {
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
            submitLightBar(currentLightBarConfig())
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
        let chargeLimit = self.state.chargeLimitPercent
        // Only read battery / GPU / CPU / memory stats while an overview, settings window
        // or the menu bar panel is on screen. Those reads hit IORegistry and Mach host
        // statistics every 2 s otherwise.
        let wantDetailed = detailedPollingRequested || panelVisible
        let showBatteryInMenuBar = UserDefaults.standard.object(forKey: "mbShowBattery") as? Bool ?? false
        refreshQueue.async { [weak self] in
            let batt = (wantDetailed || showBatteryInMenuBar) ? BatteryInfo.read() : nil
            let tele = wantDetailed ? telemetryReader.read(battery: batt, chargeLimitPercent: chargeLimit) : nil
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
                        let oldPerfMode = self.state.performanceMode
                        if self.state != newState { self.state = newState }
                        if oldPerfMode != newState.performanceMode {
                            self.applyCoolerStrategyForPerformanceMode(newState.performanceMode)
                        }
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
                if let batt, self.battery != batt { self.battery = batt }
                if let tele, self.telemetry != tele { self.telemetry = tele }
                self.publishWidgetSnapshot()
                self.refreshInFlight = false
                if self.refreshQueued {
                    self.refreshQueued = false
                    self.refresh()
                }
            }
        }
    }

    /// Windows that show battery / telemetry (Hardware Overview, Settings) declare visibility
    /// here so the 2 s poll can skip those reads while they are closed.
    func setDetailedPolling(_ on: Bool) {
        detailedPollingRequested = on
        if on { refresh() }
    }

    func setPanelVisible(_ on: Bool) {
        panelVisible = on
        if on { refresh() }
    }

    func publishWidgetSnapshot() {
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

    func isSignificantWidgetChange(old: WidgetSnapshot?, new: WidgetSnapshot) -> Bool {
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
        perform({
            try dev.setPerformanceMode(mode, customProfile: mode == .custom ? customProfile : nil)
            UserDefaults.standard.set(mode.rawValue, forKey: Keys.savedPerfMode)
        }, onSuccess: {
            self.applyCoolerStrategyForPerformanceMode(mode)
            if showFeedbackHUD && self.showHUD { HUD.shared.show(.performance(mode)) }
        })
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
        perform({
            try dev.applyCustomPowerProfile(safe)
            UserDefaults.standard.set(PerformanceMode.custom.rawValue, forKey: Keys.savedPerfMode)
        }, onSuccess: {
            self.lastStatusMessage = L("Applied PL1 %dW · PL2 %dW · PL4 %dW", safe.pl1Watts, safe.pl2Watts, safe.pl4Watts)
            if self.showHUD { HUD.shared.show(.performance(.custom)) }
        })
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
        perform({
            try dev.setFanAuto()
            UserDefaults.standard.set(FanControlMode.auto.rawValue, forKey: Keys.savedFanMode)
        }, onSuccess: {
            self.lastStatusMessage = L("Restored automatic EC fan control")
            if showFeedbackHUD && self.showHUD { HUD.shared.show(.fanMode(.auto)) }
        })
    }

    func setFanBoost(_ on: Bool, showFeedbackHUD: Bool = false) {
        guard let dev = device else { return }
        fanBoostCooldownUntil = Date().addingTimeInterval(2.5)
        perform({
            try dev.setFanBoost(on)
            UserDefaults.standard.set((on ? FanControlMode.boost : FanControlMode.auto).rawValue, forKey: Keys.savedFanMode)
        }, onSuccess: {
            if showFeedbackHUD && self.showHUD { HUD.shared.show(.fanBoost(on)) }
        })
    }

    func applyManualFanSpeed() {
        guard let dev = device else { return }
        let cpu = min(100, max(0, manualCpuPercent))
        let gpu = linkManualFans ? cpu : min(100, max(0, manualGpuPercent))
        manualCpuPercent = cpu
        manualGpuPercent = gpu
        savePreferences()
        fanBoostCooldownUntil = Date().addingTimeInterval(2.5)
        perform({
            try dev.setManualFanSpeed(cpuPercent: cpu, gpuPercent: gpu)
            UserDefaults.standard.set(FanControlMode.manual.rawValue, forKey: Keys.savedFanMode)
        }, onSuccess: {
            self.lastStatusMessage = L("Manual fan speed applied: CPU %d%% · GPU %d%%", cpu, gpu)
            if self.showHUD {
                HUD.shared.show(.fanMode(.manual, detail: "CPU \(cpu)% · GPU \(gpu)%"))
            }
        })
    }

    func applyFanCurve() {
        guard let dev = device else { return }
        savePreferences()
        fanBoostCooldownUntil = Date().addingTimeInterval(2.5)
        perform({
            try dev.setFanCurve(cpuPoints: cpuCurve, gpuPoints: gpuCurve, linkGpuToCpu: linkCurveToCPU)
            UserDefaults.standard.set(FanControlMode.curve.rawValue, forKey: Keys.savedFanMode)
        }, onSuccess: {
            self.lastStatusMessage = L("Custom 16-step fan curve written to EC")
            if self.showHUD { HUD.shared.show(.fanMode(.curve)) }
        })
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
            perform { try dev.setBatteryChargeLimit(percent, persistWithPulse: false) }
        }
    }

    // MARK: - Actions: Quick Switches & Keyboard Lighting

    func setFnLock(_ on: Bool) {
        guard let dev = device else { return }
        perform({
            try dev.setFnLock(on)
            UserDefaults.standard.set(on, forKey: Keys.savedFnLock)
        }, onSuccess: {
            if self.showHUD { HUD.shared.show(.fnLock(on)) }
        })
    }

    func setWinKeyLock(_ on: Bool) {
        guard let dev = device else { return }
        perform { try dev.setWinKeyLock(on) }
    }

    func setUsbAlwaysOn(_ on: Bool) {
        guard let dev = device else { return }
        perform { try dev.setUsbAlwaysOn(on) }
    }

    func setAcAutoBoot(_ on: Bool) {
        guard let dev = device else { return }
        perform { try dev.setAcAutoBoot(on) }
    }

    func setCameraEnabled(_ on: Bool) {
        guard let dev = device else { return }
        perform({ try dev.setCameraEnabled(on) }, onSuccess: {
            if self.showHUD { HUD.shared.show(.camera(on)) }
        })
    }

    func applyKeyboardLighting(effect: KeyboardLightingEffect? = nil, level: Int? = nil, color: LEDColor? = nil, showFeedbackHUD: Bool = false) {
        if let effect { kbdEffect = effect }
        if let level { kbdLevel = min(4, max(0, level)) }
        if let color { kbdColor = color }
        savePreferences()

        guard let dev = device else { return }
        kbdBacklightCooldownUntil = Date().addingTimeInterval(0.6)
        let eff = (kbdLevel == 0) ? .off : (kbdEffect == .off ? .staticColor : kbdEffect)
        perform({
            try dev.setKeyboardLighting(effect: eff, brightnessLevel: kbdLevel, color: kbdColor)
        }, onSuccess: {
            if showFeedbackHUD && self.showHUD {
                HUD.shared.show(.keyboardBacklight(level: eff == .off ? 0 : self.kbdLevel))
            }
        })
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

        guard device != nil else { return }
        kbdBacklightCooldownUntil = Date().addingTimeInterval(0.4)
        // A lighting write changes device state; poll HID on the next refresh so the cached
        // kbdLevel / kbdRainbow do not stay stale until the next 12 s poll.
        kbdHidPollCounter = 0
        let plan = currentLightingPlan()
        writeLighting(plan) {
            if showFeedbackHUD && self.showHUD {
                HUD.shared.show(.keyboardBacklight(level: self.kbdLevel))
            }
        }
    }

    /// Snapshot of everything `applyIteLightingPlan` needs; taken on the main actor so the
    /// background HID write never reads `@Published` state from another thread.
    func currentLightingPlan() -> IteLightingPlan {
        let software = (kbdIteMode == .effect && kbdIteEffect.isSoftware)
            ? softwareFrame()
            : nil
        return IteLightingPlan(
            brightness: kbdBrightness,
            mode: kbdIteMode,
            color: kbdColor,
            effect: kbdIteEffect,
            speed: kbdSpeed,
            palette: kbdPalette,
            direction: kbdDirection,
            reactive: kbdReactive,
            save: kbdSaveToFlash,
            keys: kbdKeys,
            paletteColors: kbdPaletteColors,
            softwareFrame: software
        )
    }

    /// Runs one keyboard lighting write on the lighting queue. On success schedules a refresh
    /// (which re-polls the HID state); errors are published back on the main actor.
    func writeLighting(_ plan: IteLightingPlan, completion: (@MainActor () -> Void)? = nil) {
        guard let dev = device else { return }
        lightingWriter.submit { [weak self] in
            let failure: String?
            do {
                try applyIteLightingPlan(plan, to: dev)
                failure = nil
            } catch {
                failure = error.localizedDescription
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.lastError = failure
                if failure == nil { self.refresh() }
                completion?()
            }
        }
    }

    /// Runs a hardware action and funnels success / failure into `lastError` + refresh.
    /// Previously every action inlined the same do / catch / lastError / refresh block.
    @discardableResult
    func perform(_ action: () throws -> Void, refreshAfter: Bool = true, onSuccess: (() -> Void)? = nil) -> Bool {
        do {
            try action()
            lastError = nil
            if refreshAfter { refresh() }
            onSuccess?()
            return true
        } catch {
            lastError = error.localizedDescription
            return false
        }
    }

    // MARK: - Windows-style Idle Sleep Timer, Software Effects & Calibration

    func startLightingIdleWatcher() {
        lastLightingActivity = Date()
        lightingIdleTimer?.invalidate()
        // `.common` mode: MenuBarExtra panels run in a modal tracking loop while open.
        let t = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkLightingIdleSleep() }
        }
        RunLoop.main.add(t, forMode: .common)
        lightingIdleTimer = t
        refreshLightingIdleMonitors()
    }

    /// Global `.mouseMoved` monitors fire 60–120 times/s (and twice inside our own
    /// popover, via both global and local monitors). Hopping to the main actor on
    /// every event flooded SwiftUI's render loop and made the panel feel laggy.
    /// Only install input monitors when an idle sleep timer is armed, and throttle
    /// them to at most one main-actor hop per 0.5 s.
    func refreshLightingIdleMonitors() {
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

    func checkLightingIdleSleep() {
        guard let dev = device else { return }
        let idle = Date().timeIntervalSince(lastLightingActivity)
        if kbdSleepMinutes > 0 && !kbdSleptForIdle && idle >= Double(kbdSleepMinutes) * 60 {
            kbdSleptForIdle = true
            lightingWriter.submit { try? dev.setIte8291Off() }
        }
        if lbSleepMinutes > 0 && !lbSleptForIdle && idle >= Double(lbSleepMinutes) * 60 {
            var cfg = currentLightBarConfig()
            cfg.isOn = false
            cfg.saveToFlash = false
            lbSleptForIdle = true
            submitLightBar(cfg)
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
            lightingWriter.submitFrame(.init(device: dev, keys: calibrationFrame(), brightness: kbdBrightness))
        }
        softwareEffectTimer?.invalidate()
        let t = Timer(timeInterval: 0.125, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tickSoftwareEffect() }
        }
        RunLoop.main.add(t, forMode: .common)
        softwareEffectTimer = t
    }

    func tickSoftwareEffect() {
        guard let dev = device, kbdBrightness > 0 else { return }
        if kbdCalibrationMode {
            calibrationTick += 1
            // Hand the frame to the lighting queue; if the previous frame is still being
            // written, this one replaces it instead of queueing behind it.
            lightingWriter.submitFrame(.init(device: dev, keys: calibrationFrame(), brightness: kbdBrightness))
            return
        }
        guard kbdIteMode == .effect && kbdIteEffect.isSoftware else {
            softwareEffectTimer?.invalidate()
            softwareEffectTimer = nil
            return
        }
        softwareTick += 1
        lightingWriter.submitFrame(.init(device: dev, keys: softwareFrame(), brightness: kbdBrightness))
    }

    func updateSoftwareEffectTimer() {
        let wantsTimer = kbdCalibrationMode || (kbdIteMode == .effect && kbdIteEffect.isSoftware)
        guard wantsTimer else {
            softwareEffectTimer?.invalidate()
            softwareEffectTimer = nil
            return
        }
        guard softwareEffectTimer == nil else { return }
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tickSoftwareEffect() }
        }
        RunLoop.main.add(t, forMode: .common)
        softwareEffectTimer = t
    }

    func calibrationFrame() -> [[LEDColor]] {
        let col = (calibrationTick / 2) % KeyGrid.cols
        return (0..<KeyGrid.rows).map { r in
            (0..<KeyGrid.cols).map { c in c == col ? .white : LEDColor(r: 0, g: 0, b: 0) }
        }
    }

    /// Software per-key frame for the two Windows OEM effects without a published hardware opcode.
    /// Kept as explicit loops + small helpers so the Swift type checker stays fast on older CI toolchains.
    func softwareFrame() -> [[LEDColor]] {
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

    func softwarePixel(row r: Int, col c: Int, x: Double, y: Double,
                               scale: Double, t: Double) -> LEDColor {
        if kbdIteEffect == .sine {
            return softwareSinePixel(x: x, y: y, scale: scale, t: t)
        }
        return softwareGamePixel(row: r, col: c, x: x, y: y, scale: scale)
    }

    func softwareSinePixel(x: Double, y: Double, scale: Double, t: Double) -> LEDColor {
        let wave = sin(x * 0.35 + t) + sin(y * 0.7 - t * 0.8)
        let lum = (wave + 2.0) / 4.0 * scale
        let phase = x * 0.22 + y * 0.38 + t * 0.6
        let red = UInt8(min(255, max(0, (0.5 + 0.5 * sin(phase)) * lum * 255)))
        let green = UInt8(min(255, max(0, (0.5 + 0.5 * sin(phase + 2.094)) * lum * 255)))
        let blue = UInt8(min(255, max(0, (0.5 + 0.5 * sin(phase + 4.188)) * lum * 255)))
        return LEDColor(r: red, g: green, b: blue)
    }

    func softwareGamePixel(row r: Int, col c: Int, x: Double, y: Double,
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

    func softwareSparkRGB(frac: Double) -> (Double, Double, Double) {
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
        lightingWriter.submit { [weak self] in
            let failure: String?
            do {
                try dev.setIte8291PaletteColor(slot: slot, color: color)
                failure = nil
            } catch {
                failure = error.localizedDescription
            }
            Task { @MainActor [weak self] in self?.lastError = failure }
        }
    }

    /// Writes the active keyboard lighting setup into the keyboard's flash once (persists across power cycles).
    func saveIteLightingToFlash() {
        guard device != nil else { return }
        var plan = currentLightingPlan()
        plan.save = true
        writeLighting(plan)
    }

    var colorApplyWorkItem: DispatchWorkItem?

    /// Live color-picker preview: updates state immediately, writes to the keyboard after a short debounce.
    func previewIteColor(_ color: LEDColor) {
        kbdColor = color
        colorApplyWorkItem?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.applyIteLighting() }
        colorApplyWorkItem = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: w)
    }

    // MARK: - WMI Hardware Hotkey Dispatch

    func handleHardwareWMIEvent(_ code: UInt32) {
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
            // Project 0x1A firmware emits spurious 193 (Q-Key) and 168 (Mode State Echo)
            // events with no key press and unchanged mode registers. Advancing to
            // oldMode.nextCycle on such events made the performance tier drift on its own.
            // Only follow the EC's actual register state; never cycle a tier from WMI here.
            guard now >= perfModeCooldownUntil, !perfWriteInProgress else {
                refresh()
                return
            }
            perfModeCooldownUntil = now.addingTimeInterval(1.0)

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
                    // Firmware switched the mode itself (e.g. Q-Key with 0x0741=00).
                    // Re-issue the full mode sequence for the live mode so LED + limits
                    // stay in sync, without advancing to another tier.
                    setPerformanceMode(liveMode, showFeedbackHUD: showHUD)
                    return
                }
            }
            refresh()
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
}
