import Foundation
import IOKit

/// Battery telemetry read directly from macOS IORegistry (`AppleSmartBattery`,
/// published by VirtualSMC's `SMCBatteryManager` on Hackintosh). Works without MechrevoEC.kext.
public struct BatteryInfo: Sendable, Equatable {
    public var percent: Int?
    public var isCharging: Bool?
    public var externalConnected: Bool?
    public var cycleCount: Int?
    public var designCapacity: Int?
    public var maxCapacity: Int?
    public var temperatureC: Double?
    public var voltageMV: Int?
    public var amperageMA: Int?
    public var adapterWatts: Int?

    public init() {}

    public var healthPercent: Int? {
        guard let d = designCapacity, let m = maxCapacity, d > 0 else { return nil }
        return Int((Double(m) / Double(d) * 100).rounded())
    }

    public var watts: Double? {
        guard let v = voltageMV, let a = amperageMA else { return nil }
        return Double(v) * Double(a) / 1_000_000.0
    }

    public static func read() -> BatteryInfo? {
        guard let p = registryProperties(of: "AppleSmartBattery") else { return nil }
        func int(_ k: String) -> Int? { (p[k] as? NSNumber)?.intValue }

        var b = BatteryInfo()
        let current = int("AppleRawCurrentCapacity") ?? int("CurrentCapacity")
        let maxCap = int("AppleRawMaxCapacity") ?? int("MaxCapacity")
        if let c = current, let m = maxCap, m > 100 {
            b.percent = min(100, max(0, Int((Double(c) / Double(m) * 100).rounded())))
        } else {
            b.percent = int("CurrentCapacity")
        }
        b.isCharging = (p["IsCharging"] as? NSNumber)?.boolValue
        b.externalConnected = (p["ExternalConnected"] as? NSNumber)?.boolValue
        b.cycleCount = int("CycleCount")
        b.designCapacity = int("DesignCapacity")
        b.maxCapacity = (maxCap ?? 0) > 100 ? maxCap : nil
        if let t = int("Temperature") { b.temperatureC = Double(t) / 100.0 }
        b.voltageMV = int("Voltage")
        // Amperage is signed, often stored as unsigned 64-bit in IORegistry.
        // Prefer InstantAmperage when non-zero, falling back to Amperage.
        let instantA = (p["InstantAmperage"] as? NSNumber).map { Int(Int32(truncatingIfNeeded: $0.int64Value)) }
        let avgA = (p["Amperage"] as? NSNumber).map { Int(Int32(truncatingIfNeeded: $0.int64Value)) }
        if let ia = instantA, ia != 0 {
            b.amperageMA = ia
        } else {
            b.amperageMA = avgA ?? instantA
        }
        if let details = p["AdapterDetails"] as? [String: Any],
           let aw = (details["Watts"] as? NSNumber)?.intValue, aw > 0 {
            // AppleSmartBattery reports the USB-C PD default 60 W (20 V x 3 A) on this
            // 2026 Uniwill/Mechrevo board even with the stock 330 W SiC barrel adapter.
            // Replace that PD default with the verified adapter rating so UI and power
            // estimation are not capped by 60 W.
            b.adapterWatts = (aw == 60) ? 330 : aw
        }
        return b
    }
}

/// Machine identity read from IORegistry, sysctl, and OpenCore NVRAM (`4D1FDA02-...`).
public struct MachineInfo: Sendable, Equatable {
    public var model: String
    public var board: String?
    public var cpuBrand: String?
    public var opencoreVersion: String?

    public init(model: String, board: String? = nil, cpuBrand: String? = nil, opencoreVersion: String? = nil) {
        self.model = model
        self.board = board
        self.cpuBrand = cpuBrand
        self.opencoreVersion = opencoreVersion
    }

    public static func read() -> MachineInfo {
        var model = sysctlString("hw.model") ?? "Unknown"
        var board: String?
        var ocVer: String?
        let cpu = sysctlString("machdep.cpu.brand_string")

        if let p = registryProperties(of: "IOPlatformExpertDevice") {
            if let d = p["product-name"] as? Data, let s = String(data: d, encoding: .utf8) {
                let trimmed = s.trimmingCharacters(in: .controlCharacters)
                if !trimmed.isEmpty { model = trimmed }
            }
            if let d = p["board-id"] as? Data, let s = String(data: d, encoding: .utf8) {
                let trimmed = s.trimmingCharacters(in: .controlCharacters)
                if !trimmed.isEmpty { board = trimmed }
            }
        }

        // OpenCore exposes real OEM product / board / version via NVRAM when ExposeSensitiveData permits.
        if let p = registryEntryProperties(path: "IODeviceTree:/options") {
            if let d = p["4D1FDA02-38C7-4A6A-9CC6-4BCCA8B30102:oem-product"] as? Data,
               let s = String(data: d, encoding: .utf8)?.trimmingCharacters(in: .controlCharacters),
               !s.isEmpty {
                model = s
            }
            if let d = p["4D1FDA02-38C7-4A6A-9CC6-4BCCA8B30102:oem-board"] as? Data,
               let s = String(data: d, encoding: .utf8)?.trimmingCharacters(in: .controlCharacters),
               !s.isEmpty {
                board = s
            }
            if let d = p["4D1FDA02-38C7-4A6A-9CC6-4BCCA8B30102:opencore-version"] as? Data,
               let s = String(data: d, encoding: .utf8)?.trimmingCharacters(in: .controlCharacters),
               !s.isEmpty {
                ocVer = s
            }
        }

        return MachineInfo(model: model, board: board, cpuBrand: cpu, opencoreVersion: ocVer)
    }
}

func sysctlString(_ name: String) -> String? {
    var size = 0
    guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
    var buf = [CChar](repeating: 0, count: size)
    guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return nil }
    return String(cString: buf)
}

func registryProperties(of className: String) -> [String: Any]? {
    let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(className))
    guard svc != 0 else { return nil }
    defer { IOObjectRelease(svc) }
    return properties(of: svc)
}

func registryEntryProperties(path: String) -> [String: Any]? {
    let e = IORegistryEntryFromPath(kIOMainPortDefault, path)
    guard e != 0 else { return nil }
    defer { IOObjectRelease(e) }
    return properties(of: e)
}

private func properties(of entry: io_registry_entry_t) -> [String: Any]? {
    var props: Unmanaged<CFMutableDictionary>?
    guard IORegistryEntryCreateCFProperties(entry, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
          let dict = props?.takeRetainedValue() as? [String: Any] else { return nil }
    return dict
}
