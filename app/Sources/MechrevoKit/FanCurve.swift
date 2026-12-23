import Foundation

/// A single temperature → fan duty (%) control point in the user-editable curve.
public struct FanCurvePoint: Codable, Equatable, Identifiable, Sendable {
    public var temp: Int   // °C (30..100)
    public var duty: Int   // % (0..100)
    public var id: Int { temp }

    public init(temp: Int, duty: Int) {
        self.temp = temp
        self.duty = duty
    }
}

/// Complete 16-step Uniwill RamFan1p5 hardware fan table (0x0F00..0x0F5F).
public struct FanTableData: Equatable, Sendable {
    public var cpuUpT: [UInt8]    // 16 bytes -> 0x0F00..0x0F0F
    public var cpuDownT: [UInt8]  // 16 bytes -> 0x0F10..0x0F1F
    public var cpuDuty: [UInt8]   // 16 bytes -> 0x0F20..0x0F2F (0..200)
    public var gpuUpT: [UInt8]    // 16 bytes -> 0x0F30..0x0F3F
    public var gpuDownT: [UInt8]  // 16 bytes -> 0x0F40..0x0F4F
    public var gpuDuty: [UInt8]   // 16 bytes -> 0x0F50..0x0F5F (0..200)
    public var maxDuty: UInt8

    public init(cpuUpT: [UInt8], cpuDownT: [UInt8], cpuDuty: [UInt8],
                gpuUpT: [UInt8], gpuDownT: [UInt8], gpuDuty: [UInt8], maxDuty: UInt8) {
        self.cpuUpT = cpuUpT; self.cpuDownT = cpuDownT; self.cpuDuty = cpuDuty
        self.gpuUpT = gpuUpT; self.gpuDownT = gpuDownT; self.gpuDuty = gpuDuty
        self.maxDuty = maxDuty
    }

    /// Default quiet-yet-safe 8-point curve tailored for Intel 12th Gen H-series (i7-12650H) on macOS.
    public static let defaultQuietCurve: [FanCurvePoint] = [
        .init(temp: 35, duty: 0),
        .init(temp: 45, duty: 20),
        .init(temp: 55, duty: 30),
        .init(temp: 65, duty: 45),
        .init(temp: 75, duty: 60),
        .init(temp: 85, duty: 78),
        .init(temp: 90, duty: 90),
        .init(temp: 95, duty: 100),
    ]

    public static let defaultBalancedCurve: [FanCurvePoint] = [
        .init(temp: 35, duty: 0),
        .init(temp: 45, duty: 25),
        .init(temp: 55, duty: 38),
        .init(temp: 65, duty: 52),
        .init(temp: 75, duty: 68),
        .init(temp: 85, duty: 84),
        .init(temp: 90, duty: 94),
        .init(temp: 95, duty: 100),
    ]

    public static let defaultAggressiveCurve: [FanCurvePoint] = [
        .init(temp: 35, duty: 20),
        .init(temp: 45, duty: 35),
        .init(temp: 55, duty: 50),
        .init(temp: 65, duty: 65),
        .init(temp: 75, duty: 80),
        .init(temp: 85, duty: 92),
        .init(temp: 90, duty: 100),
        .init(temp: 95, duty: 100),
    ]

    /// Factory-equivalent OpenRevo RamFan1p5 tables for Office / Balanced / Turbo.
    public static let presetOffice = FanTableData(
        cpuUpT:   [0, 55, 57, 59, 61, 63, 65, 67, 69, 255, 255, 255, 255, 255, 255, 255],
        cpuDownT: [48, 58, 60, 62, 64, 66, 68, 70, 255, 255, 255, 255, 255, 255, 255, 255],
        cpuDuty:  [0, 60, 60, 60, 60, 70, 70, 90, 110, 110, 110, 110, 110, 110, 110, 110],
        gpuUpT:   [0, 55, 55, 57, 57, 59, 62, 64, 66, 255, 255, 255, 255, 255, 255, 255],
        gpuDownT: [48, 56, 58, 58, 60, 63, 65, 67, 255, 255, 255, 255, 255, 255, 255, 255],
        gpuDuty:  [0, 60, 60, 60, 60, 70, 70, 90, 110, 110, 110, 110, 110, 110, 110, 110],
        maxDuty:  110
    )

    public static let presetBalanced = FanTableData(
        cpuUpT:   [0, 55, 58, 61, 65, 69, 72, 75, 78, 81, 255, 255, 255, 255, 255, 255],
        cpuDownT: [48, 58, 61, 65, 69, 73, 76, 79, 82, 255, 255, 255, 255, 255, 255, 255],
        cpuDuty:  [0, 60, 70, 80, 100, 110, 120, 130, 150, 160, 160, 160, 160, 160, 160, 160],
        gpuUpT:   [0, 55, 58, 61, 65, 69, 72, 75, 78, 81, 255, 255, 255, 255, 255, 255],
        gpuDownT: [48, 58, 61, 65, 69, 73, 76, 79, 82, 255, 255, 255, 255, 255, 255, 255],
        gpuDuty:  [0, 60, 70, 80, 100, 110, 120, 130, 150, 160, 160, 160, 160, 160, 160, 160],
        maxDuty:  160
    )

    public static let presetTurbo = FanTableData(
        cpuUpT:   [0, 55, 58, 61, 65, 69, 72, 75, 78, 81, 84, 255, 255, 255, 255, 255],
        cpuDownT: [48, 58, 61, 65, 69, 73, 76, 79, 82, 85, 255, 255, 255, 255, 255, 255],
        cpuDuty:  [0, 60, 70, 80, 100, 110, 120, 130, 150, 160, 180, 180, 180, 180, 180, 180],
        gpuUpT:   [0, 55, 58, 61, 65, 69, 72, 75, 78, 81, 84, 255, 255, 255, 255, 255],
        gpuDownT: [48, 58, 61, 65, 69, 73, 76, 79, 82, 85, 255, 255, 255, 255, 255, 255],
        gpuDuty:  [0, 60, 70, 80, 100, 110, 120, 130, 150, 160, 180, 180, 180, 180, 180, 180],
        maxDuty:  180
    )

    /// Interpolates user CPU & GPU curves into a hardware-safe 16-step RamFan1p5 table.
    /// Enforces all OpenRevo/Uniwill firmware invariants:
    /// - Standardized 30..100°C linear ramp (5°C increments) with 8°C/5°C anti-hunting hysteresis
    /// - Strictly monotonic non-decreasing duty values (0..200)
    /// - Step 0 = 0x00 mandatory Zero-RPM standby slot (prevents EC fan FSM lockup)
    /// - Tail slots 13..15 & control register 0x0F5F synced >= 0xA0 (prevents EC watchdog panic)
    public static func buildCustom(cpuCurve: [FanCurvePoint], gpuCurve: [FanCurvePoint]) -> FanTableData {
        var upt = [UInt8](repeating: 0, count: 16)
        var downt = [UInt8](repeating: 0, count: 16)
        for i in 1..<16 {
            let t = UInt8(30 + (i - 1) * 5) // 30°C .. 100°C
            upt[i] = t
            let hyst: UInt8 = t <= 55 ? 8 : 5
            let rawDown = t > hyst ? (t - hyst) : 0
            downt[i] = max(rawDown, downt[i - 1])
        }

        func interpolate(_ points: [FanCurvePoint], fallback: [UInt8]) -> [UInt8] {
            let sorted = points.sorted { $0.temp < $1.temp }
            guard !sorted.isEmpty else { return fallback }
            var duty = [UInt8](repeating: 0, count: 16)

            for step in 0..<16 {
                let t = Int(upt[step])
                if t <= sorted[0].temp {
                    duty[step] = UInt8(min(200, max(0, sorted[0].duty * 2)))
                } else if t >= sorted[sorted.count - 1].temp {
                    duty[step] = UInt8(min(200, max(0, sorted[sorted.count - 1].duty * 2)))
                } else {
                    for i in 0..<(sorted.count - 1) {
                        let p1 = sorted[i], p2 = sorted[i + 1]
                        if t >= p1.temp && t <= p2.temp {
                            let span = Double(p2.temp - p1.temp)
                            let frac = span > 0 ? Double(t - p1.temp) / span : 0
                            let pct = Double(p1.duty) + frac * Double(p2.duty - p1.duty)
                            duty[step] = UInt8(min(200, max(0, Int((pct * 2.0).rounded()))))
                            break
                        }
                    }
                }
            }

            // Strict monotonic non-decreasing invariant
            var runningMax: UInt8 = 0
            for i in 0..<16 {
                if duty[i] < runningMax { duty[i] = runningMax } else { runningMax = duty[i] }
            }
            // Mandatory Step 0 standby threshold = 0x00
            duty[0] = 0
            return duty
        }

        let cpuDuty = interpolate(cpuCurve, fallback: presetTurbo.cpuDuty)
        var gpuDuty = interpolate(gpuCurve.isEmpty ? cpuCurve : gpuCurve, fallback: presetTurbo.gpuDuty)

        // Sync GPU tail steps 13..15 to max GPU duty (RamFan1p5 ground truth)
        let maxGpu = max(gpuDuty[12], gpuDuty[15])
        gpuDuty[13] = max(gpuDuty[13], maxGpu)
        gpuDuty[14] = max(gpuDuty[14], maxGpu)
        gpuDuty[15] = maxGpu

        let maxDuty = max(cpuDuty[15], max(gpuDuty[15], 160))
        return FanTableData(cpuUpT: upt, cpuDownT: downt, cpuDuty: cpuDuty,
                            gpuUpT: upt, gpuDownT: downt, gpuDuty: gpuDuty, maxDuty: maxDuty)
    }

    /// Builds a hardware-safe Manual Fixed Speed table (tuxedo-drivers Universal EC Fan Control).
    /// - Zone 0 (0..95°C): holds the user's fixed fan duty (0% -> 1 to avoid the 3-min 30% spinup quirk).
    /// - Zones 1..15 (96°C+): automatic hardware emergency fail-safe ramping straight to 100% (0xC8)
    ///   so the silicon is physically protected even if the app quits or the user sets 0% under load!
    public static func buildManualFixed(cpuPercent: Int, gpuPercent: Int) -> FanTableData {
        func percentToEC(_ pct: Int) -> UInt8 {
            let clamped = min(100, max(0, pct))
            if clamped == 0 { return 1 } // 0.5% stops fan without triggering 3-min 30% spin-up bug
            return UInt8(min(200, clamped * 2))
        }

        let cpuVal = percentToEC(cpuPercent)
        let gpuVal = percentToEC(gpuPercent)

        var cpuUp = [UInt8](repeating: 0, count: 16)
        var cpuDown = [UInt8](repeating: 0, count: 16)
        var cpuDuty = [UInt8](repeating: 0xC8, count: 16)
        var gpuUp = [UInt8](repeating: 0, count: 16)
        var gpuDown = [UInt8](repeating: 0, count: 16)
        var gpuDuty = [UInt8](repeating: 0xC8, count: 16)

        // Zone 0: 0..95°C controlled by fixed target duty
        cpuUp[0] = 95;   cpuDown[0] = 0;  cpuDuty[0] = cpuVal
        gpuUp[0] = 95;   gpuDown[0] = 0;  gpuDuty[0] = gpuVal

        // Zones 1..15: Hardware thermal emergency fail-safe (96°C..111°C -> 100% fan)
        for i in 1..<16 {
            let startT = UInt8(95 + i)
            let endT = UInt8(95 + i + 1)
            cpuUp[i] = endT;   cpuDown[i] = startT; cpuDuty[i] = 0xC8
            gpuUp[i] = endT;   gpuDown[i] = startT; gpuDuty[i] = 0xC8
        }

        return FanTableData(cpuUpT: cpuUp, cpuDownT: cpuDown, cpuDuty: cpuDuty,
                            gpuUpT: gpuUp, gpuDownT: gpuDown, gpuDuty: gpuDuty, maxDuty: 0xC8)
    }

    /// Serializes the table into EC batch write entries (96 bytes: 0x0F00..0x0F5F).
    /// Enforces `0x0F5F >= 0xA0` so the EC watchdog can never be tripped.
    public func toWriteEntries(isManualFixed: Bool = false) -> [ECWriteEntry] {
        var entries: [ECWriteEntry] = []
        entries.reserveCapacity(96)

        for i in 0..<16 { entries.append(ECWriteEntry(ECReg.ramFanCpuUpT + UInt16(i), cpuUpT[i])) }
        for i in 0..<16 { entries.append(ECWriteEntry(ECReg.ramFanCpuDownT + UInt16(i), cpuDownT[i])) }
        for i in 0..<16 {
            let d = (!isManualFixed && i == 0) ? 0 : min(200, cpuDuty[i])
            entries.append(ECWriteEntry(ECReg.ramFanCpuDuty + UInt16(i), d))
        }
        for i in 0..<16 { entries.append(ECWriteEntry(ECReg.ramFanGpuUpT + UInt16(i), gpuUpT[i])) }
        for i in 0..<16 { entries.append(ECWriteEntry(ECReg.ramFanGpuDownT + UInt16(i), gpuDownT[i])) }
        for i in 0..<13 {
            let d = (!isManualFixed && i == 0) ? 0 : min(200, gpuDuty[i])
            entries.append(ECWriteEntry(ECReg.ramFanGpuDuty + UInt16(i), d))
        }

        let maxGpu = min(200, gpuDuty[15])
        let ctrlVal: UInt8 = maxGpu > 0 ? max(maxGpu, 0xA0) : 0xA0
        entries.append(ECWriteEntry(ECReg.ramFanMaxThresh1, maxGpu))
        entries.append(ECWriteEntry(ECReg.ramFanMaxThresh2, maxGpu))
        entries.append(ECWriteEntry(ECReg.ramFanTableCtrl, ctrlVal))
        return entries
    }
}
