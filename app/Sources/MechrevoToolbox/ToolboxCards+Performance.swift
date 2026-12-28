import SwiftUI
import AppKit
import MechrevoKit

// MARK: - Panel cards: performance mode / live sensors and fan control.
extension ToolboxView {
    // MARK: - Performance Mode & Live Sensors Card

    var performanceCard: some View {
        PanelCard {
            PanelRow(title: "Performance Mode", symbol: "gauge.with.dots.needle.67percent", color: .orange) {
                ModeLampIndicator(mode: model.state.performanceMode, enabled: model.driverConnected)
            }
            ModeButtonRow(
                items: PerformanceMode.allCases,
                selected: model.driverConnected ? model.state.performanceMode : nil,
                symbol: { $0.symbol },
                title: { $0.title },
                accent: { modeAccent($0) },
                minHeight: 40
            ) { mode in
                model.setPerformanceMode(mode, showFeedbackHUD: true)
            }
            .disabled(!model.driverConnected)

            if model.driverConnected {
                PanelDivider()
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        sensorTile(title: L("Temperature"), symbol: "thermometer.medium",
                                   lines: temperatureLines, color: .red, scheme: colorScheme)
                        sensorTile(title: L("Power"), symbol: "bolt.fill",
                                   lines: powerLines, color: .orange, scheme: colorScheme,
                                   helpText: powerSensorTooltip)
                        sensorTile(title: L("Fans"), symbol: "fan.fill",
                                   lines: fanLines, color: .teal, scheme: colorScheme)
                    }
                    HStack(spacing: 8) {
                        powerGaugeTile
                        utilizationGaugeTile
                    }
                }
            }
        }
    }

    // MARK: - Power & Utilization Visual Gauges

    private var powerGaugeTile: some View {
        // Follow the active performance tier: Custom shows 0x0783..0x0785, while
        // Office / Balanced / Turbo show their own factory preset registers.
        let limits = model.state.activePowerLimits
        let pl1 = limits.pl1
        let pl2 = limits.pl2
        let pl4 = limits.pl4
        let scale = max(140.0, Double(max(pl1, max(pl2, pl4))))
        let livePower = model.telemetry.livePower
        let live = livePower.wholeWatts
        // PL1 is a CPU package limit, so compare the RAPL package figure against it
        // (not the whole-machine estimate, which also includes the platform baseline).
        let packageLoad = livePower.packageWatts ?? live ?? 0
        let liveColor: Color = packageLoad > Double(max(pl1, 1)) ? .red : .green
        let liveText: String = live.map {
            String(format: livePower.source == .estimated ? "≈%.1fW" : "%.1fW", $0)
        } ?? "—"
        return VStack(spacing: 6) {
            VStack(spacing: 3) {
                HStack(spacing: 6) {
                    Image(systemName: "bolt.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.orange)
                        .frame(width: 14, alignment: .center)
                    Text(L("Power"))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .center)
                if let aw = model.battery?.adapterWatts {
                    Text("\(L("Adapter")) \(aw) W")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(PanelInk(scheme: colorScheme)(0.06)))
                }
            }
            meterRow(
                label: L("Live"),
                valueText: liveText,
                fraction: live.map { min(1, max(0, $0 / scale)) } ?? 0,
                color: liveColor
            )
            powerMeterRow(label: "PL1", watts: pl1, scale: scale, color: .orange)
            powerMeterRow(label: "PL2", watts: pl2, scale: scale, color: .yellow)
            powerMeterRow(label: "PL4", watts: pl4, scale: scale, color: .red)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .background(performanceTileBackground(scheme: colorScheme))
        .help(livePowerTooltip(livePower))
    }

    /// Explains how the Live row's whole-machine figure was obtained.
    private func livePowerTooltip(_ power: LivePower) -> String {
        let pkg = power.packageWatts.map { String(format: "%.1f W", $0) } ?? "—"
        switch power.source {
        case .battery:
            return "\(L("Whole-machine power")) · \(L("Measured from battery discharge")) · \(L("CPU package")) \(pkg)"
        case .estimated:
            let base = String(format: "%.1f W", LivePower.platformBaselineWatts)
            return "\(L("Whole-machine power")) ≈ \(L("CPU package")) \(pkg) + \(L("platform baseline")) \(base) · \(L("no PSYS channel on this platform"))"
        case .unavailable:
            return "\(L("Whole-machine power")): —"
        }
    }

    private var utilizationGaugeTile: some View {
        let cpu = model.telemetry.cpuUsagePercent
        let gpu = model.telemetry.gpuUtilizationPercent
        let mem = model.telemetry.memoryPercent
        return VStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "cpu")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.purple)
                    .frame(width: 14, alignment: .center)
                Text(L("Utilization"))
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            percentMeterRow(label: "CPU", percent: cpu, color: .orange)
            percentMeterRow(label: "GPU", percent: gpu, color: .purple)
            percentMeterRow(label: "RAM", percent: mem, color: .blue)
            percentMeterRow(label: "ROM", percent: model.telemetry.storagePercent, color: .teal)
            percentMeterRow(label: L("Battery"), percent: model.battery?.percent,
                            color: (model.battery?.percent ?? 100) <= 20 ? .red : .green)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .background(performanceTileBackground(scheme: colorScheme))
    }

    private func powerMeterRow(label: String, watts: Int, scale: Double, color: Color) -> some View {
        meterRow(
            label: label,
            valueText: watts > 0 ? "\(watts)W" : "—",
            fraction: watts > 0 ? min(1, Double(watts) / scale) : 0,
            color: color
        )
    }

    private func percentMeterRow(label: String, percent: Int?, color: Color) -> some View {
        meterRow(
            label: label,
            valueText: percent.map { "\($0)%" } ?? "—",
            fraction: percent.map { min(1, max(0, Double($0) / 100)) } ?? 0,
            color: color
        )
    }

    private func meterRow(label: String, valueText: String, fraction: Double, color: Color) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 38, alignment: .center)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(PanelInk(scheme: colorScheme)(0.08))
                    Capsule()
                        .fill(color.opacity(0.72))
                        .frame(width: max(0, geo.size.width * fraction))
                        .animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.82),
                                   value: fraction)
                }
                .clipShape(Capsule())
            }
            .frame(height: 6)
            Text(verbatim: valueText)
                .font(.caption2.monospacedDigit().weight(.medium))
                .foregroundStyle(.primary)
                .frame(width: 38, alignment: .center)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    var temperatureLines: [String] {
        var lines: [String] = []
        if let cpu = model.state.sensors.cpuTempC { lines.append("CPU \(cpu)°C") }
        if let gpu = model.state.sensors.gpuTempC, gpu > 0 { lines.append("GPU \(gpu)°C") }
        return lines.isEmpty ? ["—"] : lines
    }

    /// Only directly measured values. RAPL `PKG` is CPU package power;
    /// the NVIDIA dGPU has no verified power channel on macOS (PP1 = 0,
    /// no EC GPU-watt register), so GPU stays "—" instead of being derived.
    var powerLines: [String] {
        let pkg = model.telemetry.livePower.packageWatts
        let cpu = pkg.map { String(format: "CPU %.1fW", $0) } ?? "CPU —"
        return [cpu, "GPU —"]
    }

    var powerSensorTooltip: String {
        let pkg = model.telemetry.livePower.packageWatts.map { String(format: "%.1f W", $0) } ?? "—"
        return "CPU: RAPL PKG \(pkg) (measured). GPU: no verified power channel on macOS (RAPL PP1 = 0; EC has no GPU watt register) — not estimated."
    }

    var fanLines: [String] {
        let f1 = formatRpm(model.state.sensors.cpuFanRPM)
        let f2 = formatRpm(model.state.sensors.gpuFanRPM)
        var lines = ["CPU \(f1)", "GPU \(f2)"]
        if let d1 = model.state.sensors.cpuFanDutyPercent {
            lines.append("\(L("Fan Duty")) \(d1)%")
        }
        return lines
    }

    private func performanceTileBackground(scheme: ColorScheme) -> some View {
        let ink = PanelInk(scheme: scheme)
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return shape
            .fill(LinearGradient(
                colors: [ink(0.06), ink(0.032)],
                startPoint: .top, endPoint: .bottom
            ))
            .overlay(shape.strokeBorder(ink(0.10), lineWidth: 0.5))
    }

    func sensorTile(title: String, symbol: String, lines: [String], color: Color, scheme: ColorScheme,
                    helpText: String? = nil) -> some View {
        VStack(spacing: 5) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(color)
                    .frame(width: 14, alignment: .center)
                Text(title)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            ForEach(Array(lines.enumerated()), id: \.offset) { idx, line in
                let isFootnote = lines.count > 2 && idx == lines.count - 1
                Text(verbatim: line)
                    .font(isFootnote ? .caption2.monospacedDigit() : .footnote.monospacedDigit().weight(.medium))
                    .foregroundStyle(isFootnote ? .secondary : .primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(1)
                    .minimumScaleFactor(0.74)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .padding(.vertical, 8)
        .background(performanceTileBackground(scheme: scheme))
        .modifier(OptionalHelp(helpText))
    }
}

private struct OptionalHelp: ViewModifier {
    let text: String?
    init(_ text: String?) { self.text = text }
    func body(content: Content) -> some View {
        if let text { content.help(text) } else { content }
    }
}

extension ToolboxView {

    // MARK: - Fan Control Card

    var fanControlCard: some View {
        PanelCard {
            PanelRow(title: "Fan Control", symbol: "wind", color: .cyan) {
                Button {
                    openTuningWindow()
                } label: {
                    Label("Curve & TDP", systemImage: "slider.horizontal.3")
                }
                .buttonStyle(PanelPillButtonStyle())
            }

            ModeButtonRow(
                items: FanControlMode.allCases,
                selected: model.driverConnected ? model.state.fanControlMode : nil,
                symbol: { $0.symbol },
                title: { $0.title },
                accent: { fanAccent($0) },
                minHeight: 38
            ) { mode in
                model.setFanMode(mode)
            }
            .disabled(!model.driverConnected)

            if model.driverConnected && model.state.fanControlMode == .manual {
                PanelDivider()
                PanelFieldRow(title: "Manual Speed", valueWidth: 36) {
                    HStack(spacing: 8) {
                        Slider(
                            value: Binding(
                                get: { Double(model.manualCpuPercent) },
                                set: { v in
                                    let pct = Int(v.rounded())
                                    model.manualCpuPercent = pct
                                    if model.linkManualFans { model.manualGpuPercent = pct }
                                }
                            ),
                            in: 0...100,
                            step: 5
                        )
                        Button("Set") { model.applyManualFanSpeed() }
                            .buttonStyle(PanelPillButtonStyle(active: true, tint: .cyan))
                    }
                } value: {
                    Text("\(model.manualCpuPercent)%")
                        .font(.caption.monospacedDigit().weight(.semibold))
                }
            }
        }
    }
}
