// Fallback power model for Intel Hackintoshes where IOReport has no "Energy Model"
// channels and the SMC has no PSTR/PDTR rails. Estimates CPU draw from aggregate CPU
// utilization against the EC's active PL1, and platform draw from CPU + panel + base.
// All values are marked approximate in the UI; real sensors always take precedence.
import Foundation
import Darwin
import ClearPowerCore

public enum IntelPowerEstimate {
    /// Fraction 0...1 of total logical-CPU time spent busy since the previous call.
    public static func cpuLoad() -> Double? {
        var numCPUs: natural_t = 0
        var count: mach_msg_type_number_t = 0
        var info: processor_info_array_t?
        let kr = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &numCPUs, &info, &count)
        guard kr == KERN_SUCCESS, let info = info, numCPUs > 0 else { return nil }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info),
                          vm_size_t(UInt(count)) * vm_size_t(MemoryLayout<integer_t>.size))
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

    /// Estimated CPU package draw from load and active PL1 (default 45 W without EC).
    public static func cpuWatts(load: Double? = nil, pl1: Double? = nil) -> Double? {
        guard let l = load ?? cpuLoad() else { return nil }
        let ceiling = max((pl1 ?? MechrevoEC.shared?.activePL1Watts() ?? 45) * 1.25, 8)
        let idle = 2.5
        return idle + (ceiling - idle) * pow(min(1, max(0, l)), 0.85)
    }

    /// Estimated panel emission when no calibration or hardware backlight sensor exists.
    public static func displayWatts(brightness: Double) -> Double {
        1.5 + 5.0 * min(1, max(0, brightness))
    }

    /// Estimated whole-machine draw (CPU + panel + platform baseline).
    public static func systemWatts(cpuW: Double, displayOn: Bool, brightness: Double) -> Double {
        cpuW + (displayOn ? displayWatts(brightness: brightness) : 0) + (PlatformBaseline.read() ?? 6.0)
    }
}
