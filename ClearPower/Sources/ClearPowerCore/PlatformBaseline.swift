// Shared estimate of non-CPU, non-panel platform draw (dGPU, VRM, board, RAM,
// SSD, wireless), learned from real battery discharge measurements. On this
// Intel Hackintosh there is no PSYS / PSTR / PDTR whole-machine sensor on AC,
// so AC readings must reuse the platform cost measured while on battery.
import Foundation

public enum PlatformBaseline {
    private static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/ClearPower/platform_baseline.json")
    private static let lock = NSLock()

    private static func readUnlocked() -> (watts: Double, updated: TimeInterval)? {
        guard let data = try? Data(contentsOf: url),
              let d = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let w = (d["platform_w"] as? NSNumber)?.doubleValue,
              w >= 0, w <= 300,
              let t = (d["updated"] as? NSNumber)?.doubleValue else { return nil }
        // Stale calibration (> 2 days) should not be reused forever.
        guard Date().timeIntervalSince1970 - t < 172_800 else { return nil }
        return (w, t)
    }

    public static func read() -> Double? {
        lock.lock(); defer { lock.unlock() }
        return readUnlocked()?.watts
    }

    /// Call only when whole-machine draw is directly measured from the battery
    /// (discharging, negative `bat_w`). EMA-smoothed to ignore transient spikes.
    public static func record(dischargeW: Double, cpuW: Double, displayW: Double) {
        guard dischargeW > 5, cpuW >= 0, displayW >= 0 else { return }
        let measured = dischargeW - cpuW - displayW
        guard measured >= 0, measured <= 250 else { return }
        lock.lock(); defer { lock.unlock() }
        let prev = readUnlocked()
        let now = Date().timeIntervalSince1970
        if let p = prev, now - p.updated < 3 { return }
        let next: Double
        if let p = prev {
            next = 0.8 * p.watts + 0.2 * measured
        } else {
            next = measured
        }
        let dict: [String: Any] = ["platform_w": next, "updated": now]
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? JSONSerialization.data(withJSONObject: dict).write(to: url, options: .atomic)
    }
}
