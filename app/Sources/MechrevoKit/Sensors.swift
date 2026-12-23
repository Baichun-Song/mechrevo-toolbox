import Foundation

/// Selects which EC register holds the low byte of the secondary (GPU) fan tachometer.
/// Tongfang BIOS variants disagree between 0x046B (GM6PX0X / OpenRevo default) and
/// 0x046D (GM6BG0Q / uniwill-acpi). `.auto` probes both pairs safely and picks the
/// consistent non-rollover reading.
public enum GpuFanLowByteMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto    = "auto"
    case reg046B = "0x046B"
    case reg046D = "0x046D"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .auto:    return L("Auto-detect")
        case .reg046B: return "0x046B (OpenRevo / GM6PX)"
        case .reg046D: return "0x046D (Uniwill / GM5/GM6BG)"
        }
    }
}

/// Live thermal and fan telemetry read from the Tongfang/Uniwill EC.
public struct Sensors: Equatable, Sendable {
    public var cpuTempC: Int?
    public var gpuTempC: Int?
    public var cpuFanRPM: Int?
    public var gpuFanRPM: Int?
    public var cpuFanDutyPercent: Int?
    public var gpuFanDutyPercent: Int?
    public var acAdapterPlugged: Bool?
    public var resolvedGpuLowByte: UInt16?

    public init(
        cpuTempC: Int? = nil,
        gpuTempC: Int? = nil,
        cpuFanRPM: Int? = nil,
        gpuFanRPM: Int? = nil,
        cpuFanDutyPercent: Int? = nil,
        gpuFanDutyPercent: Int? = nil,
        acAdapterPlugged: Bool? = nil,
        resolvedGpuLowByte: UInt16? = nil
    ) {
        self.cpuTempC = cpuTempC
        self.gpuTempC = gpuTempC
        self.cpuFanRPM = cpuFanRPM
        self.gpuFanRPM = gpuFanRPM
        self.cpuFanDutyPercent = cpuFanDutyPercent
        self.gpuFanDutyPercent = gpuFanDutyPercent
        self.acAdapterPlugged = acAdapterPlugged
        self.resolvedGpuLowByte = resolvedGpuLowByte
    }

    /// Reads a big-endian 16-bit fan RPM pair with rollover protection (re-reads high byte once
    /// if it changed mid-transaction). Filters out the Tongfang stopped-fan baseline (< 150 RPM)
    /// and impossible spikes (>= 8000 RPM).
    public static func readRPMWord(_ conn: ECConnection, highAddr: UInt16, lowAddr: UInt16) -> Int? {
        guard let hi1 = try? conn.readEC(highAddr),
              let lo1 = try? conn.readEC(lowAddr) else {
            return nil
        }
        var hi = hi1
        var lo = lo1
        if let hi2 = try? conn.readEC(highAddr), hi2 != hi1 {
            hi = hi2
            lo = (try? conn.readEC(lowAddr)) ?? lo1
        }
        let raw = (Int(hi) << 8) | Int(lo)
        if raw >= 8000 { return nil }
        return raw < 150 ? 0 : raw
    }

    /// Reads all live temperatures, dual fan RPMs, duty percentages, and AC adapter state.
    public static func read(
        from conn: ECConnection,
        caps: DriverCapabilities,
        gpuLowByteMode: GpuFanLowByteMode = .auto
    ) -> Sensors {
        var s = Sensors()

        // Batch-read temperatures, duty bytes, and AC status in one kernel round-trip.
        let batchAddrs: [UInt16] = [
            ECReg.cpuTemp,
            ECReg.gpuTemp,
            ECReg.mainFanDutyByte,
            ECReg.secondFanDutyByte,
            ECReg.powerStatus,
        ]
        if let vals = try? conn.batchReadEC(batchAddrs), vals.count == batchAddrs.count {
            let cpuT = Int(vals[0])
            if cpuT > 0 && cpuT < 125 { s.cpuTempC = cpuT }

            let gpuT = Int(vals[1])
            // On Hackintosh, the NVIDIA RTX 4060 dGPU is usually disabled, so 0x044F reads 0.
            s.gpuTempC = (gpuT > 0 && gpuT < 125) ? gpuT : 0

            let cpuDutyRaw = Int(vals[2])
            if cpuDutyRaw <= 200 { s.cpuFanDutyPercent = min(100, (cpuDutyRaw + 1) / 2) }

            let gpuDutyRaw = Int(vals[3])
            if gpuDutyRaw <= 200 { s.gpuFanDutyPercent = min(100, (gpuDutyRaw + 1) / 2) }

            let pwr = vals[4]
            if (pwr & ECMask.powerStatusDCJack) != 0 || (pwr & 0x3E) != 0 {
                s.acAdapterPlugged = true
            } else {
                // Models such as GM5AR0O (ProjectID 0x10) leave 0x07CC = 0x00; fall back to AppleSmartBattery.
                s.acAdapterPlugged = BatteryInfo.read()?.externalConnected ?? false
            }
        }

        // If WMI management is present, prefer immediate 0x1804 / 0x1809 duty readbacks when valid.
        if caps.contains(.wmiMgmt) {
            if let d0 = try? conn.readEC(ECReg.immFan0Duty), d0 <= 200 {
                s.cpuFanDutyPercent = min(100, (Int(d0) + 1) / 2)
            }
            if let d1 = try? conn.readEC(ECReg.immFan1Duty), d1 <= 200 {
                s.gpuFanDutyPercent = min(100, (Int(d1) + 1) / 2)
            }
        }

        // CPU Fan RPM: big-endian 0x0464 (hi) + 0x0465 (lo)
        s.cpuFanRPM = readRPMWord(conn, highAddr: ECReg.mainFanRPMHigh, lowAddr: ECReg.mainFanRPMLow)

        // GPU Fan RPM: high byte 0x046C, low byte 0x046B or 0x046D depending on BIOS variant.
        switch gpuLowByteMode {
        case .reg046B:
            s.gpuFanRPM = readRPMWord(conn, highAddr: ECReg.secondFanRPMHigh, lowAddr: ECReg.secondFanRPMLowA)
            s.resolvedGpuLowByte = ECReg.secondFanRPMLowA
        case .reg046D:
            s.gpuFanRPM = readRPMWord(conn, highAddr: ECReg.secondFanRPMHigh, lowAddr: ECReg.secondFanRPMLowB)
            s.resolvedGpuLowByte = ECReg.secondFanRPMLowB
        case .auto:
            let rpmB = readRPMWord(conn, highAddr: ECReg.secondFanRPMHigh, lowAddr: ECReg.secondFanRPMLowB)
            let rpmA = readRPMWord(conn, highAddr: ECReg.secondFanRPMHigh, lowAddr: ECReg.secondFanRPMLowA)
            // Standard Tongfang big-endian secondary fan pair is 0x046C / 0x046D (matching 0x0464 / 0x0465).
            // Only fall back to legacy 0x046B when 0x046D is unavailable or 0 while 0x046B reports non-zero.
            if let b = rpmB, b > 0 {
                s.gpuFanRPM = b; s.resolvedGpuLowByte = ECReg.secondFanRPMLowB
            } else if let a = rpmA, a > 0 {
                s.gpuFanRPM = a; s.resolvedGpuLowByte = ECReg.secondFanRPMLowA
            } else if let b = rpmB {
                s.gpuFanRPM = b; s.resolvedGpuLowByte = ECReg.secondFanRPMLowB
            } else if let a = rpmA {
                s.gpuFanRPM = a; s.resolvedGpuLowByte = ECReg.secondFanRPMLowA
            }
        }

        return s
    }
}
