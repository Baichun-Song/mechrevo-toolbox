import SwiftUI
import AppKit
import MechrevoKit

// MARK: - ClearPower-derived Battery & Power card, merged into the Toolbox panel.
extension ToolboxView {
    var powerCard: some View {
        PanelCard {
            PanelRow(title: "Charge Limit", symbol: "battery.75percent", color: .green) {
                HStack(spacing: 5) {
                    if model.state.batteryGateActive {
                        Text(L("Gate active"))
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.orange)
                    }
                    Text(batteryStatusText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            batteryBar

            HStack(spacing: 5) {
                ForEach([60, 80, 90, 100], id: \.self) { pct in
                    Button(pct >= 100 ? L("Full (100%)") : "\(pct)%") {
                        model.setBatteryChargeLimit(pct)
                    }
                    .buttonStyle(PanelPillButtonStyle(
                        active: model.state.chargeLimitPercent == pct,
                        tint: .green,
                        compact: true
                    ))
                    .disabled(!model.driverConnected || model.isBusyBatteryPulse)
                    .frame(maxWidth: .infinity)
                }
                Stepper(value: Binding(
                    get: { Double(model.state.chargeLimitPercent) },
                    set: { model.setBatteryChargeLimit(Int($0)) }
                ), in: 40...100, step: 5) {
                    Text("\(model.state.chargeLimitPercent)%").monospacedDigit().font(.caption2)
                }
                .labelsHidden()
                .frame(width: 78)
                .disabled(!model.driverConnected || model.isBusyBatteryPulse)
            }

            Toggle(isOn: $model.persistBatteryWithPulse) {
                Text(L("Persist in EC")).font(.caption2)
            }
            .toggleStyle(.checkbox)
            .disabled(!model.driverConnected)

            PanelDivider()

            // Battery health / energy / runtime
            VStack(spacing: 6) {
                statLine(L("Health"), value: healthText)
                statLine(L("Cycles"), value: model.battery?.cycleCount.map(String.init) ?? "—")
                statLine(L("Energy"), value: energyText)
                statLine(L("Battery power"), value: batteryPowerText)
                if let mins = model.telemetry.runtimeMinutes, mins > 1 {
                    statLine(batteryStatusText == L("Charging") ? L("Time to limit") : L("Runtime"),
                             value: formatMinutes(mins))
                }
            }

            PanelDivider()

            // Sankey power-flow visualisation (ClearPower)
            PanelSectionLabel(title: "Power Flow")
            PowerFlowView(model: sankey)
                .background(RoundedRectangle(cornerRadius: 12).fill(PanelInk(scheme: colorScheme)(0.05)))
                .onAppear {
                    sankey.reduceMotion = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
                    sankey.setActive(true)
                    refreshSankey()
                }
                .onDisappear { sankey.setActive(false) }
                .onReceive(model.$telemetry) { _ in refreshSankey() }
                .onReceive(model.$battery) { _ in refreshSankey() }

            PanelDivider()

            // RAPL live power + app power budget (ClearPower analytics)
            let lp = model.telemetry.livePower
            VStack(spacing: 6) {
                statLine(L("Whole machine"),
                         value: lp.wholeWatts.map { String(format: lp.source == .estimated ? "≈%.1f W" : "%.1f W", $0) } ?? "—")
                statLine(L("CPU package"), value: lp.packageWatts.map { String(format: "%.1f W", $0) } ?? "—")
            }

            // Per-app power (CPU share × package)
            if !model.telemetry.topApps.isEmpty {
                PanelDivider()
                PanelSectionLabel(title: "Top Apps")
                VStack(spacing: 4) {
                    ForEach(Array(model.telemetry.topApps.prefix(6).enumerated()), id: \.offset) { _, app in
                        HStack(spacing: 6) {
                            Text(app.name).font(.caption2).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(String(format: "%.1f W", app.watts))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func refreshSankey() {
        let b = model.battery
        let onAC = b?.externalConnected ?? true
        let snap = PowerFlowEstimator.snapshot(
            sysW: model.telemetry.livePower.wholeWatts,
            batW: b?.watts,
            cpuUsagePercent: model.telemetry.cpuUsagePercent,
            activePL1: PowerFlowEstimator.activePL1Watts(),
            onAC: onAC,
            packageWatts: model.telemetry.livePower.packageWatts,
            battery: b
        )
        sankey.update(snap)
    }

    private var batteryBar: some View {
        let pct = model.battery?.percent ?? 0
        let limit = model.state.chargeLimitPercent
        return VStack(spacing: 4) {
            HStack(spacing: 0) {
                Text("\(pct)%")
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .frame(maxWidth: .infinity, alignment: .center)
                Text("\(L("Charge Limit")) \(limit >= 100 ? L("Off") : "\(limit)%")")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(PanelInk(scheme: colorScheme)(0.10))
                    Capsule().fill(pct >= limit && limit < 100 ? Color.orange : Color.green)
                        .frame(width: w * Double(min(100, max(0, pct))) / 100.0)
                    if limit < 100 {
                        Rectangle()
                            .fill(Color.primary.opacity(0.75))
                            .frame(width: 1.5, height: 13)
                            .offset(x: w * Double(limit) / 100.0 - 0.75)
                    }
                }
            }
            .frame(height: 10)
        }
    }

    private var batteryStatusText: String {
        guard let b = model.battery else { return "—" }
        if b.isCharging == true { return L("Charging") }
        if b.externalConnected == true { return L("AC bypass") }
        return L("Discharging")
    }

    private var healthText: String {
        guard let b = model.battery, let h = b.healthPercent else { return "—" }
        return "\(h)% (\(b.maxCapacity ?? 0) / \(b.designCapacity ?? 0) mAh)"
    }

    private var energyText: String {
        guard let b = model.battery, let pct = b.percent, let maxCap = b.maxCapacity else { return "—" }
        let wh = Double(maxCap) * 15.44 / 1000.0
        return String(format: "%.1f / %.1f Wh", wh * Double(pct) / 100.0, wh)
    }

    private var batteryPowerText: String {
        guard let b = model.battery, let w = b.watts else { return "—" }
        if abs(w) < 0.05 && b.externalConnected == true { return String(format: "0.0 W (%@)", L("AC bypass")) }
        if w > 0.05 { return String(format: "+%.1f W", w) }
        return String(format: "%.1f W", w)
    }

    private func statLine(_ title: String, value: String) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(value).font(.caption2.monospacedDigit()).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func formatMinutes(_ mins: Double) -> String {
        let total = Int(mins.rounded())
        let h = total / 60, m = total % 60
        return h > 0 ? "\(h)h \(m)m" : "\(m)m"
    }
}

/// Dedicated Battery & Power window opened by ClearPower (lightweight entry app)
/// or via `--open-power`. Reuses the panel's power card for a single source of truth.
struct PowerWindow: View {
    @EnvironmentObject var model: ToolboxModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ToolboxView(powerOnly: true)
            .environmentObject(model)
            .frame(width: 368)
            .onAppear {
                AppDelegate.closeMenuBarPanel()
                // ToolboxView's onAppear sets activeTab to .power via the notification below.
                NotificationCenter.default.post(name: .openPowerTab, object: nil)
                model.setDetailedPolling(true)
                NSApp.activate(ignoringOtherApps: true)
            }
            .onDisappear { model.setDetailedPolling(false) }
    }
}
