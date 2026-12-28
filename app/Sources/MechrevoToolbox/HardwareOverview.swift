import SwiftUI
import Darwin
import MechrevoKit

/// Full-window hardware & system overview: live gauges (CPU/GPU temp, GPU utilization, CPU load,
/// memory, fan RPM/duty, cooler pump/fan duty), laptop subsystems (EC, fans, battery, keyboard
/// backlight, light bar), the external water cooler and a device inventory list.
struct HardwareOverviewWindow: View {
    @EnvironmentObject var model: ToolboxModel
    @State private var selectedTab: OverviewTab
    // Disk usage walks / and /Volumes with attributesOfFileSystem — cache it instead of
    // re-statting every mount on each 2 s model update.
    @State private var volumes: [DiskVolume] = []
    @State private var volumesLoadedAt = Date.distantPast
    // CPU frequency is a static sysctl; resolve once.
    @State private var cpuFrequency: Double?

    init() {
        // Optional QA hook: `defaults write local.mechrevo.Toolbox qaOverviewTab cooler`.
        if let raw = UserDefaults.standard.string(forKey: "qaOverviewTab"),
           let tab = OverviewTab(rawValue: raw) {
            _selectedTab = State(initialValue: tab)
        } else {
            _selectedTab = State(initialValue: .live)
        }
    }

    enum OverviewTab: String, CaseIterable, Identifiable {
        case live, laptop, cooler, inventory
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .live:      return "Live"
            case .laptop:    return "Laptop"
            case .cooler:    return "Water Cooler"
            case .inventory: return "Inventory"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            Picker("", selection: $selectedTab) {
                ForEach(OverviewTab.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch selectedTab {
                    case .live:      liveSection
                    case .laptop:    laptopSection
                    case .cooler:    coolerSection
                    case .inventory: inventorySection
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
        }
        .frame(width: 640, height: 600)
        .panelSurface()
        .onAppear {
            AppDelegate.closeMenuBarPanel()
            model.setDetailedPolling(true)
            loadStaticInfoIfNeeded(force: true)
        }
        .onDisappear {
            model.setDetailedPolling(false)
        }
        .onChange(of: selectedTab) { _ in
            // Disk usage is only shown on the Live tab; refresh it when the user comes back.
            if selectedTab == .live { loadStaticInfoIfNeeded(force: true) }
        }
    }

    private func loadStaticInfoIfNeeded(force: Bool) {
        if cpuFrequency == nil { cpuFrequency = Self.cpuFrequencyGHz() }
        if force || Date().timeIntervalSince(volumesLoadedAt) >= 10 {
            volumes = Self.diskVolumes()
            volumesLoadedAt = Date()
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "cpu.fill")
                .font(.title2)
                .foregroundStyle(.teal)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.machine.model)
                    .font(.headline)
                HStack(spacing: 6) {
                    Text(model.machine.cpuBrand ?? L("Unknown CPU"))
                        .lineLimit(1)
                    if let oc = model.machine.opencoreVersion {
                        Text(verbatim: "· OpenCore \(oc)")
                    }
                    if let up = model.telemetry.uptimeSeconds {
                        Text(verbatim: "· \(L("Uptime")) \(Self.formatUptime(up))")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Label(model.driverConnected ? L("Driver Online") : L("Driver Offline"),
                      systemImage: model.driverConnected ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(model.driverConnected ? .green : .orange)
                Text(verbatim: "EC \(model.capabilities.projectID == 0 ? "—" : String(format: "0x%02X", model.capabilities.projectID)) · \(model.capabilities.driverVersion)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .panelHeaderMaterial()
    }

    // MARK: - Live

    private var liveSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 12)], spacing: 12) {
                telemetryGauge(title: L("CPU Temperature"),
                               value: model.state.sensors.cpuTempC.map { "\($0)°C" } ?? "—",
                               fraction: model.state.sensors.cpuTempC.map { min(1, Double($0) / 100) } ?? 0,
                               color: tempColor(model.state.sensors.cpuTempC))
                telemetryGauge(title: L("GPU Temperature"),
                               value: (model.state.sensors.gpuTempC ?? 0) > 0 ? "\(model.state.sensors.gpuTempC!)°C" : L("Idle / Off"),
                               fraction: ((model.state.sensors.gpuTempC ?? 0) > 0)
                                 ? min(1, Double(model.state.sensors.gpuTempC ?? 0) / 100) : 0,
                               color: .teal)
                telemetryGauge(title: L("GPU Utilization"),
                               value: model.telemetry.gpuUtilizationPercent.map { "\($0)%" } ?? "—",
                               fraction: Double(model.telemetry.gpuUtilizationPercent ?? 0) / 100,
                               color: .purple)
                telemetryGauge(title: L("CPU Load"),
                               value: model.telemetry.cpuUsagePercent.map { "\($0)%" } ?? "—",
                               fraction: Double(model.telemetry.cpuUsagePercent ?? 0) / 100,
                               color: .orange)
                telemetryGauge(title: L("CPU Frequency"),
                               value: cpuFrequency.map { String(format: "%.2f GHz", $0) } ?? "—",
                               fraction: min(1, (cpuFrequency ?? 0) / 5.0),
                               color: .indigo)
                telemetryGauge(title: "RAM",
                               value: model.telemetry.memoryPercent.map { "\($0)%" } ?? "—",
                               detail: (model.telemetry.memoryUsedGB != nil && model.telemetry.memoryTotalGB != nil)
                                 ? String(format: "%.1f / %.0f GB", model.telemetry.memoryUsedGB!, model.telemetry.memoryTotalGB!)
                                 : nil,
                               fraction: Double(model.telemetry.memoryPercent ?? 0) / 100,
                               color: .blue)
                telemetryGauge(title: "ROM",
                               value: model.telemetry.storagePercent.map { "\($0)%" } ?? "—",
                               detail: (model.telemetry.storageUsedBytes != nil && model.telemetry.storageTotalBytes != nil)
                                 ? String(format: "%.0f / %.0f GB",
                                          Double(model.telemetry.storageUsedBytes!) / 1_000_000_000,
                                          Double(model.telemetry.storageTotalBytes!) / 1_000_000_000)
                                 : nil,
                               fraction: Double(model.telemetry.storagePercent ?? 0) / 100,
                               color: .teal)
                telemetryGauge(title: L("Battery"),
                               value: model.battery?.percent.map { "\($0)%" } ?? "—",
                               detail: model.battery?.isCharging == true ? L("Charging") : (model.battery?.externalConnected == true ? L("On AC") : L("On Battery")),
                               fraction: Double(model.battery?.percent ?? 0) / 100,
                               color: (model.battery?.percent ?? 100) <= 20 ? .red : .green)
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(L("Fans")).font(.headline)
                        Spacer()
                        Text(model.state.fanControlMode.title)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    fanRow(label: L("CPU Fan"),
                           rpm: model.state.sensors.cpuFanRPM,
                           duty: model.state.sensors.cpuFanDutyPercent,
                           tint: .teal)
                    fanRow(label: L("GPU Fan"),
                           rpm: model.state.sensors.gpuFanRPM,
                           duty: model.state.sensors.gpuFanDutyPercent,
                           tint: .blue)
                }
                .padding(6)
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text(L("Storage")).font(.headline)
                        Spacer()
                    }
                    ForEach(volumes) { v in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(v.name).font(.caption).lineLimit(1)
                                Spacer()
                                Text(String(format: "%.1f / %.0f GB", v.usedGB, v.totalGB))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.secondary.opacity(0.15))
                                    Capsule().fill(Color.purple)
                                        .frame(width: g.size.width * min(1, max(0, v.fraction)))
                                }
                            }
                            .frame(height: 5)
                        }
                    }
                }
                .padding(6)
            }
        }
    }

    /// `kern.cp_frequency` does not exist on Apple Silicon / recent x86 kernels; fall back to
    /// `hw.cpufrequency` and then `hw.cpufrequency_max`. All are Hz Int64.
    private static func cpuFrequencyGHz() -> Double? {
        for key in ["hw.cpufrequency", "hw.cpufrequency_max", "kern.cp_frequency"] {
            var freq: Int64 = 0
            var size = MemoryLayout<Int64>.size
            if sysctlbyname(key, &freq, &size, nil, 0) == 0, freq > 0 {
                return Double(freq) / 1_000_000_000.0
            }
        }
        return nil
    }

    private struct DiskVolume: Identifiable {
        let id = UUID()
        let name: String
        let usedGB: Double
        let totalGB: Double
        var fraction: Double { totalGB > 0 ? usedGB / totalGB : 0 }
    }

    private static func diskVolumes() -> [DiskVolume] {
        let fm = FileManager.default
        var urls = [URL(fileURLWithPath: "/")]
        if let vols = try? fm.contentsOfDirectory(at: URL(fileURLWithPath: "/Volumes"), includingPropertiesForKeys: nil) {
            urls.append(contentsOf: vols.filter { !$0.lastPathComponent.hasPrefix(".") })
        }
        return urls.compactMap { url in
            guard let attrs = try? fm.attributesOfFileSystem(forPath: url.path),
                  let total = attrs[.systemSize] as? NSNumber,
                  let free = attrs[.systemFreeSize] as? NSNumber,
                  total.doubleValue > 0 else { return nil }
            let totalGB = total.doubleValue / 1_000_000_000
            let freeGB = free.doubleValue / 1_000_000_000
            return DiskVolume(name: url.path == "/" ? L("System") : url.lastPathComponent,
                              usedGB: max(0, totalGB - freeGB), totalGB: totalGB)
        }
    }

    private func telemetryGauge(title: String, value: String, detail: String? = nil,
                                fraction: Double, color: Color) -> some View {
        VStack(spacing: 6) {
            RingGauge(fraction: fraction, tint: color, lineWidth: 7)
                .frame(width: 66, height: 66)
                .overlay {
                    Text(value)
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                        .padding(.horizontal, 4)
                }
            Text(title).font(.caption2).foregroundStyle(.secondary)
            if let detail {
                Text(detail).font(.caption2.monospacedDigit()).foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 108)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.04)))
    }

    private func fanRow(label: String, rpm: Int?, duty: Int?, tint: Color) -> some View {
        HStack(spacing: 10) {
            Text(label).font(.caption).frame(width: 64, alignment: .leading)
            ProgressView(value: Double(duty ?? 0), total: 100)
                .tint(tint)
            Text(rpm.map { $0 == 0 ? L("FanOff") : "\($0) \(L("rpm"))" } ?? "—")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 82, alignment: .trailing)
            Text(duty.map { "\($0)%" } ?? "—")
                .font(.caption.monospacedDigit().weight(.semibold))
                .frame(width: 40, alignment: .trailing)
        }
    }

    // MARK: - Laptop

    private var laptopSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    Text(L("System & Power")).font(.headline)
                    infoRow(L("Performance Mode"), "\(model.state.performanceMode.title)")
                    infoRow(L("Fan Control"), "\(model.state.fanControlMode.title) · \(model.state.fanBoost ? L("Max Boost") : L("Auto"))")
                    infoRow(L("AC Adapter"), acText)
                    infoRow(L("Charge Limit"), model.state.chargeLimitPercent < 100 ? "\(model.state.chargeLimitPercent)%" : L("Off"))
                    if let b = model.battery {
                        infoRow(L("Battery Health"), b.healthPercent.map { "\($0)% · \(L("Cycles")) \(b.cycleCount ?? 0)" } ?? "—")
                        infoRow(L("Battery Power"), batteryPowerText(b))
                        infoRow(L("Battery Temperature"), b.temperatureC.map { String(format: "%.1f °C", $0) } ?? "—")
                    }
                }
                .padding(6)
            }

            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    Text(L("Keyboard & Lighting")).font(.headline)
                    infoRow(L("Keyboard Backend"), model.capabilities.keyboardBackend.rawValue)
                    infoRow(L("Backlight Level"), model.capabilities.keyboardBackend == .ite8291HID
                            ? "\(model.kbdBrightness) / 50 (\(model.kbdLevel) / 4)"
                            : "\(model.state.kbdLevel) / 4")
                    infoRow(L("Lighting Effect"), kbdEffectText)
                    if let fw = model.kbdFirmware { infoRow(L("Keyboard Firmware"), fw) }
                    if model.capabilities.supportsLightBar {
                        infoRow(L("Light Bar"), lbText)
                        if let fw = model.lbFirmware { infoRow(L("Light Bar Firmware"), fw) }
                    }
                }
                .padding(6)
            }
        }
    }

    // MARK: - Cooler

    private var coolerSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(L("Water Cooler")).font(.headline)
                        Spacer()
                        Label(model.coolerState.isReady ? L("Connected") : model.coolerState.summary,
                              systemImage: model.coolerState.isReady ? "checkmark.circle.fill" : "circle.dashed")
                            .font(.caption)
                            .foregroundStyle(model.coolerState.isReady ? .green : .secondary)
                    }
                    infoRow(L("Device"), model.coolerName ?? "—")
                    infoRow(L("Firmware"), model.coolerFirmware ?? "—")
                    infoRow(L("Flow Meter"), model.coolerFlowFaultConfirmed
                            ? L("Flow Fault")
                            : (model.coolerMeterOK == true ? L("Flow OK") : L("Checking flow…")))
                    Divider()
                    coolerDutyRow(label: L("Pump Speed"),
                                  isAuto: model.coolerPumpIsAuto,
                                  duty: model.coolerPumpEffectiveDuty,
                                  extra: model.coolerPumpIsAuto ? nil : model.coolerPumpGearVoltage,
                                  next: model.coolerNextAutoPumpStep,
                                  thresholdLabel: L("Auto switches to Max above 76 °C"),
                                  tint: .cyan)
                    coolerDutyRow(label: L("Fan Speed"),
                                  isAuto: model.coolerFanIsAuto,
                                  duty: model.coolerFanEffectiveDuty,
                                  extra: nil,
                                  next: model.coolerNextAutoFanStep,
                                  thresholdLabel: L("Auto steps 30 / 40 / 60 / 90% then 100% at 85 °C"),
                                  tint: .blue)
                    if model.coolerState.isReady {
                        infoRow(L("Lighting"), "\(model.coolerLightProfile.title) · \(model.coolerLightColor.hexString)")
                    }
                }
                .padding(6)
            }
        }
    }

    private func coolerDutyRow(label: String, isAuto: Bool, duty: Int, extra: String?,
                               next: (thresholdC: Int, duty: Int)?, thresholdLabel: String,
                               tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(label).font(.caption)
                if isAuto {
                    Text(L("Auto"))
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(tint.opacity(0.18)))
                        .foregroundStyle(tint)
                }
                Spacer()
                Text("\(duty)%").font(.body.monospacedDigit().weight(.semibold))
                if let extra { Text(extra).font(.caption).foregroundStyle(.secondary) }
            }
            ProgressView(value: Double(duty), total: 100).tint(tint)
            if isAuto {
                if let next {
                    Text(String(format: L("Next: %d °C → %d%%"), next.thresholdC, next.duty))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Text(L("At top gear"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Text(thresholdLabel)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    // MARK: - Inventory

    private var inventorySection: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("Hardware Inventory")).font(.headline)
                    inventoryRow(L("Machine"), model.machine.model)
                    inventoryRow(L("Board"), model.machine.board ?? "—")
                    inventoryRow(L("CPU"), model.machine.cpuBrand ?? "—")
                    inventoryRow(L("OpenCore"), model.machine.opencoreVersion ?? "—")
                }
                .padding(6)
            }
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("Firmware & Drivers")).font(.headline)
                    inventoryRow(L("EC Driver"), "\(model.capabilities.driverVersion) (\(model.capabilities.serviceClass))")
                    inventoryRow(L("Project ID"), String(format: "0x%02X (%d)", model.capabilities.projectID, model.capabilities.projectID))
                    inventoryRow(L("Universal Fan Control"), model.capabilities.supportsUniversalFanCtrl ? L("Yes") : L("No"))
                    inventoryRow(L("Keyboard HID"), model.capabilities.keyboardBackend.rawValue)
                    inventoryRow(L("Light Bar HID"), model.capabilities.supportsLightBar ? L("Present") : L("Absent"))
                    if let k = model.kbdFirmware { inventoryRow(L("Keyboard Firmware"), k) }
                    if let l = model.lbFirmware { inventoryRow(L("Light Bar Firmware"), l) }
                    inventoryRow(L("Water Cooler"), model.coolerState.isReady
                                 ? "\(model.coolerName ?? L("CoolingSystem")) · \(L("FW %@", model.coolerFirmware ?? "—"))"
                                 : model.coolerState.summary)
                }
                .padding(6)
            }
        }
    }

    // MARK: - Helpers

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value).font(.caption.monospacedDigit()).multilineTextAlignment(.trailing)
        }
    }

    private func inventoryRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title).font(.caption).foregroundStyle(.secondary).frame(width: 170, alignment: .leading)
            Text(value).font(.caption.monospacedDigit()).textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }

    private func tempColor(_ t: Int?) -> Color {
        guard let t else { return .secondary }
        if t >= 85 { return .red }
        if t >= 70 { return .orange }
        return .green
    }

    private var acText: String {
        guard let ac = model.state.sensors.acAdapterPlugged else { return "—" }
        return ac ? L("Plugged in") : L("Battery")
    }

    private func batteryPowerText(_ b: BatteryInfo) -> String {
        let watts: String
        if let w = b.watts {
            if b.isCharging == true { watts = String(format: "+%.1f W", w) }
            else if b.externalConnected == true { watts = String(format: "%.1f W", w) }
            else { watts = String(format: "%.1f W", w) }
        } else {
            watts = "—"
        }
        if let aw = b.adapterWatts { return "\(watts) · \(L("Adapter")) \(aw) W" }
        return watts
    }

    private var kbdEffectText: String {
        if model.capabilities.keyboardBackend == .ite8291HID {
            return "\(model.kbdIteMode.title) · \(model.kbdIteEffect.title)"
        }
        return "\(model.kbdEffect.title) \(model.state.kbdRainbow ? "· \(L("Rainbow"))" : "")"
    }

    private var lbText: String {
        guard model.capabilities.supportsLightBar else { return "—" }
        if !model.lbEnabled { return L("Off") }
        return "\(model.lbEffect.title) · \(model.lbBrightness)%"
    }

    private static func formatUptime(_ seconds: TimeInterval) -> String {
        let total = Int(seconds)
        let h = total / 3600
        let m = (total % 3600) / 60
        if h >= 24 {
            return String(format: "%dd %dh", h / 24, h % 24)
        }
        return String(format: "%dh %02dm", h, m)
    }
}

/// Circular ring gauge used by the overview window (macOS 13 compatible).
struct RingGauge: View {
    let fraction: Double
    let tint: Color
    var lineWidth: CGFloat = 7

    var body: some View {
        ZStack {
            Circle()
                .stroke(tint.opacity(0.16), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            Circle()
                .trim(from: 0, to: max(0.001, min(1, fraction)))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeInOut(duration: 0.3), value: fraction)
        }
        .padding(lineWidth / 2)
    }
}
