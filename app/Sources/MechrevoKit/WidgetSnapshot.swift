import Foundation

/// Shared state snapshot written by MechrevoToolbox.app and read by MechrevoWidget.appex.
/// Kept completely self-contained (Foundation only) so the WidgetKit extension can compile
/// this single file without linking MechrevoKit or IOKit.
public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public var updatedAt: Date = .now
    public var performanceMode: String?    // "office", "balanced", "turbo", "custom"
    public var fanMode: String?            // "auto", "boost", "manual", "curve"
    public var fanBoost: Bool?
    public var chargeLimitPercent: Int?    // 40..100 (100 = unrestricted)
    public var cpuTempC: Int?
    public var gpuTempC: Int?
    public var cpuFanRPM: Int?
    public var gpuFanRPM: Int?
    public var cpuFanDutyPercent: Int?
    public var gpuFanDutyPercent: Int?

    public init() {}

    /// `~/Library/Application Support/MechrevoToolbox/widget.json`
    /// Uses `getpwuid` so the sandboxed WidgetKit extension resolves the real user home
    /// (allowed via `com.apple.security.temporary-exception.files.home-relative-path.read-only`).
    public static var url: URL {
        let home = getpwuid(getuid()).map { URL(fileURLWithPath: String(cString: $0.pointee.pw_dir)) }
            ?? FileManager.default.homeDirectoryForCurrentUser
        return home
            .appendingPathComponent("Library/Application Support/MechrevoToolbox", isDirectory: true)
            .appendingPathComponent("widget.json")
    }

    public func write() {
        let dir = Self.url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: Self.url, options: .atomic)
    }

    public static func read() -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }
}
