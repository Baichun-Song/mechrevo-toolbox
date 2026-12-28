import SwiftUI
import AppKit
import MechrevoKit

struct SettingsView: View {
    @EnvironmentObject var model: ToolboxModel
    @AppStorage(PanelAppearance.key) private var appearanceRaw = PanelAppearance.auto.rawValue
    @AppStorage(PanelBackdropStyle.key) private var backdropRaw = PanelBackdropStyle.glass.rawValue
    @AppStorage("adaptAppearance") private var adaptAppearance = true
    @AppStorage("mbLayout") private var mbLayoutRaw = MenuBarLayoutStyle.stacked.rawValue
    @AppStorage("mbShowModeText") private var mbShowModeText = false
    @AppStorage("mbShowCPU") private var mbShowCPU = true
    @AppStorage("mbShowGPU") private var mbShowGPU = true
    @AppStorage("mbShowFans") private var mbShowFans = true
    @AppStorage("mbShowBattery") private var mbShowBattery = false
    @AppStorage("mbFanFormat") private var mbFanFormatRaw = MenuBarFanFormat.compact.rawValue
    @State private var customLimitSlider: Double = 80
    @State private var copiedDiag = false

    private var appearance: Binding<PanelAppearance> {
        Binding(
            get: { PanelAppearance(rawValue: appearanceRaw) ?? .auto },
            set: { appearanceRaw = $0.rawValue }
        )
    }

    private var backdropStyle: Binding<PanelBackdropStyle> {
        Binding(
            get: { PanelBackdropStyle(rawValue: backdropRaw) ?? .glass },
            set: { backdropRaw = $0.rawValue }
        )
    }

    private var layoutStyle: Binding<MenuBarLayoutStyle> {
        Binding(
            get: { MenuBarLayoutStyle(rawValue: mbLayoutRaw) ?? .stacked },
            set: { mbLayoutRaw = $0.rawValue }
        )
    }

    private var fanFormat: Binding<MenuBarFanFormat> {
        Binding(
            get: { MenuBarFanFormat(rawValue: mbFanFormatRaw) ?? .compact },
            set: { mbFanFormatRaw = $0.rawValue }
        )
    }

    private var backdropPickerGrid: some View {
        let columns = [GridItem(.flexible(), spacing: 8),
                       GridItem(.flexible(), spacing: 8),
                       GridItem(.flexible(), spacing: 8)]
        let selected = backdropStyle.wrappedValue
        return LazyVGrid(columns: columns, spacing: 8) {
            ForEach(PanelBackdropStyle.allCases) { item in
                let active = item == selected
                Button { backdropStyle.wrappedValue = item } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(item.swatch)
                            .frame(height: 26)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.25), lineWidth: 0.5)
                            )
                            .overlay(alignment: .topTrailing) {
                                if active {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.white)
                                        .shadow(radius: 2)
                                        .padding(3)
                                }
                            }
                        Text(item.title)
                            .font(.caption2.weight(active ? .semibold : .regular))
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                            .foregroundStyle(active ? .primary : .secondary)
                    }
                    .padding(5)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(active ? Color.red.opacity(0.10) : Color.primary.opacity(0.035))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(active ? Color.red.opacity(0.75) : Color.primary.opacity(0.10), lineWidth: active ? 1.2 : 0.5)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
    }

    var body: some View {
        TabView {
            generalTab
                .tabItem { Label("General", systemImage: "gearshape") }
            batteryTab
                .tabItem { Label("Battery", systemImage: "battery.75percent") }
            hardwareTab
                .tabItem { Label("Hardware", systemImage: "cpu") }
        }
        .frame(width: 520, height: 490)
        .onAppear {
            model.setDetailedPolling(true)
            customLimitSlider = Double(model.state.chargeLimitPercent)
        }
        .onDisappear {
            model.setDetailedPolling(false)
        }
        .onChange(of: model.state.chargeLimitPercent) { newVal in
            customLimitSlider = Double(newVal)
        }
    }

    // MARK: - General

    private var generalTab: some View {
        Form {
            Section {
                Toggle("Launch at login", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.launchAtLogin = $0 }
                ))
                Toggle("Show on-screen HUD for hardware hotkeys", isOn: $model.showHUD)
                Toggle("Restore performance mode, fan & Fn lock after sleep", isOn: $model.restoreAfterWake)
            }

            Section("Menu Bar Display") {
                Picker("Layout", selection: layoutStyle) {
                    ForEach(MenuBarLayoutStyle.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                Toggle("Show performance mode label", isOn: $mbShowModeText)
                Toggle("Show CPU temperature", isOn: $mbShowCPU)
                Toggle("Show GPU temperature", isOn: $mbShowGPU)
                Toggle("Show fan speed", isOn: $mbShowFans)
                Toggle("Show battery charge & limit", isOn: $mbShowBattery)
                if mbShowFans {
                    Picker("Fan speed format", selection: fanFormat) {
                        ForEach(MenuBarFanFormat.allCases) { fmt in
                            Text(fmt.title).tag(fmt)
                        }
                    }
                }
            }

            Section("Personalization") {
                backdropPickerGrid
                Toggle("Follow system dark mode", isOn: $adaptAppearance)
                Text("Adapts the panel automatically when macOS switches between Light and Dark, keeping the chosen backdrop texture readable.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("Panel appearance", selection: appearance) {
                    ForEach(PanelAppearance.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section("Fan Tachometer Compatibility") {
                Picker("GPU fan RPM low-byte register", selection: $model.gpuLowByteMode) {
                    ForEach(GpuFanLowByteMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                Text("Different Tongfang BIOS versions store the secondary fan's low byte at 0x046B or 0x046D. Keep on Auto-detect unless GPU RPM reads inaccurately.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Battery & Power

    private var batteryTab: some View {
        Form {
            Section("Hardware Charge Limit") {
                HStack(spacing: 8) {
                    chargePresetButton("Station (60%)", percent: 60)
                    chargePresetButton("Balanced (80%)", percent: 80)
                    chargePresetButton("Full (100%)", percent: 100)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Custom upper limit")
                        Spacer()
                        Text(Int(customLimitSlider) >= 100 ? L("Off (100%)") : "\(Int(customLimitSlider))%")
                            .monospacedDigit()
                            .fontWeight(.semibold)
                    }
                    HStack {
                        Slider(value: $customLimitSlider, in: 40...100, step: 5)
                        Button("Apply") {
                            model.setBatteryChargeLimit(Int(customLimitSlider))
                        }
                        .glassButtonStyle()
                        .disabled(!model.driverConnected)
                    }
                }

                Toggle(isOn: $model.persistBatteryWithPulse) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Persist limit in EC firmware (2.5 s pulse)")
                        Text("Briefly opens EC gate 0x07C3 so the charge cap survives reboots on Tongfang models that require it.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Charging & Power Switches") {
                Toggle("Always-on USB charging while off", isOn: Binding(
                    get: { model.state.usbAlwaysOn },
                    set: { model.setUsbAlwaysOn($0) }
                ))
                .disabled(!model.driverConnected)

                Toggle("Power on automatically when AC is connected", isOn: Binding(
                    get: { model.state.acAutoBoot },
                    set: { model.setAcAutoBoot($0) }
                ))
                .disabled(!model.driverConnected)
            }

            if let b = model.battery {
                Section("Battery Status (AppleSmartBattery)") {
                    LabeledContent("Charge", value: b.percent.map { "\($0)%" } ?? "—")
                    if let h = b.healthPercent {
                        LabeledContent("Health", value: "\(h)% (\(b.maxCapacity ?? 0) / \(b.designCapacity ?? 0) mAh)")
                    }
                    if let c = b.cycleCount {
                        LabeledContent("Cycle count", value: "\(c)")
                    }
                    if let w = b.watts {
                        LabeledContent("Battery power", value: formatBatteryPower(watts: w, battery: b))
                    }
                    if let t = b.temperatureC {
                        LabeledContent("Battery temperature", value: String(format: "%.1f °C", t))
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func formatBatteryPower(watts w: Double, battery b: BatteryInfo) -> String {
        if abs(w) < 0.05 && b.externalConnected == true {
            return String(format: "0.0 W (%@)", L("AC bypass"))
        } else if w > 0.05 {
            return String(format: "+%.1f W (%@)", w, L("Charging"))
        } else if w < -0.05 {
            return String(format: "%.1f W (%@)", w, L("Discharging"))
        }
        return String(format: "%.1f W", w)
    }

    private func chargePresetButton(_ title: LocalizedStringKey, percent: Int) -> some View {
        let active = model.state.chargeLimitPercent == percent
        return Button(title) {
            customLimitSlider = Double(percent)
            model.setBatteryChargeLimit(percent)
        }
        .glassButtonStyle(prominent: active)
        .disabled(!model.driverConnected)
    }

    // MARK: - Hardware & Diagnostics

    private var hardwareTab: some View {
        Form {
            Section("Hardware Switches") {
                Toggle("Fn Lock (media & shortcuts without Fn)", isOn: Binding(
                    get: { model.state.fnLock },
                    set: { model.setFnLock($0) }
                ))
                .disabled(!model.driverConnected)

                Toggle("Lock Windows / Command key", isOn: Binding(
                    get: { model.state.winKeyLocked },
                    set: { model.setWinKeyLock($0) }
                ))
                .disabled(!model.driverConnected)

                Toggle("Built-in Camera Power", isOn: Binding(
                    get: { model.state.cameraEnabled },
                    set: { model.setCameraEnabled($0) }
                ))
                .disabled(!model.driverConnected)
            }

            Section("Driver & System Info") {
                LabeledContent("Model", value: model.machine.model)
                if let cpu = model.machine.cpuBrand {
                    LabeledContent("Processor", value: cpu)
                }
                if let oc = model.machine.opencoreVersion {
                    LabeledContent("OpenCore", value: oc)
                }
                LabeledContent(
                    "MechrevoEC.kext",
                    value: model.driverConnected
                        ? "v\(model.capabilities.driverVersion) · \(model.capabilities.driverCaps.summary)"
                        : L("Not loaded")
                )
                if model.driverConnected {
                    LabeledContent(
                        "Uniwill Project ID",
                        value: String(format: "0x%02X (%d)", model.capabilities.projectID, model.capabilities.projectID)
                    )
                    LabeledContent("Keyboard Backlight", value: model.capabilities.keyboardBackend.rawValue)
                }

                HStack {
                    Button("Reconnect Driver") { model.connectAndStart() }
                        .glassButtonStyle()
                    Spacer()
                    Button(copiedDiag ? "Copied!" : "Copy Diagnostics") {
                        let report = model.buildDiagnosticsReport()
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(report, forType: .string)
                        copiedDiag = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copiedDiag = false }
                    }
                    .glassButtonStyle(prominent: copiedDiag)
                }
            }
        }
        .formStyle(.grouped)
    }
}
