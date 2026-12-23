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
                HStack(spacing: 8) {
                    sensorTile(title: L("Temperature"), symbol: "thermometer.medium",
                               lines: temperatureLines, color: .red, scheme: colorScheme)
                    sensorTile(title: L("Fans"), symbol: "fan.fill",
                               lines: fanLines, color: .teal, scheme: colorScheme)
                }
            }
        }
    }

    var temperatureLines: [String] {
        var lines: [String] = []
        if let cpu = model.state.sensors.cpuTempC { lines.append("CPU \(cpu)°C") }
        if let gpu = model.state.sensors.gpuTempC, gpu > 0 { lines.append("GPU \(gpu)°C") }
        return lines.isEmpty ? ["—"] : lines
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

    func sensorTile(title: String, symbol: String, lines: [String], color: Color, scheme: ColorScheme) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.caption2)
                    .foregroundStyle(color)
                Text(title).font(.caption2).foregroundStyle(.secondary)
            }
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(verbatim: line)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(PanelInk(scheme: scheme)(0.045))
        )
    }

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
