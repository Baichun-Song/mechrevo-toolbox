// IOKit user client for MechrevoEC.kext (local_mechrevo_EC / local_mechrevo_WMI).
// Exposes the hardware charge-limit registers of Mechrevo / Tongfang (Uniwill)
// laptops running macOS via VirtualSMC. Register map mirrors MechrevoToolbox.
import Foundation
import IOKit

public enum MechrevoECError: Error, CustomStringConvertible {
    case driverNotLoaded
    case openFailed(kern_return_t)
    case readFailed(UInt16, kern_return_t)
    case writeFailed(UInt16, UInt8, kern_return_t)
    case unsupported(String)

    public var description: String {
        switch self {
        case .driverNotLoaded: return "MechrevoEC.kext not loaded"
        case .openFailed(let kr): return "MechrevoEC open failed (0x\(String(kr, radix: 16)))"
        case .readFailed(let a, let kr): return "EC read 0x\(String(a, radix: 16)) failed (\(kr))"
        case .writeFailed(let a, let v, let kr):
            return "EC write 0x\(String(a, radix: 16))=0x\(String(v, radix: 16)) failed (\(kr))"
        case .unsupported(let s): return "MechrevoEC: \(s)"
        }
    }
}

public final class MechrevoEC {
    // Registers (MechrevoToolbox ECRegisters.swift)
    private static let batteryProtMode: UInt16  = 0x07A6 // 0x01 LongLife, 0x11 Balance(80), 0x21 Station(60)
    private static let batteryLimitUp: UInt16   = 0x07B9 // upper cap %, 0 = unlimited, bit7 = active readback
    private static let batteryLimitDown: UInt16 = 0x07D0 // resume threshold % (upper - 5)
    private static let platformRealID: UInt16   = 0x07C3 // 0x04 pulse opens EC firmware persistence
    private static let gateStatus: UInt16       = 0x0742 // bit 2 = hardware limit gating active

    // Read-only telemetry / power-limit registers (ECRegisters.swift)
    private static let cpuTemp: UInt16          = 0x043E
    private static let gpuTemp: UInt16          = 0x044F
    private static let fanHigh: UInt16          = 0x0464
    private static let fanLow: UInt16           = 0x0465
    private static let customMode: UInt16       = 0x0706 // 65 = custom profile
    private static let fanBoostClamp: UInt16    = 0x0751 // bit 5 = turbo, 0xA0 = office
    private static let balancePL1: UInt16       = 0x0730
    private static let officePL1: UInt16        = 0x0734
    private static let turboPL1: UInt16         = 0x07A7
    private static let customPL1: UInt16        = 0x0783

    private static let touchpadBit: UInt8 = 0x08
    private static let longLife: UInt8    = 0x01
    private static let balance: UInt8     = 0x11
    private static let station: UInt8     = 0x21

    // UserClient selectors (MechrevoSafety.h)
    private static let selReadEC: UInt32  = 0
    private static let selWriteEC: UInt32 = 1

    private var connect: io_connect_t = 0
    public let serviceClass: String

    public static var available: Bool {
        for cls in ["local_mechrevo_EC", "local_mechrevo_WMI"] {
            let s = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(cls))
            if s != 0 { IOObjectRelease(s); return true }
        }
        return false
    }

    /// Returns nil when the EC kext is absent or lacks the battery-limit capability.
    public init?() {
        var service: io_service_t = 0
        var cls = "local_mechrevo_EC"
        service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(cls))
        if service == 0 {
            cls = "local_mechrevo_WMI"
            service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(cls))
        }
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        let kr = IOServiceOpen(service, mach_task_self_, 0, &connect)
        guard kr == KERN_SUCCESS else { return nil }
        serviceClass = cls
        // Gate on the actual charge-limit register being readable (supportByte2 bit 6
        // is not set on all firmware revisions that still implement the registers).
        guard (try? read(Self.batteryLimitUp)) != nil else {
            IOServiceClose(connect); connect = 0
            return nil
        }
    }

    deinit { if connect != 0 { IOServiceClose(connect) } }

    public func read(_ addr: UInt16) throws -> UInt8 {
        var input: [UInt64] = [UInt64(addr)]
        var output: UInt64 = 0
        var count: UInt32 = 1
        let kr = IOConnectCallScalarMethod(connect, Self.selReadEC, &input, 1, &output, &count)
        guard kr == KERN_SUCCESS else { throw MechrevoECError.readFailed(addr, kr) }
        return UInt8(truncatingIfNeeded: output)
    }

    public func write(_ addr: UInt16, _ value: UInt8) throws {
        var input: [UInt64] = [UInt64(addr), UInt64(value)]
        let kr = IOConnectCallScalarMethod(connect, Self.selWriteEC, &input, 2, nil, nil)
        guard kr == KERN_SUCCESS else { throw MechrevoECError.writeFailed(addr, value, kr) }
    }

    /// Current hardware cap in percent (100 = unlimited).
    public func currentLimit() -> Int? {
        guard let raw = try? read(Self.batteryLimitUp) else { return nil }
        let v = Int(raw & 0x7F)
        return (v == 0 || v >= 100) ? 100 : v
    }

    public var gateActive: Bool {
        ((try? read(Self.gateStatus)) ?? 0) & 0x04 != 0
    }

    public static let shared = MechrevoEC()

    public func cpuTempC() -> Double? {
        guard let v = try? read(Self.cpuTemp), v > 0, v < 130 else { return nil }
        return Double(v)
    }

    public func gpuTempC() -> Double? {
        guard let v = try? read(Self.gpuTemp), v > 0, v < 130 else { return nil }
        return Double(v)
    }

    public func cpuFanRPM() -> Int? {
        guard let hi = try? read(Self.fanHigh), let lo = try? read(Self.fanLow) else { return nil }
        let rpm = Int(hi) * 256 + Int(lo)
        return rpm > 0 ? rpm : nil
    }

    /// Active sustained CPU power limit (PL1) in watts from the EC, or nil if unknown.
    public func activePL1Watts() -> Double? {
        let custom = Int((try? read(Self.customMode)) ?? 0)
        let clamp = Int((try? read(Self.fanBoostClamp)) ?? 0)
        let addr: UInt16
        if custom == 65 { addr = Self.customPL1 }
        else if (clamp & 0xBF) == 0xA0 { addr = Self.balancePL1 }
        else if clamp & 0x10 != 0 { addr = Self.turboPL1 }
        else { addr = Self.officePL1 }
        guard let w = try? read(addr), w > 0, w <= 250 else { return nil }
        return Double(w)
    }

    /// Set the EC hardware charge cap (40..100). `persistWithPulse` holds 0x07C3=0x04
    /// for 2.5 s so EC firmware latches the value across reboots / OS switches.
    public func setChargeLimit(_ percent: Int, persistWithPulse: Bool = false) throws {
        let clamped = min(100, max(40, percent))
        let isOff = clamped >= 100
        let upper: UInt8 = isOff ? 0 : UInt8(clamped)
        let lower: UInt8 = isOff ? 0 : UInt8(max(35, clamped - 5))
        let curProt = try read(Self.batteryProtMode)
        let tpBit = curProt & Self.touchpadBit
        let protBase: UInt8 = isOff ? Self.longLife : (clamped <= 65 ? Self.station : Self.balance)

        var pulsed = false
        var orig07C3: UInt8 = 0
        if persistWithPulse && currentLimit() != clamped {
            orig07C3 = try read(Self.platformRealID)
            if orig07C3 != 0x04 && orig07C3 != 0x05 {
                try write(Self.platformRealID, 0x04)
                pulsed = true
            }
        }
        defer {
            if pulsed { _ = try? write(Self.platformRealID, orig07C3) }
        }

        try write(Self.batteryLimitUp, upper)
        try write(Self.batteryLimitDown, lower)
        try write(Self.batteryProtMode, protBase | tpBit)
        if pulsed {
            Thread.sleep(forTimeInterval: 2.5)
        }
    }
}
