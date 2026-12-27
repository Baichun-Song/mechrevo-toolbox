import Foundation

/// Performance / thermal profiles supported by Tongfang ModernAda (40-series) EC.
public enum PerformanceMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case office   = "office"
    case balanced = "balanced"
    case turbo    = "turbo"
    case custom   = "custom"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .office:   return L("Office")
        case .balanced: return L("Balanced")
        case .turbo:    return L("Turbo")
        case .custom:   return L("Custom")
        }
    }

    public var symbol: String {
        switch self {
        case .office:   return "leaf.fill"
        case .balanced: return "gauge.with.dots.needle.50percent"
        case .turbo:    return "flame.fill"
        case .custom:   return "slider.horizontal.3"
        }
    }

    /// Cycle order for the physical Q-Key hardware button.
    /// 4-stage cycle matching the official 2026 control center: Office → Balanced → Turbo → Custom → Office.
    public var nextCycle: PerformanceMode {
        switch self {
        case .office:   return .balanced
        case .balanced: return .turbo
        case .turbo:    return .custom
        case .custom:   return .office
        }
    }
}

/// Active fan control strategy.
public enum FanControlMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto   = "auto"
    case boost  = "boost"
    case manual = "manual"
    case curve  = "curve"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .auto:   return L("Auto")
        case .boost:  return L("Max Boost")
        case .manual: return L("Manual")
        case .curve:  return L("Curve")
        }
    }

    public var symbol: String {
        switch self {
        case .auto:   return "fan"
        case .boost:  return "wind"
        case .manual: return "dial.medium.fill"
        case .curve:  return "chart.xyaxis.line"
        }
    }
}

/// Keyboard backlight hardware backend auto-detected on the laptop.
public enum KeyboardBacklightBackend: String, Codable, Sendable {
    case iteFourZoneHID = "ITE 4-Zone USB HID (048D:CE00)"
    case ite8291HID = "ITE 8291 USB HID (048D:600B)"
    case ecSingleZoneRGB = "EC Single-Zone RGB"
    case ecWhite = "EC White Backlight"
    case none = "Not detected"
}

public enum KeyboardLightingEffect: String, CaseIterable, Identifiable, Codable, Sendable {
    case off         = "off"
    case staticColor = "static"
    case rainbow     = "rainbow"
    case breathing   = "breathing"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .off:         return L("Off")
        case .staticColor: return L("Static")
        case .rainbow:     return L("Rainbow")
        case .breathing:   return L("Breathing")
        }
    }
}

/// User-configurable Custom Mode CPU power limits & thermal ceiling.
/// Defaults are safely tuned for Intel Core i7-12650H (Mechrevo Jiguang Pro GM5AR0O).
public struct CustomPowerProfile: Codable, Equatable, Sendable {
    public var pl1Watts: Int           // Sustained power limit (15..115 W)
    public var pl2Watts: Int           // Short burst power limit (25..135 W)
    public var pl4Watts: Int           // Peak instantaneous limit (MUST be >= PL2 + 20 W)
    public var tccEnabled: Bool        // Intel TCC temperature wall
    public var tccTargetC: Int         // Target max CPU temperature (75..100 °C)
    public var cpuTjMaxC: Int          // Silicon TjMax (100 °C for Alder Lake i7-12650H)
    public var fanLinkToCPU: Bool      // Default true for Hackintosh (disabled dGPU reads 0 °C)

    public init(
        pl1Watts: Int = 55,
        pl2Watts: Int = 75,
        pl4Watts: Int = 115,
        tccEnabled: Bool = true,
        tccTargetC: Int = 92,
        cpuTjMaxC: Int = 100,
        fanLinkToCPU: Bool = true
    ) {
        self.pl1Watts = pl1Watts
        self.pl2Watts = pl2Watts
        self.pl4Watts = pl4Watts
        self.tccEnabled = tccEnabled
        self.tccTargetC = tccTargetC
        self.cpuTjMaxC = cpuTjMaxC
        self.fanLinkToCPU = fanLinkToCPU
    }

    /// Returns a hardware-safe clamped copy enforcing PL1 <= PL2 and PL4 >= PL2 + 20W
    /// (prevents VRM BD PROCHOT 0.6 GHz lockup on Tongfang motherboards).
    public func validated() -> CustomPowerProfile {
        var copy = self
        copy.pl1Watts = min(115, max(15, copy.pl1Watts))
        copy.pl2Watts = min(135, max(copy.pl1Watts, copy.pl2Watts))
        copy.pl4Watts = min(200, max(copy.pl2Watts + 20, copy.pl4Watts))
        copy.cpuTjMaxC = min(105, max(90, copy.cpuTjMaxC))
        copy.tccTargetC = min(copy.cpuTjMaxC, max(75, copy.tccTargetC))
        return copy
    }

    /// Encodes Intel TCC register `0x0786` safely (NEVER returns 0x00!).
    public func encodedTCCByte(factoryFallback: UInt8) -> UInt8 {
        if tccEnabled {
            let offset = UInt8(min(40, max(0, cpuTjMaxC - tccTargetC)))
            return 0x80 | (offset & 0x7F)
        } else {
            let safeBase = (factoryFallback & 0x7F)
            return safeBase > 0 ? safeBase : 5 // e.g., 5°C passive offset, never 0x00
        }
    }
}

/// Hardware capabilities probed from MechrevoEC.kext and EC capability bytes.
public struct HardwareCapabilities: Equatable, Sendable {
    public var driverCaps: DriverCapabilities
    public var driverVersion: String
    public var serviceClass: String
    public var projectID: UInt8
    public var supportsUniversalFanCtrl: Bool
    public var supportsFanBoost: Bool
    public var supportsBatteryLimit: Bool
    public var supportsWinLock: Bool
    public var keyboardBackend: KeyboardBacklightBackend
    public var supportsLightBar: Bool

    public init(
        driverCaps: DriverCapabilities = [],
        driverVersion: String = "unknown",
        serviceClass: String = "",
        projectID: UInt8 = 0,
        supportsUniversalFanCtrl: Bool = false,
        supportsFanBoost: Bool = true,
        supportsBatteryLimit: Bool = true,
        supportsWinLock: Bool = true,
        keyboardBackend: KeyboardBacklightBackend = .none,
        supportsLightBar: Bool = false
    ) {
        self.driverCaps = driverCaps
        self.driverVersion = driverVersion
        self.serviceClass = serviceClass
        self.projectID = projectID
        self.supportsUniversalFanCtrl = supportsUniversalFanCtrl
        self.supportsFanBoost = supportsFanBoost
        self.supportsBatteryLimit = supportsBatteryLimit
        self.supportsWinLock = supportsWinLock
        self.keyboardBackend = keyboardBackend
        self.supportsLightBar = supportsLightBar
    }
}

/// Snapshot of all EC-controlled hardware states.
public struct ToolboxState: Equatable, Sendable {
    public var performanceMode: PerformanceMode = .balanced
    public var fanControlMode: FanControlMode = .auto
    public var fanBoost: Bool = false
    public var fanTableLatched: Bool = false
    public var fanIsolated: Bool = false
    public var chargeLimitPercent: Int = 100 // 100 = off/unrestricted, 40..99 = capped
    public var batteryGateActive: Bool = false
    public var fnLock: Bool = false
    public var winKeyLocked: Bool = false
    public var usbAlwaysOn: Bool = false
    public var acAutoBoot: Bool = false
    public var cameraEnabled: Bool = true
    public var kbdLevel: Int = 0             // 0..4
    public var kbdRainbow: Bool = false
    public var customPL1: Int = 0
    public var customPL2: Int = 0
    public var customPL4: Int = 0
    public var customTCCRaw: UInt8 = 0
    // Factory preset power limits (W) for each non-custom tier.
    public var balancePL1: Int = 0
    public var balancePL2: Int = 0
    public var balancePL4: Int = 0
    public var officePL1: Int = 0
    public var officePL2: Int = 0
    public var officePL4: Int = 0
    public var turboPL1: Int = 0
    public var turboPL2: Int = 0
    public var turboPL4: Int = 0
    public var sensors: Sensors = Sensors()

    public init() {}
}

extension ToolboxState {
    /// PL1 / PL2 / PL4 actually in force for the current performance mode.
    /// Custom reads the user-defined 0x0783..0x0785 registers; the other tiers read
    /// their own factory preset registers (0x0730.., 0x0734.., 0x07A7..).
    public var activePowerLimits: (pl1: Int, pl2: Int, pl4: Int) {
        switch performanceMode {
        case .custom:   return (customPL1, customPL2, customPL4)
        case .office:   return (officePL1, officePL2, officePL4)
        case .balanced: return (balancePL1, balancePL2, balancePL4)
        case .turbo:    return (turboPL1, turboPL2, turboPL4)
        }
    }
}

/// High-level controller for Mechrevo / Tongfang (Uniwill) laptops on macOS.
public final class MechrevoDevice: @unchecked Sendable {
    public let connection: ECConnection
    public let hidLighting = IteHidKeyboardController()
    public let hid8291Lighting = Ite8291KeyboardController()
    public let hid8291LightBar = Ite8291LightBarController()
    public let capabilities: HardwareCapabilities
    public private(set) var factoryBalancedTCC: UInt8 = 5

    public init() throws {
        let conn = try ECConnection()
        self.connection = conn

        let (driverCaps, driverVersion) = conn.readCapabilities()

        // Assert APExist (0x0741 bit 0) so the EC hands over mode/fan arbitration to software.
        _ = try? conn.modifyEC(ECReg.apOemByte) { $0 | ECMask.apExist }

        let projectID = (try? conn.readEC(ECReg.projectID)) ?? 0
        let fanCtrl = (try? conn.readEC(ECReg.fanCtrlStatus)) ?? 0
        let sup1 = (try? conn.readEC(ECReg.supportByte1)) ?? 0
        let sup2 = (try? conn.readEC(ECReg.supportByte2)) ?? 0
        let blWhite = (try? conn.readEC(ECReg.backlightWhite)) ?? 0

        if let balTcc = try? conn.readEC(ECReg.balanceTCC), (balTcc & 0x7F) > 0 {
            self.factoryBalancedTCC = balTcc & 0x7F
        }

        let kbdBackend: KeyboardBacklightBackend
        if hidLighting.isAvailable() {
            kbdBackend = .iteFourZoneHID
        } else if hid8291Lighting.isAvailable() {
            kbdBackend = .ite8291HID
        } else if (sup2 & ECMask.supportEcRgbKbd) != 0 {
            kbdBackend = .ecSingleZoneRGB
        } else if (blWhite & 0x01) != 0 || (sup2 & 0x04) == 0 {
            kbdBackend = .ecWhite
        } else {
            kbdBackend = .none
        }

        self.capabilities = HardwareCapabilities(
            driverCaps: driverCaps,
            driverVersion: driverVersion,
            serviceClass: conn.serviceClass,
            projectID: projectID,
            supportsUniversalFanCtrl: (fanCtrl & ECMask.universalFanCtrl) != 0,
            supportsFanBoost: (sup1 & ECMask.supportFanBoost) != 0 || true,
            supportsBatteryLimit: (sup2 & ECMask.supportBattLimit) != 0 || true,
            supportsWinLock: (sup1 & ECMask.supportWinLock) != 0 || true,
            keyboardBackend: kbdBackend,
            supportsLightBar: hid8291LightBar.isAvailable()
        )
    }

    // MARK: - Full State Readout

    public func readState(gpuLowByteMode: GpuFanLowByteMode = .auto, readKeyboardHID: Bool = true) throws -> ToolboxState {
        let addrs: [UInt16] = [
            ECReg.customMode,        // 0
            ECReg.fanBoostClamp,     // 1
            ECReg.modeIndex,         // 2
            ECReg.turboTrigger,      // 3
            ECReg.fanTableLatch,     // 4
            ECReg.fanIsolated,       // 5
            ECReg.batteryLimitUp,    // 6
            ECReg.batteryGateStatus, // 7
            ECReg.fnLock,            // 8
            ECReg.statusByte,        // 9
            ECReg.triggerByte,       // 10
            ECReg.acRecovery,        // 11
            ECReg.cameraCutoff,      // 12
            ECReg.backlightWhite,    // 13
            ECReg.customPL1,         // 14
            ECReg.customPL2,         // 15
            ECReg.customPL4,         // 16
            ECReg.customTCC,         // 17
            ECReg.balancePL1,        // 18
            ECReg.balancePL2,        // 19
            ECReg.balancePL4,        // 20
            ECReg.officePL1,         // 21
            ECReg.officePL2,         // 22
            ECReg.officePL4,         // 23
            ECReg.turboPL1,          // 24
            ECReg.turboPL2,          // 25
            ECReg.turboPL4,          // 26
        ]
        let v = try connection.batchReadEC(addrs)
        guard v.count == addrs.count else { throw ECError.batchFailed("state", -1) }

        var st = ToolboxState()
        let customByte = v[0]
        let r0751 = v[1]
        let r07AB = v[2]
        let r045B = v[3]
        let r07C6 = v[4]
        let r07C5 = v[5]

        // Performance mode decoding (ModernAda 40-series ground truth)
        if customByte == 65 {
            st.performanceMode = .custom
        } else if (r0751 & 0xBF) == 0xA0 || r045B == 1 {
            st.performanceMode = .office
        } else if (r0751 & 0x10) != 0 || (r07AB & 0x1E) == 0x10 {
            st.performanceMode = .turbo
        } else {
            st.performanceMode = .balanced
        }

        st.fanBoost = (r0751 & ECMask.fanBoostClamp) != 0
        st.fanTableLatched = (r07C6 & ECMask.fanTableLatch) != 0
        st.fanIsolated = (r07C5 & ECMask.fanIsolated) != 0

        if st.fanBoost {
            st.fanControlMode = .boost
        } else if st.fanTableLatched {
            // Distinguish manual fixed vs curve by inspecting Zone 0 UpT (manual sets 95°C, curve sets 0°C)
            let zone0Up = (try? connection.readEC(ECReg.ramFanCpuUpT)) ?? 0
            st.fanControlMode = (zone0Up >= 90 && zone0Up <= 100) ? .manual : .curve
        } else {
            st.fanControlMode = .auto
        }

        // Battery charge limit (bit 7 on 0x07B9 readback is active-flag, strip with & 0x7F)
        let rawCap = Int(v[6] & 0x7F)
        st.chargeLimitPercent = (rawCap == 0 || rawCap >= 100) ? 100 : rawCap
        st.batteryGateActive = (v[7] & ECMask.batteryGateActive) != 0

        // Quick switches
        st.fnLock = (v[8] & ECMask.fnLockBit) != 0
        st.winKeyLocked = (v[9] & ECMask.statusWinLock) != 0
        st.usbAlwaysOn = (v[10] & ECMask.triggerUsbCharge) != 0
        st.acAutoBoot = (v[11] & ECMask.acRecoveryBit) != 0
        st.cameraEnabled = (v[12] & ECMask.cameraCutoffBit) == 0

        // Keyboard backlight (EC status estimate, or direct HID query for ITE 8291)
        let bl = v[13]
        st.kbdRainbow = (v[10] & ECMask.triggerRainbow) != 0
        if capabilities.keyboardBackend == .ite8291HID, readKeyboardHID, let s = hid8291Lighting.readState() {
            st.kbdLevel = s.brightnessLevel
            st.kbdRainbow = s.isRainbow
        } else if (bl & 0x02) != 0 {
            st.kbdLevel = 0
        } else if capabilities.keyboardBackend == .ecWhite {
            if (bl & 0x40) != 0 { st.kbdLevel = 4 }
            else if (bl & 0x20) != 0 { st.kbdLevel = 2 }
            else { st.kbdLevel = 0 }
        } else {
            let hi = bl & 0xF0
            if hi >= 0x90 { st.kbdLevel = 4 }
            else if hi >= 0x70 { st.kbdLevel = 3 }
            else if hi >= 0x50 { st.kbdLevel = 2 }
            else if hi >= 0x30 { st.kbdLevel = 1 }
            else { st.kbdLevel = 0 }
        }

        st.customPL1 = Int(v[14])
        st.customPL2 = Int(v[15])
        st.customPL4 = Int(v[16])
        st.customTCCRaw = v[17]
        st.balancePL1 = Int(v[18]); st.balancePL2 = Int(v[19]); st.balancePL4 = Int(v[20])
        st.officePL1  = Int(v[21]); st.officePL2  = Int(v[22]); st.officePL4  = Int(v[23])
        st.turboPL1   = Int(v[24]); st.turboPL2   = Int(v[25]); st.turboPL4   = Int(v[26])
        st.sensors = Sensors.read(from: connection, caps: capabilities.driverCaps, gpuLowByteMode: gpuLowByteMode)
        return st
    }

    // MARK: - Performance Mode & Custom Power Limits

    /// Switches performance mode using the verified Tongfang ModernAda 40-series register protocol.
    /// Preserves current Fan Boost state, USB Always-On, AC Auto-Boot, and Logo brightness bits.
    public func setPerformanceMode(_ mode: PerformanceMode, customProfile: CustomPowerProfile? = nil) throws {
        // Ensure APExist bit 0 is asserted so EC accepts software mode control.
        _ = try? connection.modifyEC(ECReg.apOemByte) { $0 | ECMask.apExist }

        let cur0751 = try connection.readEC(ECReg.fanBoostClamp)
        let cur07AB = try connection.readEC(ECReg.modeIndex)
        let cur0767 = try connection.readEC(ECReg.triggerByte)
        let cur0726 = try connection.readEC(ECReg.acRecovery)
        let cur0727 = try connection.readEC(ECReg.cameraCutoff)

        let boostBit = cur0751 & ECMask.fanBoostClamp
        let usbBit = cur0767 & ECMask.triggerUsbCharge

        switch mode {
        case .office:
            try connection.writeEC(ECReg.acRecovery, cur0726 & ~ECMask.qKeyWhiteAcBit)
            try connection.writeEC(ECReg.cameraCutoff, cur0727 & ~ECMask.qKeyWhiteCamBit)
            try connection.writeEC(ECReg.fanBoostClamp, 0xA0 | boostBit)
            try connection.writeEC(ECReg.modeIndex, (cur07AB & 0xE1) | 0x00)
            try connection.writeEC(ECReg.triggerByte, usbBit | 0x28) // Silent + Latch
            try connection.writeEC(ECReg.turboTrigger, 1)
            try connection.writeEC(ECReg.customMode, 64)
            try connection.writeEC(ECReg.fanRampRate, 0x83)

        case .balanced:
            try connection.writeEC(ECReg.acRecovery, cur0726 & ~ECMask.qKeyWhiteAcBit)
            try connection.writeEC(ECReg.cameraCutoff, cur0727 & ~ECMask.qKeyWhiteCamBit)
            try connection.writeEC(ECReg.fanBoostClamp, 0x00 | boostBit)
            try connection.writeEC(ECReg.modeIndex, (cur07AB & 0xE1) | 0x00)
            try connection.writeEC(ECReg.triggerByte, usbBit | 0x20) // Latch
            try connection.writeEC(ECReg.turboTrigger, 0)
            try connection.writeEC(ECReg.customMode, 64)
            try connection.writeEC(ECReg.fanRampRate, 0x83)

        case .turbo:
            try connection.writeEC(ECReg.acRecovery, cur0726 & ~ECMask.qKeyWhiteAcBit)
            try connection.writeEC(ECReg.cameraCutoff, cur0727 & ~ECMask.qKeyWhiteCamBit)
            try connection.writeEC(ECReg.fanBoostClamp, 0x10 | boostBit)
            try connection.writeEC(ECReg.modeIndex, (cur07AB & 0xE1) | 0x10)
            try connection.writeEC(ECReg.triggerByte, usbBit | 0x20) // Latch
            try connection.writeEC(ECReg.turboTrigger, 0)
            try connection.writeEC(ECReg.customMode, 64)
            try connection.writeEC(ECReg.fanRampRate, 0x81) // Fastest safe ramp (never 0x00!)

        case .custom:
            // CRITICAL ORDERING: MUST unlock CustomMode (0x0706 = 65) BEFORE writing 0x07AB/0x0767,
            // otherwise the EC firmware overwrites custom PL1/PL2/PL4 with factory ROM defaults!
            try connection.writeEC(ECReg.customMode, 65)
            try connection.writeEC(ECReg.fanBoostClamp, 0x10 | boostBit)
            try connection.writeEC(ECReg.modeIndex, (cur07AB & 0xE1) | 0x10)
            try connection.writeEC(ECReg.turboTrigger, 0)

            if let profile = customProfile?.validated() {
                try applyPowerLimitsRaw(profile)
            }
            try connection.writeEC(ECReg.triggerByte, usbBit | 0x20) // Latch
            try connection.writeEC(ECReg.fanRampRate, 0x81)
            // The EC re-evaluates the mode LED on the 0x0751 / 0x0767 latch, so the Q-Key
            // white override must be asserted AFTER the mode registers are written (writing
            // it before 0x0751 lets the purple Turbo colour win over the white override).
            try connection.writeEC(ECReg.acRecovery, cur0726 | ECMask.qKeyWhiteAcBit)
            try connection.writeEC(ECReg.cameraCutoff, cur0727 | ECMask.qKeyWhiteCamBit)
        }
    }

    /// Applies Custom CPU Power Limits (PL1 / PL2 / PL4) and Intel TCC thermal ceiling.
    /// Automatically switches into Custom mode (`0x0706 = 65`) first if needed.
    public func applyCustomPowerProfile(_ profile: CustomPowerProfile) throws {
        let safe = profile.validated()
        try setPerformanceMode(.custom, customProfile: safe)
    }

    private func applyPowerLimitsRaw(_ safe: CustomPowerProfile) throws {
        let tccByte = safe.encodedTCCByte(factoryFallback: factoryBalancedTCC)
        try connection.batchWriteEC([
            ECWriteEntry(ECReg.customPL1, UInt8(safe.pl1Watts)),
            ECWriteEntry(ECReg.customPL2, UInt8(safe.pl2Watts)),
            ECWriteEntry(ECReg.customPL4, UInt8(safe.pl4Watts)),
            ECWriteEntry(ECReg.customTCC, tccByte),
        ])
    }

    // MARK: - Fan Control (Auto / Boost / Manual Fixed / Custom 16-Point Curve)

    /// Restores full hardware EC automatic fan control.
    public func setFanAuto() throws {
        _ = try connection.modifyEC(ECReg.fanBoostClamp) { $0 & ~ECMask.fanBoostClamp }
        _ = try connection.modifyEC(ECReg.fanTableLatch) { $0 & ~ECMask.fanTableLatch }
        _ = try connection.modifyEC(ECReg.fanIsolated) { $0 & ~ECMask.fanIsolated }
        let cur0767 = try connection.readEC(ECReg.triggerByte)
        try connection.writeEC(ECReg.triggerByte, (cur0767 & ECMask.triggerUsbCharge) | ECMask.triggerPwmLatch)
    }

    /// Enables or disables hardware Fan Boost (100% max cooling, equivalent to Fn+1).
    public func setFanBoost(_ on: Bool) throws {
        _ = try connection.modifyEC(ECReg.fanBoostClamp) {
            on ? ($0 | ECMask.fanBoostClamp) : ($0 & ~ECMask.fanBoostClamp)
        }
    }

    /// Sets fixed manual fan speeds (0..100%) for CPU and GPU fans.
    /// Uses Universal EC Fan Control (`0x0F00..0x0F5F` with automatic 96°C+ 100% fail-safe)
    /// plus immediate `0x1804`/`0x1809` WMI write for instant acoustic response when available.
    public func setManualFanSpeed(cpuPercent: Int, gpuPercent: Int) throws {
        let cpuPct = min(100, max(0, cpuPercent))
        let gpuPct = min(100, max(0, gpuPercent))

        // 1. Disarm latch and Fan Boost before modifying the table.
        _ = try connection.modifyEC(ECReg.fanBoostClamp) { $0 & ~ECMask.fanBoostClamp }
        _ = try connection.modifyEC(ECReg.fanTableLatch) { $0 & ~ECMask.fanTableLatch }
        _ = try connection.modifyEC(ECReg.apOemByte) { $0 | ECMask.apExist | ECMask.apActive }

        // 2. Enable independent CPU/GPU fan table channels so manual GPU % works even if dGPU = 0°C.
        _ = try connection.modifyEC(ECReg.fanIsolated) { $0 | ECMask.fanIsolated }

        // 3. Write 96-byte fail-safe fixed table (Zone 0 = fixed duty, Zones 1..15 = 96°C+ 100% safety).
        let table = FanTableData.buildManualFixed(cpuPercent: cpuPct, gpuPercent: gpuPct)
        try connection.batchWriteEC(table.toWriteEntries(isManualFixed: true))

        // 4. Commit hardware latch & pulse trigger.
        _ = try connection.modifyEC(ECReg.fanTableLatch) { $0 | ECMask.fanTableLatch }
        let cur0767 = try connection.readEC(ECReg.triggerByte)
        try connection.writeEC(ECReg.triggerByte, (cur0767 & ECMask.triggerUsbCharge) | ECMask.triggerPwmLatch)

        // 5. Optional instant WMI immediate duty kick (0x1804 / 0x1809) when WMI transport is active.
        if capabilities.driverCaps.contains(.wmiMgmt) {
            let cpuDuty: UInt8 = cpuPct == 0 ? 1 : UInt8(min(200, cpuPct * 2))
            let gpuDuty: UInt8 = gpuPct == 0 ? 1 : UInt8(min(200, gpuPct * 2))
            _ = try? connection.writeEC(ECReg.immFan0Duty, cpuDuty)
            _ = try? connection.writeEC(ECReg.immFan1Duty, gpuDuty)
        }
    }

    /// Applies a custom 16-step RamFan1p5 temperature → duty curve to the EC.
    /// - Parameter linkGpuToCpu: When `true` (recommended on Hackintosh where the RTX 4060 dGPU is disabled
    ///   and reads 0 °C), clears `0x07C5` bit 7 so both fans track CPU temperature in unison.
    public func setFanCurve(cpuPoints: [FanCurvePoint], gpuPoints: [FanCurvePoint], linkGpuToCpu: Bool = true) throws {
        let effectiveGpu = linkGpuToCpu ? cpuPoints : (gpuPoints.isEmpty ? cpuPoints : gpuPoints)
        let table = FanTableData.buildCustom(cpuCurve: cpuPoints, gpuCurve: effectiveGpu)
        try applyFanTable(table, linkGpuToCpu: linkGpuToCpu)
    }

    /// Applies a prebuilt `FanTableData` (e.g. `.presetOffice`, `.presetBalanced`, `.presetTurbo`).
    public func applyFanTable(_ table: FanTableData, linkGpuToCpu: Bool = true) throws {
        // 1. Disarm Fan Boost and perform OpenRevo pre-latch toggle (0x04 -> 0x00) to guarantee clean edge.
        _ = try connection.modifyEC(ECReg.fanBoostClamp) { $0 & ~ECMask.fanBoostClamp }
        try connection.writeEC(ECReg.fanTableLatch, ECMask.fanTableLatch)
        try connection.writeEC(ECReg.fanTableLatch, 0x00)

        // 2. Assert APExist + APActive so EC executes RAM table rather than ROM curves.
        _ = try connection.modifyEC(ECReg.apOemByte) { $0 | ECMask.apExist | ECMask.apActive }

        // 3. Configure linked vs independent fan tracking.
        _ = try connection.modifyEC(ECReg.fanIsolated) {
            linkGpuToCpu ? ($0 & ~ECMask.fanIsolated) : ($0 | ECMask.fanIsolated)
        }

        // 4. Write all 96 bytes atomically via kernel batch write.
        try connection.batchWriteEC(table.toWriteEntries(isManualFixed: false))

        // 5. Commit latch & pulse PWM refresh trigger.
        try connection.writeEC(ECReg.fanTableLatch, ECMask.fanTableLatch)
        let cur0767 = try connection.readEC(ECReg.triggerByte)
        try connection.writeEC(ECReg.triggerByte, (cur0767 & ECMask.triggerUsbCharge) | ECMask.triggerPwmLatch)
    }

    // MARK: - Battery Charge Limit

    /// Sets the hardware battery charge cap (`40...100`; `100` disables the cap).
    /// - Parameter persistWithPulse: On Tongfang BIOS variants that gate NVRAM persistence behind
    ///   `0x07C3`, pulses `0x07C3 = 0x04` for 2.5 s so the EC latches the limit into firmware,
    ///   then restores the original `0x07C3` value (backed by a kernel-level auto-restore failsafe).
    public func setBatteryChargeLimit(_ percent: Int, persistWithPulse: Bool = false) throws {
        let clamped = min(100, max(40, percent))
        let isOff = clamped >= 100
        let upper: UInt8 = isOff ? 0 : UInt8(clamped)
        let lower: UInt8 = isOff ? 0 : UInt8(max(35, clamped - 5))

        // Preserve bit 3 (touchpad enable) on 0x07A6!
        let cur07A6 = try connection.readEC(ECReg.batteryProtMode)
        let tpBit = cur07A6 & ECMask.touchpadBit
        let protBase: UInt8
        if isOff {
            protBase = ECMask.batteryLongLife
        } else if clamped <= 65 {
            protBase = ECMask.batteryStation
        } else {
            protBase = ECMask.batteryBalance
        }

        if persistWithPulse {
            let orig07C3 = try connection.readEC(ECReg.platformRealID)
            let needPulse = (orig07C3 != 4 && orig07C3 != 5)
            if needPulse {
                try connection.writeEC(ECReg.platformRealID, 0x04)
            }
            defer {
                if needPulse {
                    _ = try? connection.writeEC(ECReg.platformRealID, orig07C3)
                }
            }
            try connection.writeEC(ECReg.batteryLimitUp, upper)
            try connection.writeEC(ECReg.batteryLimitDown, lower)
            try connection.writeEC(ECReg.batteryProtMode, protBase | tpBit)
            if needPulse {
                // Allow the EC firmware's 2-second poll cycle to latch the new limit.
                Thread.sleep(forTimeInterval: 2.5)
            }
        } else {
            try connection.writeEC(ECReg.batteryLimitUp, upper)
            try connection.writeEC(ECReg.batteryLimitDown, lower)
            try connection.writeEC(ECReg.batteryProtMode, protBase | tpBit)
        }
    }

    // MARK: - Quick Hardware Switches

    public func setFnLock(_ on: Bool) throws {
        _ = try connection.modifyEC(ECReg.fnLock) {
            on ? ($0 | ECMask.fnLockBit) : ($0 & ~ECMask.fnLockBit)
        }
    }

    public func setWinKeyLock(_ on: Bool) throws {
        let curStatus = try connection.readEC(ECReg.statusByte)
        let isLocked = (curStatus & ECMask.statusWinLock) != 0
        guard isLocked != on else { return }
        // Win Lock is edge-triggered via 0x0767 bit 0.
        let curTrig = try connection.readEC(ECReg.triggerByte)
        try connection.writeEC(ECReg.triggerByte, curTrig | ECMask.triggerWinLock)
    }

    public func setUsbAlwaysOn(_ on: Bool) throws {
        // Guard AC Auto-Boot bit (0x0726 bit 3) against firmware cross-coupling.
        let savedAC = (try? connection.readEC(ECReg.acRecovery))
        _ = try connection.modifyEC(ECReg.triggerByte) {
            on ? ($0 | ECMask.triggerUsbCharge) : ($0 & ~ECMask.triggerUsbCharge)
        }
        if let ac = savedAC, let after = try? connection.readEC(ECReg.acRecovery),
           (after & ECMask.acRecoveryBit) != (ac & ECMask.acRecoveryBit) {
            _ = try? connection.writeEC(ECReg.acRecovery, (after & ~ECMask.acRecoveryBit) | (ac & ECMask.acRecoveryBit))
        }
    }

    public func setAcAutoBoot(_ on: Bool) throws {
        _ = try connection.modifyEC(ECReg.acRecovery) {
            on ? ($0 | ECMask.acRecoveryBit) : ($0 & ~ECMask.acRecoveryBit)
        }
    }

    public func setCameraEnabled(_ on: Bool) throws {
        // Inverted logic: bit 3 = 1 cuts hardware power to the camera module.
        _ = try connection.modifyEC(ECReg.cameraCutoff) {
            on ? ($0 & ~ECMask.cameraCutoffBit) : ($0 | ECMask.cameraCutoffBit)
        }
    }

    // MARK: - Keyboard Backlight (Auto-routed: ITE 4-Zone USB HID / EC Single-Zone RGB / EC White)

    public func setKeyboardLighting(
        effect: KeyboardLightingEffect,
        brightnessLevel: Int,
        color: LEDColor = .cyan
    ) throws {
        let lvl = min(4, max(0, brightnessLevel))
        let isOn = (effect != .off) && (lvl > 0)

        switch capabilities.keyboardBackend {
        case .iteFourZoneHID:
            // Clear EC hardware power cutoff bit 1 on 0x078C when turning on.
            _ = try? connection.modifyEC(ECReg.backlightWhite) { isOn ? ($0 & ~0x02) : ($0 | 0x02) }
            let ok: Bool
            if !isOn {
                ok = hidLighting.setOff()
            } else {
                switch effect {
                case .off:         ok = hidLighting.setOff()
                case .staticColor: ok = hidLighting.setStatic(color: color, brightnessLevel: lvl)
                case .rainbow:     ok = hidLighting.setRainbow(brightnessLevel: lvl)
                case .breathing:   ok = hidLighting.setBreathing(color: color, brightnessLevel: lvl)
                }
            }
            if !ok { throw ECError.unsupported("ITE 4-Zone HID Keyboard") }

        case .ite8291HID:
            let ok: Bool
            if !isOn {
                ok = hid8291Lighting.setOff()
            } else {
                switch effect {
                case .off:         ok = hid8291Lighting.setOff()
                case .staticColor: ok = hid8291Lighting.setStatic(color: color, brightnessLevel: lvl)
                case .rainbow:     ok = hid8291Lighting.setRainbow(brightnessLevel: lvl)
                case .breathing:   ok = hid8291Lighting.setBreathing(color: color, brightnessLevel: lvl)
                }
            }
            if !ok { throw ECError.unsupported(Self.ite8291Label) }

        case .ecSingleZoneRGB:
            try applyEcSingleZoneRGB(isOn: isOn, effect: effect, level: lvl, color: color)

        case .ecWhite:
            try applyEcWhiteBacklight(isOn: isOn, level: lvl)

        case .none:
            throw ECError.unsupported("Keyboard backlight")
        }
    }

    // MARK: - ITE 8291 HID Keyboard (048D:600B)

    private func require8291() throws {
        guard capabilities.keyboardBackend == .ite8291HID else {
            throw ECError.unsupported(Self.ite8291Label)
        }
    }

    /// Runs one ITE 8291 HID command, converting a `false` return into the localized error.
    @discardableResult
    private func send8291(_ command: (Ite8291KeyboardController) -> Bool) throws -> Bool {
        try require8291()
        guard command(hid8291Lighting) else { throw ECError.unsupported(Self.ite8291Label) }
        return true
    }

    /// Rich lighting control for ITE 8291 keyboards: effect, speed, palette color, direction and reactive flag.
    public func setIte8291Lighting(
        effect: Ite8291Effect,
        brightnessLevel: Int,
        speed: Int = 5,
        palette: Ite8291Palette = .random,
        direction: Ite8291Direction = .right,
        reactive: Bool = false,
        save: Bool = false
    ) throws {
        let lvl = min(4, max(0, brightnessLevel))
        try send8291 { dev in
            lvl == 0
                ? dev.setOff()
                : dev.setEffect(effect, speed: speed, brightnessLevel: lvl, palette: palette, direction: direction, reactive: reactive, save: save)
        }
    }

    /// Effect command with a raw device brightness value (0...50).
    public func setIte8291Lighting(
        effect: Ite8291Effect,
        brightness: Int,
        speed: Int = 5,
        palette: Ite8291Palette = .random,
        direction: Ite8291Direction = .right,
        reactive: Bool = false,
        save: Bool = false
    ) throws {
        let raw = min(50, max(0, brightness))
        try send8291 { dev in
            raw == 0
                ? dev.setOff()
                : dev.setEffect(effect, speed: speed, brightness: raw, palette: palette, direction: direction, reactive: reactive, save: save)
        }
    }

    public func setIte8291Static(color: LEDColor, brightnessLevel: Int, save: Bool = false) throws {
        let lvl = min(4, max(0, brightnessLevel))
        try send8291 { dev in
            lvl == 0 ? dev.setOff() : dev.setStatic(color: color, brightnessLevel: lvl, save: save)
        }
    }

    public func setIte8291Static(color: LEDColor, brightness: Int, save: Bool = false) throws {
        let raw = min(50, max(0, brightness))
        try send8291 { dev in
            raw == 0 ? dev.setOff() : dev.setStatic(color: color, brightness: raw, save: save)
        }
    }

    public func setIte8291Breathing(color: LEDColor, brightnessLevel: Int, speed: Int = 5, save: Bool = false) throws {
        let lvl = min(4, max(0, brightnessLevel))
        try send8291 { dev in
            lvl == 0 ? dev.setOff() : dev.setBreathing(color: color, brightnessLevel: lvl, speed: speed, save: save)
        }
    }

    public func setIte8291Breathing(color: LEDColor, brightness: Int, speed: Int = 5, save: Bool = false) throws {
        let raw = min(50, max(0, brightness))
        try send8291 { dev in
            raw == 0 ? dev.setOff() : dev.setBreathing(color: color, brightness: raw, speed: speed, save: save)
        }
    }

    /// Per-key 6x21 color map with a raw device brightness value (0...50).
    public func setIte8291Keys(_ colors: [[LEDColor]], brightness: Int, save: Bool = false) throws {
        let raw = min(50, max(0, brightness))
        try send8291 { dev in
            raw == 0 ? dev.setOff() : dev.setKeys(colors, brightness: raw, save: save)
        }
    }

    public func setIte8291Off() throws {
        try send8291 { $0.setOff() }
    }

    public func setIte8291BrightnessLevel(_ level: Int) throws {
        try send8291 { $0.setBrightnessLevel(level) }
    }

    public func setIte8291Brightness(_ value: Int) throws {
        try send8291 { $0.setBrightness(value) }
    }

    public func setIte8291PaletteColor(slot: Int, color: LEDColor) throws {
        try send8291 { $0.setPaletteColor(slot: slot, color: color) }
    }

    public func readIte8291State() -> Ite8291KeyboardController.State? {
        guard capabilities.keyboardBackend == .ite8291HID else { return nil }
        return hid8291Lighting.readState()
    }

    public func readIte8291Firmware() -> String? {
        guard capabilities.keyboardBackend == .ite8291HID else { return nil }
        return hid8291Lighting.firmwareVersion()
    }

    // MARK: - Coastline Light Bar (ITE 8233, 048D:7001)

    private static let ite8291Label = "ITE 8291 HID Keyboard"
    private static let lightBarLabel = "ITE 8233 Light Bar"

    private func requireLightBar() throws {
        guard capabilities.supportsLightBar else {
            throw ECError.unsupported(Self.lightBarLabel)
        }
    }

    public func setIte8291LightBar(_ config: Ite8291LightBarConfig) throws {
        try requireLightBar()
        if !hid8291LightBar.apply(config) { throw ECError.unsupported(Self.lightBarLabel) }
    }

    public func setIte8291LightBarPaletteColor(slot: Int, color: LEDColor) throws {
        try requireLightBar()
        if !hid8291LightBar.setPaletteColor(slot: slot, color: color) { throw ECError.unsupported(Self.lightBarLabel) }
    }

    public func readIte8291LightBarFirmware() -> String? {
        guard capabilities.supportsLightBar else { return nil }
        return hid8291LightBar.firmwareVersion()
    }

    private func applyEcSingleZoneRGB(isOn: Bool, effect: KeyboardLightingEffect, level: Int, color: LEDColor) throws {
        let curBl = try connection.readEC(ECReg.backlightWhite)
        var nextBl = curBl
        if isOn {
            nextBl &= ~0x03
            nextBl &= 0x0F
            let highNibble: UInt8
            switch level {
            case 1:  highNibble = 0x30
            case 2:  highNibble = 0x50
            case 3:  highNibble = 0x70
            default: highNibble = 0x90
            }
            nextBl |= highNibble
        } else {
            nextBl = (nextBl & 0x0D) | 0x12
        }
        try connection.writeEC(ECReg.backlightWhite, nextBl)
        _ = try connection.modifyEC(ECReg.triggerByte) { $0 | ECMask.triggerPwmLatch }

        // Clear single-color breathing lock bits (0x0768[2:0])
        _ = try? connection.modifyEC(ECReg.statusByte) { $0 & 0xF8 }

        let curTrig = try connection.readEC(ECReg.triggerByte)
        if !isOn {
            try connection.batchWriteEC([
                ECWriteEntry(ECReg.rgbRed, 0),
                ECWriteEntry(ECReg.rgbGreen, 0),
                ECWriteEntry(ECReg.rgbBlue, 0),
                ECWriteEntry(ECReg.triggerByte, (curTrig & ~ECMask.triggerRainbow) | ECMask.triggerPwmLatch),
            ])
        } else if effect == .rainbow {
            let rVal: UInt8 = (color.r == 0 && color.g == 0 && color.b == 0) ? 50 : UInt8(max(1, min(50, (Int(color.r) * 50) / 255)))
            let gVal: UInt8 = (color.r == 0 && color.g == 0 && color.b == 0) ? 40 : UInt8(max(1, min(50, (Int(color.g) * 50) / 255)))
            let bVal: UInt8 = (color.r == 0 && color.g == 0 && color.b == 0) ? 40 : UInt8(max(1, min(50, (Int(color.b) * 50) / 255)))
            try connection.batchWriteEC([
                ECWriteEntry(ECReg.rgbRed, rVal),
                ECWriteEntry(ECReg.rgbGreen, gVal),
                ECWriteEntry(ECReg.rgbBlue, bVal),
                ECWriteEntry(ECReg.triggerByte, curTrig | ECMask.triggerRainbow | ECMask.triggerPwmLatch),
            ])
        } else {
            let rVal: UInt8, gVal: UInt8, bVal: UInt8
            if color.r == 255 && color.g == 255 && color.b == 255 {
                (rVal, gVal, bVal) = (50, 40, 40) // Tongfang white balance
            } else {
                rVal = color.r == 0 ? 0 : UInt8(max(1, min(50, (Int(color.r) * 50) / 255)))
                gVal = color.g == 0 ? 0 : UInt8(max(1, min(50, (Int(color.g) * 50) / 255)))
                bVal = color.b == 0 ? 0 : UInt8(max(1, min(50, (Int(color.b) * 50) / 255)))
            }
            try connection.batchWriteEC([
                ECWriteEntry(ECReg.rgbRed, rVal),
                ECWriteEntry(ECReg.rgbGreen, gVal),
                ECWriteEntry(ECReg.rgbBlue, bVal),
                ECWriteEntry(ECReg.triggerByte, (curTrig & ~ECMask.triggerRainbow) | ECMask.triggerPwmLatch),
            ])
        }
    }

    private func applyEcWhiteBacklight(isOn: Bool, level: Int) throws {
        let target: UInt8
        if !isOn || level == 0 {
            target = 0x01
        } else if level <= 2 {
            target = 0x21 // 50% PWM
        } else {
            target = 0x41 // 100% PWM
        }
        try connection.writeEC(ECReg.backlightWhite, target)
        _ = try connection.modifyEC(ECReg.triggerByte) { $0 | ECMask.triggerPwmLatch }
    }

    // MARK: - Diagnostics

    /// Reads safe diagnostic registers for troubleshooting and bug reports.
    public func readDiagnosticSnapshot() -> [(addr: UInt16, name: String, value: UInt8?)] {
        let regs: [(UInt16, String)] = [
            (ECReg.cpuTemp, "CPU Temp (°C)"),
            (ECReg.gpuTemp, "GPU Temp (°C)"),
            (ECReg.turboTrigger, "Turbo/Silent Trigger"),
            (ECReg.mainFanRPMHigh, "CPU Fan RPM Hi"),
            (ECReg.mainFanRPMLow, "CPU Fan RPM Lo"),
            (ECReg.secondFanRPMLowA, "GPU Fan RPM Lo (A)"),
            (ECReg.secondFanRPMHigh, "GPU Fan RPM Hi"),
            (ECReg.secondFanRPMLowB, "GPU Fan RPM Lo (B)"),
            (ECReg.customMode, "CustomMode (64/65)"),
            (ECReg.acRecovery, "AC Recovery / LED"),
            (ECReg.cameraCutoff, "Camera Cutoff / LED"),
            (ECReg.projectID, "Uniwill ProjectID"),
            (ECReg.apOemByte, "APExist / APActive"),
            (ECReg.batteryGateStatus, "Battery Gate Status"),
            (ECReg.fnLock, "Fn Lock"),
            (ECReg.fanBoostClamp, "Mode / FanBoost"),
            (ECReg.mainFanDutyByte, "CPU Fan Duty (0..200)"),
            (ECReg.secondFanDutyByte, "GPU Fan Duty (0..200)"),
            (ECReg.supportByte1, "SupportByte1"),
            (ECReg.supportByte2, "SupportByte2"),
            (ECReg.triggerByte, "TriggerByte"),
            (ECReg.statusByte, "StatusByte"),
            (ECReg.customPL1, "Custom PL1 (W)"),
            (ECReg.customPL2, "Custom PL2 (W)"),
            (ECReg.customPL4, "Custom PL4 (W)"),
            (ECReg.customTCC, "Custom TCC"),
            (ECReg.balancePL1, "Balanced PL1 (W)"),
            (ECReg.balancePL2, "Balanced PL2 (W)"),
            (ECReg.balancePL4, "Balanced PL4 (W)"),
            (ECReg.officePL1, "Office PL1 (W)"),
            (ECReg.officePL2, "Office PL2 (W)"),
            (ECReg.officePL4, "Office PL4 (W)"),
            (ECReg.turboPL1, "Turbo PL1 (W)"),
            (ECReg.turboPL2, "Turbo PL2 (W)"),
            (ECReg.turboPL4, "Turbo PL4 (W)"),
            (ECReg.fanRampRate, "Fan Ramp Rate"),
            (ECReg.backlightWhite, "Backlight White/RGB"),
            (ECReg.fanCtrlStatus, "Universal Fan Ctrl"),
            (ECReg.batteryProtMode, "Battery Prot Mode"),
            (ECReg.modeIndex, "Mode Index / Logo"),
            (ECReg.batteryLimitUp, "Battery Upper Cap"),
            (ECReg.platformRealID, "PlatformRealID Gate"),
            (ECReg.fanIsolated, "Fan Isolated Bit"),
            (ECReg.fanTableLatch, "Fan Table Latch"),
            (ECReg.powerStatus, "Power/AC Status"),
            (ECReg.batteryLimitDown, "Battery Lower Cap"),
            (0x07E8, "Mode Request / 07E8"),
            (0x0701, "Counter 0701"),
            (0x0703, "Counter 0703"),
            (0x07D5, "07D5"),
        ]
        return regs.map { ($0.0, $0.1, try? connection.readEC($0.0)) }
    }
}
