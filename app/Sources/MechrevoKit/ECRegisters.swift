import Foundation

/// Verified Mechrevo / Tongfang (Uniwill) EC RAM register map & bitmasks.
/// Cross-verified against OpenRevo (ec_registry.json), L-Mechrevo, tuxedo-drivers,
/// and Linux kernel uniwill-laptop / mechrevo-drivers documentation.
public enum ECReg {
    // MARK: - Telemetry Sensors (0x0400..0x04FF)
    public static let cpuTemp: UInt16           = 0x043E // CPU package/EC temp (°C)
    public static let gpuTemp: UInt16           = 0x044F // GPU EC temp (°C; 0 when dGPU off on macOS)
    public static let turboTrigger: UInt16      = 0x045B // 1 = Silent/Office active, 0 = Balance/Turbo/Custom
    public static let mainFanDuty04: UInt16     = 0x0461 // CPU fan duty readback (0..200, 200 = 100%); NOT power
    public static let secondFanDuty04: UInt16   = 0x0469 // GPU fan duty readback (0..200, 200 = 100%); NOT power
    public static let mainFanRPMHigh: UInt16    = 0x0464 // CPU fan RPM high byte (big-endian)
    public static let mainFanRPMLow: UInt16     = 0x0465 // CPU fan RPM low byte
    public static let secondFanRPMHigh: UInt16  = 0x046C // GPU fan RPM high byte (big-endian)
    public static let secondFanRPMLowA: UInt16  = 0x046B // GPU fan RPM low byte (GM6PX0X / OpenRevo default)
    public static let secondFanRPMLowB: UInt16  = 0x046D // GPU fan RPM low byte (GM6BG0Q / uniwill-acpi)

    // MARK: - Identity & Capability Registers (0x0700..0x07FF)
    public static let customMode: UInt16        = 0x0706 // 64 (0x40) = factory preset, 65 (0x41) = custom mode
    public static let acRecovery: UInt16        = 0x0726 // bit 3 = AC auto-boot, bit 7 = Q-Key white LED (custom)
    public static let cameraCutoff: UInt16      = 0x0727 // bit 3 = camera power cutoff (1=OFF), bit 6 = Q-Key white LED
    public static let projectID: UInt16         = 0x0740 // Uniwill Barebone/Project ID
    public static let apOemByte: UInt16         = 0x0741 // bit 0 = APExist, bit 7 = APActive
    public static let batteryGateStatus: UInt16 = 0x0742 // bit 2 = hardware charge limit actively gating
    public static let fnLock: UInt16            = 0x074E // bit 4 = Fn lock enabled
    public static let fanBoostClamp: UInt16     = 0x0751 // 0xA0 Office / 0x00 Balance / 0x10 Turbo | bit 4 SuperPerf | bit 6 FanBoost
    public static let mainFanDutyByte: UInt16   = 0x075B // Main fan duty readback (0..200)
    public static let secondFanDutyByte: UInt16 = 0x075C // Second fan duty readback (0..200)
    public static let supportByte1: UInt16      = 0x0765 // bit 7 FanBoost, bit 6 Lightbar, bit 5 WinLock
    public static let supportByte2: UInt16      = 0x0766 // bit 6 BatteryLimit, bit 2 1-zone EC RGB keyboard
    public static let triggerByte: UInt16       = 0x0767 // bit 0 WinLock, bit 2 FanBoost, bit 3 Silent, bit 4 USB, bit 5 Latch, bit 6 Logo, bit 7 Rainbow
    public static let statusByte: UInt16        = 0x0768 // bit 0 WinLock status; bits [2:0] RGB breathing palette
    public static let rgbRed: UInt16            = 0x0769 // EC single-zone RGB red (0..50)
    public static let rgbGreen: UInt16          = 0x076A // EC single-zone RGB green (0..50)
    public static let rgbBlue: UInt16           = 0x076B // EC single-zone RGB blue (0..50)
    public static let batteryPlatformOvr: UInt16 = 0x0770 // ROMID[0] (write 0xFF only to reset override)

    // MARK: - CPU Power & Thermal Limits (Factory Readout + Custom Override)
    public static let balancePL1: UInt16        = 0x0730
    public static let balancePL2: UInt16        = 0x0731
    public static let balancePL4: UInt16        = 0x0732
    public static let officePL1: UInt16         = 0x0734
    public static let officePL2: UInt16         = 0x0735
    public static let officePL4: UInt16         = 0x0736
    public static let customPL1: UInt16         = 0x0783 // Sustained CPU power limit (W, 0 = factory)
    public static let customPL2: UInt16         = 0x0784 // Short-term CPU burst limit (W, 0 = factory)
    public static let customPL4: UInt16         = 0x0785 // Peak instantaneous limit (W, MUST be >= PL2 + 20!)
    public static let customTCC: UInt16         = 0x0786 // Intel: 0x80 | (TjMax - targetC); NEVER write 0x00!
    public static let fanRampRate: UInt16       = 0x0787 // 0x80 | (ms/100); 0x81 = fastest safe, 0x83 = smooth 300ms
    public static let backlightWhite: UInt16    = 0x078C // bit 0 white-only, bit 1 power-off, high nibble brightness
    public static let fanCtrlStatus: UInt16     = 0x078E // bit 6 (0x40) = Universal EC Fan Control / RamFan1p5 supported
    public static let batteryProtMode: UInt16   = 0x07A6 // 0x01 LongLife(100%), 0x11 Balance(80%), 0x21 Station(60%) | bit 3 Touchpad
    public static let turboPL1: UInt16          = 0x07A7
    public static let turboPL2: UInt16          = 0x07A8
    public static let turboPL4: UInt16          = 0x07A9
    public static let modeIndex: UInt16         = 0x07AB // bits [4:1] mode (0x00 / 0x10), bits [7:5] logo brightness, bit 0 logo support
    public static let batteryLimitUp: UInt16    = 0x07B9 // Charge upper cap % (0 = 100%, bit 7 readback = active flag)
    public static let platformRealID: UInt16    = 0x07C3 // Battery limit gate (4/5 opens firmware storage pulse)
    public static let fanIsolated: UInt16       = 0x07C5 // bit 7 (0x80) = independent CPU & GPU custom fan tables
    public static let fanTableLatch: UInt16     = 0x07C6 // bit 2 (0x04) = enable/commit 0x0F00..0x0F5F RamFan1p5 table
    public static let powerStatus: UInt16       = 0x07CC // bit 0 = DC barrel jack online, bits [5:1] Type-C PD status
    public static let batteryLimitDown: UInt16  = 0x07D0 // Recharge resume threshold % (upper - 5)
    public static let balanceTCC: UInt16        = 0x07D8
    public static let officeTCC: UInt16         = 0x07D9
    public static let turboTCC: UInt16          = 0x07DA

    // MARK: - RamFan1p5 16-Point Custom Fan Table (0x0F00..0x0F5F)
    public static let ramFanCpuUpT: UInt16      = 0x0F00 // 16 bytes
    public static let ramFanCpuDownT: UInt16    = 0x0F10 // 16 bytes
    public static let ramFanCpuDuty: UInt16     = 0x0F20 // 16 bytes (0..200)
    public static let ramFanGpuUpT: UInt16      = 0x0F30 // 16 bytes
    public static let ramFanGpuDownT: UInt16    = 0x0F40 // 16 bytes
    public static let ramFanGpuDuty: UInt16     = 0x0F50 // 13..16 bytes (0..200)
    public static let ramFanMaxThresh1: UInt16  = 0x0F5D
    public static let ramFanMaxThresh2: UInt16  = 0x0F5E
    public static let ramFanTableCtrl: UInt16   = 0x0F5F // NEVER write 0x00! Keep in [0xA0, 0xC8].

    // MARK: - Immediate Fan & Backlight Registers (WMI 0x18xx)
    public static let immFan0Duty: UInt16       = 0x1804 // Immediate CPU fan duty (0..200)
    public static let immFan1Duty: UInt16       = 0x1809 // Immediate GPU fan duty (0..200)
}

public enum ECMask {
    public static let apExist: UInt8            = 0x01
    public static let apActive: UInt8           = 0x80
    public static let fanBoostClamp: UInt8      = 0x40
    public static let superPerf: UInt8          = 0x10
    public static let universalFanCtrl: UInt8   = 0x40
    public static let fanIsolated: UInt8        = 0x80
    public static let fanTableLatch: UInt8      = 0x04

    public static let triggerWinLock: UInt8     = 0x01
    public static let triggerFanBoost: UInt8    = 0x04
    public static let triggerSilent: UInt8      = 0x08
    public static let triggerUsbCharge: UInt8   = 0x10
    public static let triggerPwmLatch: UInt8    = 0x20
    public static let triggerLogo: UInt8        = 0x40
    public static let triggerRainbow: UInt8     = 0x80

    public static let statusWinLock: UInt8      = 0x01
    public static let fnLockBit: UInt8          = 0x10
    public static let acRecoveryBit: UInt8      = 0x08
    public static let qKeyWhiteAcBit: UInt8     = 0x80
    public static let cameraCutoffBit: UInt8    = 0x08
    public static let qKeyWhiteCamBit: UInt8    = 0x40
    public static let touchpadBit: UInt8        = 0x08
    public static let batteryGateActive: UInt8  = 0x04
    public static let powerStatusDCJack: UInt8  = 0x01

    public static let batteryLongLife: UInt8    = 0x01 // 100%
    public static let batteryBalance: UInt8     = 0x11 // 80%
    public static let batteryStation: UInt8     = 0x21 // 60%

    public static let supportFanBoost: UInt8    = 0x80 // SupportByte1
    public static let supportLightbar: UInt8    = 0x40 // SupportByte1
    public static let supportWinLock: UInt8     = 0x20 // SupportByte1
    public static let supportBattLimit: UInt8   = 0x40 // SupportByte2
    public static let supportEcRgbKbd: UInt8    = 0x04 // SupportByte2
}

/// Uniwill / Tongfang WMI event codes delivered by \_SB.AMW0._WED(notifyId).
public enum UniwillWMIEvent {
    // 193 (0xC1) is emitted by the 2026 Arrow Lake / Project-ID 0x1A Q-Key; 176/192/201 are older models.
    public static let modeSwitchCodes: Set<UInt32>  = [176, 192, 193, 201] // Q-Key / Mode switch (legacy)
    public static let modernModeSwitchCodes: Set<UInt32> = [193]           // Project-ID 0x1A only
    public static let fanBoostCodes: Set<UInt32>    = [167, 67]       // Fn+1 Fan Boost
    public static let kbdBrightDown: UInt32         = 177             // Fn+F6
    public static let kbdBrightUp: UInt32           = 178             // Fn+F7
    public static let kbdBrightCycle: UInt32        = 185
    public static let kbdBrightEcho: UInt32         = 240
    public static let kbdBrightDirectRange          = UInt32(59)...UInt32(63)
    public static let cameraShutter: UInt32         = 207
    public static let airplaneCodes: Set<UInt32>    = [164, 26, 27, 14, 15]
}
