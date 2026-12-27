// ClearPower-derived power analytics, integrated into MechrevoKit:
// per-application CPU power budget, battery runtime / time-to-limit estimate.
import Foundation
import Darwin

public struct AppPowerEntry: Equatable, Sendable {
    public let name: String
    public let watts: Double
    public let cpuPercent: Double
    public init(name: String, watts: Double, cpuPercent: Double) {
        self.name = name; self.watts = watts; self.cpuPercent = cpuPercent
    }
}

/// Per-process CPU time deltas via libproc, aggregated by application name.
public final class AppPowerSource {
    private var last: [pid_t: (cpuNs: UInt64, name: String)] = [:]
    private var lastT: Double = 0
    public init() {}

    private static func name(for pid: pid_t) -> String {
        var buf = [CChar](repeating: 0, count: Int(4 * MAXPATHLEN))
        if proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 {
            let parts = String(cString: buf).split(separator: "/")
            if let app = parts.first(where: { $0.hasSuffix(".app") }) {
                return String(app.dropLast(4))
            }
            return String(parts.last ?? "?")
        }
        var nb = [CChar](repeating: 0, count: 64)
        if proc_name(pid, &nb, UInt32(nb.count)) > 0 { return String(cString: nb) }
        return "?"
    }

    /// Returns (name, cpu percent of one core). First call primes the baseline.
    public func usage(now: Double) -> [(String, Double)] {
        var pids = [pid_t](repeating: 0, count: 4096)
        let listed = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        let count = min(max(Int(listed), 0), pids.count)
        var cur: [pid_t: (cpuNs: UInt64, name: String)] = [:]
        var out: [(String, Double)] = []
        let dt = now - lastT
        for i in 0..<max(count, 0) {
            let pid = pids[i]
            if pid <= 0 { continue }
            var ri = rusage_info_v4()
            let ok = withUnsafeMutablePointer(to: &ri) { p -> Int32 in
                p.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
            }
            if ok != 0 { continue }
            let cpu = ri.ri_user_time + ri.ri_system_time
            let name = last[pid]?.name ?? Self.name(for: pid)
            cur[pid] = (cpu, name)
            if let prev = last[pid], dt > 0, cpu > prev.cpuNs {
                out.append((name, Double(cpu - prev.cpuNs) / (dt * 1e9) * 100))
            }
        }
        last = cur
        lastT = now
        return out
    }
}

/// Estimates each app's share of (CPU package power - idle floor), using a low
/// percentile idle floor over a rolling window so transient load cannot distort it.
public struct AppPowerBudget {
    private var next = 0.0
    private var floor: [(t: Double, w: Double)] = []
    private var top: [AppPowerEntry] = []
    public let interval: Double
    public let floorWindow: Double
    private static let floorPercentile = 20

    public init(intervalS: Double = 3, floorWindowS: Double = 600) {
        interval = intervalS; floorWindow = floorWindowS
    }

    public mutating func sample(now: Double, packageW: Double,
                                usage: () -> [(String, Double)]) -> [AppPowerEntry] {
        if now < next { return top }
        guard packageW >= 0, packageW.isFinite else { return top }
        floor.append((now, packageW))
        while let f = floor.first, now - f.t > floorWindow { floor.removeFirst() }
        guard !floor.isEmpty else { return top }
        let sorted = floor.map { $0.w }.sorted()
        let idle = sorted[min(sorted.count - 1, sorted.count * Self.floorPercentile / 100)]
        next = now + interval
        let budget = max(packageW - idle, 0)
        var agg: [String: (cpu: Double, pct: Double)] = [:]
        var total = 0.0
        for (name, c) in usage() where c > 0 {
            total += c
            let key = name.isEmpty ? "?" : name
            agg[key, default: (0, 0)].cpu += c
            agg[key, default: (0, 0)].pct += c
        }
        guard total > 0, budget > 0.1 else { top = []; return top }
        top = agg.sorted { $0.value.cpu > $1.value.cpu }.prefix(3).map {
            AppPowerEntry(name: $0.key, watts: budget * $0.value.cpu / total, cpuPercent: $0.value.pct)
        }
        return top
    }
}

/// Battery runtime / time-to-full estimate from energy deltas over the active phase.
public struct BatteryRuntimeEstimator {
    private static let windows = [600.0, 1800.0, 3600.0]
    private static let minBasisS = 60.0
    private static let capacity = 3700
    private enum Phase: Equatable { case dis, chg, idle }
    private var buf: [(t: Double, e: Double, phase: Phase)] = []

    public init() {}

    private static func phase(_ charging: Bool, _ external: Bool) -> Phase {
        charging ? .chg : (external ? .idle : .dis)
    }

    public mutating func add(t: Double, energyWh: Double, charging: Bool, external: Bool) {
        guard energyWh.isFinite, energyWh >= 0 else { buf.removeAll(); return }
        buf.append((t, energyWh, Self.phase(charging, external)))
        if buf.count > Self.capacity { buf.removeFirst(buf.count - Self.capacity) }
    }

    /// Returns estimated minutes remaining (discharging) or to full (charging), nil when unknown.
    public func estimate(energyNowWh: Double, targetWh: Double, fallbackW: Double) -> Double? {
        guard let last = buf.last, last.phase != .idle else { return nil }
        var oldest: (t: Double, e: Double)? = nil
        for s in buf.reversed() {
            if s.phase != last.phase || s.t < last.t - Self.windows.last! { break }
            oldest = (s.t, s.e)
        }
        guard let old = oldest else { return nil }
        let dt = last.t - old.t
        let de = old.e - energyNowWh
        guard dt >= Self.minBasisS, abs(de) > 1e-3 else { return nil }
        let avgW = de / dt * 3600.0
        switch last.phase {
        case .dis:
            let p = avgW > 0.3 ? avgW : fallbackW
            return p > 0.3 ? energyNowWh / p * 60.0 : nil
        case .chg:
            let p: Double = avgW < -0.3 ? Double(-avgW) : fallbackW
            return (p > 0.3 && targetWh > energyNowWh) ? (targetWh - energyNowWh) / p * 60.0 : nil
        case .idle:
            return nil
        }
    }
}
