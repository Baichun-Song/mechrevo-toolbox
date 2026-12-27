// Power-flow snapshot builder for the Sankey visualisation. Uses measured battery /
// RAPL values when available and falls back to a load/PL1 CPU estimate on Intel
// Hackintoshes without IOReport Energy Model channels. All estimated values are
// flagged so the UI labels them with ≈.
import Foundation
import CoreGraphics
import Darwin

public enum PowerFlowEstimator {
    /// Fraction 0...1 of aggregate logical-CPU time spent busy since the previous call.
    public static func cpuLoad() -> Double? {
        var numCPUs: natural_t = 0
        var count: mach_msg_type_number_t = 0
        var info: processor_info_array_t?
        let kr = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &numCPUs, &info, &count)
        guard kr == KERN_SUCCESS, let info = info, numCPUs > 0 else { return nil }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info),
                          vm_size_t(count) * vm_size_t(MemoryLayout<integer_t>.size))
        }
        var busy = 0.0, total = 0.0
        for i in 0..<Int(numCPUs) {
            let b = i * Int(CPU_STATE_MAX)
            let u = Double(info[b + Int(CPU_STATE_USER)])
            let n = Double(info[b + Int(CPU_STATE_NICE)])
            let s = Double(info[b + Int(CPU_STATE_SYSTEM)])
            let idle = Double(info[b + Int(CPU_STATE_IDLE)])
            busy += u + n + s
            total += u + n + s + idle
        }
        guard total > 0 else { return nil }
        return min(1, max(0, busy / total))
    }

    /// Built-in panel brightness 0...1 via DisplayServices, nil when unavailable.
    public static func displayBrightness() -> Double? {
        typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>?) -> Int32
        guard let h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW),
              let sym = dlsym(h, "DisplayServicesGetBrightness") else { return nil }
        let get = unsafeBitCast(sym, to: GetBrightness.self)
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var n: UInt32 = 0
        guard CGGetOnlineDisplayList(16, &ids, &n) == CGError.success, n > 0 else { return nil }
        let display = ids.first { CGDisplayIsBuiltin($0) != 0 } ?? ids[0]
        var f: Float = 0
        guard get(display, &f) == 0 else { return nil }
        return min(1, max(0, Double(f)))
    }

    /// Panel emission: uses ClearPower's calibration table when present, otherwise
    /// falls back to a brightness-proportional estimate. Both apps share one table.
    public static func displayWatts(brightness: Double?) -> Double {
        let b = min(1, max(0, brightness ?? 0.5))
        if let pts = calibratedDisplayTable(), pts.count >= 2 {
            if b <= pts[0].0 { return pts[0].1 }
            if b >= pts[pts.count - 1].0 { return pts[pts.count - 1].1 }
            for i in 0..<(pts.count - 1) {
                let (x0, y0) = pts[i], (x1, y1) = pts[i + 1]
                if x0 <= b && b <= x1 {
                    return y0 + (y1 - y0) * (b - x0) / max(x1 - x0, 1e-6)
                }
            }
        }
        return 1.5 + 5.0 * b
    }

    private static func calibratedDisplayTable() -> [(Double, Double)]? {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/ClearPower/display_cal.json")
        guard let data = try? Data(contentsOf: url),
              let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = d["table"] as? [[Any]], rows.count >= 2,
              let maxRaw = (d["max_brightness"] as? NSNumber)?.doubleValue, maxRaw > 0 else { return nil }
        let pts = rows.compactMap { row -> (Double, Double)? in
            guard row.count == 2,
                  let r = (row[0] as? NSNumber)?.doubleValue,
                  let w = (row[1] as? NSNumber)?.doubleValue, w >= 0 else { return nil }
            return (min(1, max(0, r / maxRaw)), w)
        }.sorted { $0.0 < $1.0 }
        return pts.count >= 2 ? pts : nil
    }

    /// Active sustained CPU power limit (PL1) from the EC, matching ClearPower's register map.
    public static func activePL1Watts() -> Double? {
        guard let conn = try? ECConnection() else { return nil }
        let custom = Int((try? conn.readEC(ECReg.customMode)) ?? 0)
        let clamp = Int((try? conn.readEC(ECReg.fanBoostClamp)) ?? 0)
        let addr: UInt16
        if custom == 65 { addr = ECReg.customPL1 }
        else if (clamp & 0xBF) == 0xA0 { addr = ECReg.officePL1 }
        else if clamp & 0x10 != 0 { addr = ECReg.turboPL1 }
        else { addr = ECReg.balancePL1 }
        guard let w = try? conn.readEC(addr), w > 0, w <= 250 else { return nil }
        return Double(w)
    }

    public static func cpuWatts(load: Double? = nil, pl1: Double? = nil) -> Double? {
        guard let l = load ?? cpuLoad() else { return nil }
        let ceiling = max((pl1 ?? 45) * 1.25, 8)
        let idle = 2.5
        return idle + (ceiling - idle) * pow(min(1, max(0, l)), 0.85)
    }

    /// Builds the dictionary consumed by the Sankey model.
    /// `sysW` is measured whole-machine draw when available; `batW` uses the same
    /// sign convention as ClearPower (negative = discharging, positive = charging).
    public static func snapshot(
        sysW measuredSys: Double?,
        batW: Double?,
        cpuUsagePercent: Int?,
        activePL1: Double?,
        onAC: Bool,
        displayOn: Bool = true,
        packageWatts measuredPkg: Double? = nil,
        battery: BatteryInfo? = nil
    ) -> [String: Any] {
        let brightness = displayBrightness()
        let dispW = displayOn ? displayWatts(brightness: brightness) : 0.0
        let calTable = calibratedDisplayTable()
        let load = cpuUsagePercent.map { min(1.0, max(0.0, Double($0) / 100.0)) } ?? cpuLoad()
        // Real Intel RAPL PKG wins over the load/PL1 fallback; otherwise estimate.
        let cpuMeasured = measuredPkg != nil
        var cpuW = measuredPkg ?? (cpuWatts(load: load, pl1: activePL1) ?? 2.5)
        var sysW = measuredSys ?? (cpuW + dispW + LivePower.platformBaselineWatts)
        if sysW < 0 {
            sysW = cpuW + dispW + LivePower.platformBaselineWatts
        }
        // Physical bound: adapter input cannot exceed its negotiated PD cap,
        // and part of that cap goes into charging the battery.
        let batInfo = battery ?? BatteryInfo.read()
        var estimateCapped = false
        if onAC, let cap = batInfo?.adapterWatts, cap > 0, (batW ?? 0) >= 0 {
            let bound = max(cpuW + dispW, Double(cap) - max(batW ?? 0, 0))
            if sysW > bound + 0.01 { estimateCapped = true }
            sysW = min(sysW, bound)
        }
        if !cpuMeasured || (batW ?? 0) < -0.5 {
            // Battery-derived whole-machine draw is authoritative; never let the
            // CPU branch exceed the measured total minus the panel.
            cpuW = min(cpuW, max(0, sysW - dispW - 0.5))
        }
        let otherW = max(0, sysW - cpuW - dispW)
        let bat = batW ?? (onAC ? 0 : -sysW)
        let adapterW = onAC ? max(sysW - max(-bat, 0) + max(bat, 0), 0) : 0
        // Live battery readouts shown beside the diagram (same fields ClearPower emits).
        let batVolt = batInfo?.voltageMV.map { Double($0) / 1000.0 } ?? -1.0
        let batAmp = batInfo?.amperageMA.map { Double($0) / 1000.0 } ?? -1.0
        let status: String
        if let a = batInfo?.amperageMA, a < -50 { status = "Discharging" }
        else if batInfo?.isCharging == true || (batInfo?.amperageMA ?? 0) > 50 { status = "Charging" }
        else if batInfo?.externalConnected == true && (batInfo?.percent ?? 0) >= 100 { status = "Full" }
        else if batInfo?.externalConnected == true { status = "Not charging" }
        else { status = "Discharging" }
        return [
            "sys_w": sysW,
            "sys_source": (batW ?? 0) < -0.5 ? "battery" : "estimate",
            "cpu_w": cpuW,
            "cpu_source": cpuMeasured ? "rapl" : "estimate",
            "gpu_w": -1.0,
            "soc_w": -1.0,
            "mem_w": -1.0,
            "display_w": dispW,
            "display_source": calTable != nil ? "calibration" : "estimate",
            "display_measured": false,
            "display_on": displayOn,
            "other_w": otherW,
            "bat_w": bat,
            "adapter_w": adapterW,
            "adapter_input_source": onAC ? "balance-estimate" : "disconnected",
            "on_ac": onAC,
            "platform_w": onAC ? LivePower.platformBaselineWatts : -1.0,
            "estimate_capped": estimateCapped,
            "bat_v": batVolt,
            "bat_a": batAmp,
            "bat_pct": batInfo?.percent ?? -1,
            "bat_status": status,
            "adapter_max_w": onAC ? Double(batInfo?.adapterWatts ?? 0) : 0.0
        ]
    }
}
