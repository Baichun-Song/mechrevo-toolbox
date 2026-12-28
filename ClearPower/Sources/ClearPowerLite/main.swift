// ClearPower Lite — menu-bar battery readout + entry point for MechrevoToolbox.
// Read-only: no privileged helper, no EC writes, no duplicate charge controller.
import SwiftUI
import AppKit
import IOKit

private struct BatterySnapshot {
    var percent: Int = 0
    var charging = false
    var onAC = false
    var chargeLimit = 100
    var gateActive = false
    var voltageMV = 0
    var amperageMA = 0
    var cycleCount = 0
    var maxCapacity = 0
    var designCapacity = 0
    var temperatureC = 0.0

    var watts: Double { Double(voltageMV) * Double(amperageMA) / 1_000_000.0 }
    var statusText: String {
        charging ? "充电中" : (onAC ? "电源直供" : "电池供电")
    }
    var energyWh: Double { Double(maxCapacity) * 15.44 / 1000.0 }
}

private final class BatteryReader: ObservableObject {
    @Published var snapshot = BatterySnapshot()
    private var ecConnect: io_connect_t = 0
    private var timer: Timer?

    init() {
        openEC()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    deinit {
        timer?.invalidate()
        if ecConnect != 0 { IOServiceClose(ecConnect) }
    }

    private func openEC() {
        for cls in ["local_mechrevo_EC", "local_mechrevo_WMI"] {
            let s = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(cls))
            guard s != 0 else { continue }
            defer { IOObjectRelease(s) }
            if IOServiceOpen(s, mach_task_self_, 0, &ecConnect) == KERN_SUCCESS { return }
        }
    }

    private func readEC(_ addr: UInt64) -> UInt8? {
        guard ecConnect != 0 else { return nil }
        var input: [UInt64] = [addr]
        var output: UInt64 = 0
        var count: UInt32 = 1
        guard IOConnectCallScalarMethod(ecConnect, 0, &input, 1, &output, &count) == KERN_SUCCESS else { return nil }
        return UInt8(truncatingIfNeeded: output)
    }

    func refresh() {
        var s = snapshot
        s.chargeLimit = 100
        s.gateActive = false
        if let up = readEC(0x07B9) {
            let v = Int(up & 0x7F)
            s.chargeLimit = (v == 0 || v >= 100) ? 100 : v
        }
        if let gate = readEC(0x0742) { s.gateActive = gate & 0x04 != 0 }

        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        if svc != 0 {
            defer { IOObjectRelease(svc) }
            var props: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(svc, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let p = props?.takeRetainedValue() as? [String: Any] {
                func num(_ k: String) -> Int? { (p[k] as? NSNumber)?.intValue }
                if let soc = num("StateOfCharge"), (0...100).contains(soc) { s.percent = soc }
                else if let now = num("AppleRawCurrentCapacity"), let maxCap = num("AppleRawMaxCapacity"), maxCap > 0 {
                    s.percent = min(100, max(0, Int((Double(now) * 100 / Double(maxCap)).rounded())))
                }
                s.charging = (p["IsCharging"] as? NSNumber)?.boolValue ?? false
                s.onAC = (p["ExternalConnected"] as? NSNumber)?.boolValue ?? false
                s.voltageMV = num("Voltage") ?? 0
                s.amperageMA = (p["InstantAmperage"] as? NSNumber).map { Int(Int32(truncatingIfNeeded: $0.int64Value)) } ?? 0
                s.cycleCount = num("CycleCount") ?? 0
                s.maxCapacity = num("AppleRawMaxCapacity") ?? 0
                s.designCapacity = num("DesignCapacity") ?? 0
                if let t = num("Temperature") { s.temperatureC = Double(t) / 100 }
            }
        }
        DispatchQueue.main.async { self.snapshot = s }
    }
}

private enum ToolboxLauncher {
    static let appURL = URL(fileURLWithPath: "/Applications/MechrevoToolbox.app")

    static func openPower() {
        launch(["--open-power"])
    }

    static func setLimit(_ percent: Int) {
        launch(["--set-limit=\(percent)"])
    }

    private static func launch(_ args: [String]) {
        // URL scheme works both when Toolbox is already running (launch args are
        // ignored for running apps) and when it needs a cold launch.
        if args.contains("--open-power") {
            if let url = URL(string: "mechrevotoolbox://power"), NSWorkspace.shared.open(url) {
                return
            }
        } else if let arg = args.first(where: { $0.hasPrefix("--set-limit=") }),
                  let pct = Int(arg.dropFirst("--set-limit=".count)),
                  let url = URL(string: "mechrevotoolbox://limit/\(pct)"),
                  NSWorkspace.shared.open(url) {
            return
        }
        guard FileManager.default.fileExists(atPath: appURL.path) else { return }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.arguments = args
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: appURL, configuration: cfg) { _, err in
            if let err { NSLog("ClearPower: toolbox launch failed: %@", err.localizedDescription) }
        }
    }
}

@main
struct ClearPowerLiteApp: App {
    @StateObject private var reader = BatteryReader()

    var body: some Scene {
        MenuBarExtra {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("ClearPower").font(.headline)
                    Spacer()
                    Text("工具箱入口").font(.caption2).foregroundStyle(.secondary)
                }
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("电量 \(reader.snapshot.percent)%").font(.title3.weight(.semibold))
                        Spacer()
                        Text(reader.snapshot.statusText).font(.caption).foregroundStyle(.secondary)
                    }
                    Text("充电上限 \(reader.snapshot.chargeLimit >= 100 ? "关闭 (100%)" : "\(reader.snapshot.chargeLimit)%")"
                         + (reader.snapshot.gateActive ? " · 硬件限流中" : ""))
                        .font(.caption)
                        .foregroundStyle(reader.snapshot.chargeLimit < 100 ? .green : .secondary)
                    if reader.snapshot.maxCapacity > 0 {
                        Text(String(format: "健康 %d%% · %.1f Wh · %d 次循环 · %.1f°C",
                                    reader.snapshot.designCapacity > 0
                                        ? Int((Double(reader.snapshot.maxCapacity) / Double(reader.snapshot.designCapacity) * 100).rounded())
                                        : 100,
                                    reader.snapshot.energyWh * Double(reader.snapshot.percent) / 100,
                                    reader.snapshot.cycleCount, reader.snapshot.temperatureC))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    Text(String(format: "电池功率 %+.1f W · %.3f V",
                                reader.snapshot.watts, reader.snapshot.voltageMV / 1000))
                        .font(.caption2).foregroundStyle(.secondary)
                }
                Divider()
                Button {
                    ToolboxLauncher.openPower()
                } label: {
                    Label("打开机械革命工具箱 · 电池与功耗", systemImage: "arrow.up.right.square")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                HStack(spacing: 6) {
                    Button("上限 80%") { ToolboxLauncher.setLimit(80) }
                    Button("上限 100%") { ToolboxLauncher.setLimit(100) }
                }
                .buttonStyle(.bordered)
                .font(.caption)
                HStack {
                    Spacer()
                    Button(role: .destructive) { NSApp.terminate(nil) } label: {
                        Label("退出 ClearPower", systemImage: "power")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(12)
            .frame(width: 280)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "bolt.horizontal")
                Text(reader.snapshot.chargeLimit < 100
                     ? "\(reader.snapshot.percent)%·\(reader.snapshot.chargeLimit)"
                     : "\(reader.snapshot.percent)%").monospacedDigit()
            }
        }
        .menuBarExtraStyle(.window)
    }
}
