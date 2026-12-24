import Foundation
import IOKit

/// Lightweight system telemetry for the Hardware Overview window: GPU utilization
/// (IOAccelerator PerformanceStatistics), memory pressure-free usage, CPU load and uptime.
public struct SystemTelemetry: Equatable, Sendable {
    public var gpuUtilizationPercent: Int?
    public var gpuMemoryUtilizationPercent: Int?
    public var memoryUsedBytes: UInt64?
    public var memoryTotalBytes: UInt64?
    public var cpuUsagePercent: Int?
    public var livePower: LivePower
    public var loadAverage: Double?
    public var uptimeSeconds: TimeInterval?

    public init(livePower: LivePower = LivePower()) {
        self.livePower = livePower
    }

    public var memoryPercent: Int? {
        guard let used = memoryUsedBytes, let total = memoryTotalBytes, total > 0 else { return nil }
        return min(100, Int((Double(used) / Double(total) * 100).rounded()))
    }

    public var memoryUsedGB: Double? {
        guard let used = memoryUsedBytes else { return nil }
        return Double(used) / 1_073_741_824.0
    }

    public var memoryTotalGB: Double? {
        guard let total = memoryTotalBytes else { return nil }
        return Double(total) / 1_073_741_824.0
    }
}

/// Stateful reader: keeps the previous CPU tick counters so CPU usage can be derived as a delta
/// between refreshes. Call from a single serial background queue.
public final class SystemTelemetryReader: @unchecked Sendable {
    private var prevTicks: (user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)?
    private let powerReader = IOReportPowerReader()

    public init() {}

    public func read(battery: BatteryInfo? = nil) -> SystemTelemetry {
        let sampled = powerReader.sample()
        var t = SystemTelemetry(livePower: LivePower.compose(
            packageWatts: sampled.packageWatts, coreWatts: sampled.coreWatts, battery: battery))
        // One IORegistry lookup per read; previously gpuStats() ran twice per tick.
        if let gpu = Self.gpuStats() {
            t.gpuUtilizationPercent = gpu.device
            t.gpuMemoryUtilizationPercent = gpu.memory
        }
        t.uptimeSeconds = ProcessInfo.processInfo.systemUptime
        t.loadAverage = Self.loadAverage()

        // CPU usage from host_cpu_load_info tick deltas.
        if let cur = Self.cpuTicks() {
            if let prev = prevTicks {
                let dUser = Double(cur.user &- prev.user)
                let dSystem = Double(cur.system &- prev.system)
                let dIdle = Double(cur.idle &- prev.idle)
                let dNice = Double(cur.nice &- prev.nice)
                let total = dUser + dSystem + dIdle + dNice
                if total > 0 {
                    t.cpuUsagePercent = min(100, max(0, Int(((dUser + dSystem + dNice) / total * 100).rounded())))
                }
            }
            prevTicks = cur
        }

        // Memory: active + wired + compressor, matching Activity Monitor's "Memory Used".
        if let stats = Self.vmStats() {
            let page = UInt64(vm_kernel_page_size)
            let active = UInt64(stats.active_count) * page
            let wired = UInt64(stats.wire_count) * page
            let compressed = UInt64(stats.compressor_page_count) * page
            t.memoryUsedBytes = active + wired + compressed
            t.memoryTotalBytes = ProcessInfo.processInfo.physicalMemory
        }
        return t
    }

    // MARK: - Low-level readers

    private static func cpuTicks() -> (user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)? {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) { ptr -> kern_return_t in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, intPtr, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        return (UInt64(info.cpu_ticks.0), UInt64(info.cpu_ticks.1),
                UInt64(info.cpu_ticks.2), UInt64(info.cpu_ticks.3))
    }

    private static func vmStats() -> vm_statistics64_data_t? {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &stats) { ptr -> kern_return_t in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        return stats
    }

    private static func loadAverage() -> Double? {
        var loads = [Double](repeating: 0, count: 3)
        guard getloadavg(&loads, 3) > 0 else { return nil }
        return loads[0]
    }

    private static func gpuStats() -> (device: Int, memory: Int)? {
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))
        guard svc != 0 else { return nil }
        defer { IOObjectRelease(svc) }
        guard let cf = IORegistryEntryCreateCFProperty(svc, "PerformanceStatistics" as CFString,
                                                       kCFAllocatorDefault, 0) else { return nil }
        guard let dict = cf.takeRetainedValue() as? [String: Any] else { return nil }
        let dev = (dict["Device Utilization %"] as? NSNumber)?.intValue
        let mem = (dict["GPU Memory Utilization %"] as? NSNumber)?.intValue
        guard dev != nil || mem != nil else { return nil }
        return (min(100, max(0, dev ?? 0)), min(100, max(0, mem ?? 0)))
    }
}
