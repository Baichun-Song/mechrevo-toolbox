import Foundation
import IOKit

/// Lightweight system telemetry for the Hardware Overview window: GPU utilization
/// (IOAccelerator PerformanceStatistics), memory pressure-free usage, CPU load and uptime.
public struct SystemTelemetry: Equatable, Sendable {
    public var gpuUtilizationPercent: Int?
    public var gpuMemoryUtilizationPercent: Int?
    public var memoryUsedBytes: UInt64?
    public var memoryTotalBytes: UInt64?
    /// Direct filesystem stats for the startup volume (ROM / storage usage), not derived.
    public var storageUsedBytes: UInt64?
    public var storageTotalBytes: UInt64?
    public var cpuUsagePercent: Int?
    public var livePower: LivePower
    public var topApps: [AppPowerEntry] = []
    /// Minutes remaining on battery, or minutes to the charge limit when charging.
    public var runtimeMinutes: Double?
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

    public var storagePercent: Int? {
        guard let used = storageUsedBytes, let total = storageTotalBytes, total > 0 else { return nil }
        return min(100, Int((Double(used) / Double(total) * 100).rounded()))
    }
}

/// Stateful reader: keeps the previous CPU tick counters so CPU usage can be derived as a delta
/// between refreshes. Call from a single serial background queue.
public final class SystemTelemetryReader: @unchecked Sendable {
    private var prevTicks: (user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)?
    private let powerReader = IOReportPowerReader()
    private let appPowerSource = AppPowerSource()
    private var appPowerBudget = AppPowerBudget()
    private var runtimeEstimator = BatteryRuntimeEstimator()
    /// Nominal 4-cell pack voltage for Wh conversion (6400 mAh x 15.44 V = 98.8 Wh).
    private static let nominalPackV = 15.44

    public init() {}

    public func read(battery: BatteryInfo? = nil, chargeLimitPercent: Int = 100) -> SystemTelemetry {
        let sampled = powerReader.sample()
        let panelW = PowerFlowEstimator.displayWatts(brightness: PowerFlowEstimator.displayBrightness())
        let power = LivePower.compose(
            packageWatts: sampled.packageWatts, coreWatts: sampled.coreWatts,
            battery: battery, displayWatts: panelW)
        if power.source == .battery, let totalW = power.wholeWatts, let pkg = sampled.packageWatts {
            PlatformBaseline.record(dischargeW: totalW, cpuW: pkg, displayW: panelW)
        }
        var t = SystemTelemetry(livePower: power)
        let now = ProcessInfo.processInfo.systemUptime
        t.topApps = appPowerBudget.sample(now: now, packageW: sampled.packageWatts ?? -1) {
            [weak appPowerSource] in appPowerSource?.usage(now: now) ?? []
        }
        if let b = battery, let pct = b.percent, let maxCap = b.maxCapacity {
            let energyWh = Double(maxCap) * Self.nominalPackV / 1000.0 * Double(pct) / 100.0
            let targetWh = Double(maxCap) * Self.nominalPackV / 1000.0
                * Double(min(100, max(40, chargeLimitPercent))) / 100.0
            runtimeEstimator.add(t: now, energyWh: energyWh,
                                 charging: b.isCharging == true,
                                 external: b.externalConnected ?? false)
            t.runtimeMinutes = runtimeEstimator.estimate(
                energyNowWh: energyWh, targetWh: max(targetWh, energyWh + 0.1),
                fallbackW: power.wholeWatts ?? 12.0)
        }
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

        // ROM / storage: direct filesystem attributes of the startup volume.
        if let attrs = try? FileManager.default.attributesOfFileSystem(forPath: "/"),
           let total = attrs[.systemSize] as? NSNumber,
           let free = attrs[.systemFreeSize] as? NSNumber,
           total.uint64Value > 0 {
            t.storageTotalBytes = total.uint64Value
            t.storageUsedBytes = total.uint64Value >= free.uint64Value
                ? total.uint64Value - free.uint64Value : 0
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
