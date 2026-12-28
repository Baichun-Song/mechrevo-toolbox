import SwiftUI
import MechrevoKit

/// Dedicated tuning window for Manual Fan Speeds, 16-Step Hardware Fan Curves (RamFan1p5),
/// and Custom CPU Power / Thermal Limits (PL1 / PL2 / PL4 / Intel TCC).
struct FanControlWindow: View {
    @EnvironmentObject var model: ToolboxModel
    @State private var selectedTab: TuningTab = .manual

    enum TuningTab: String, CaseIterable, Identifiable {
        case manual, curve, power
        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .manual: return "Manual Fan"
            case .curve:  return "Fan Curve"
            case .power:  return "Power & TCC"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            telemetryBanner
            Divider()
            Picker("", selection: $selectedTab) {
                ForEach(TuningTab.allCases) { tab in
                    Text(tab.title).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch selectedTab {
                    case .manual: manualFanSection
                    case .curve:  fanCurveSection
                    case .power:  powerLimitsSection
                    }

                    if let msg = model.lastStatusMessage {
                        Label(msg, systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                    if let err = model.lastError {
                        Label(err, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
        }
        .frame(width: 560, height: 560)
        .panelSurface()
        .onAppear {
            AppDelegate.closeMenuBarPanel()
            model.refresh()
        }
    }

    // MARK: - Live Telemetry Header

    private var telemetryBanner: some View {
        HStack(spacing: 16) {
            telemetryBadge(
                title: "CPU",
                value: model.state.sensors.cpuTempC.map { "\($0)°C" } ?? "—",
                sub: formatFan(rpm: model.state.sensors.cpuFanRPM, duty: model.state.sensors.cpuFanDutyPercent),
                color: tempColor(model.state.sensors.cpuTempC)
            )
            telemetryBadge(
                title: "GPU",
                value: (model.state.sensors.gpuTempC ?? 0) > 0 ? "\(model.state.sensors.gpuTempC!)°C" : L("Idle / Off"),
                sub: formatFan(rpm: model.state.sensors.gpuFanRPM, duty: model.state.sensors.gpuFanDutyPercent),
                color: .teal
            )
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Label(model.state.performanceMode.title, systemImage: model.state.performanceMode.symbol)
                    .font(.subheadline.weight(.semibold))
                Text(model.state.fanControlMode.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .panelHeaderMaterial()
    }

    private func telemetryBadge(title: String, value: String, sub: String, color: Color) -> some View {
        HStack(spacing: 10) {
            Circle().fill(color.gradient).frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text(value).font(.headline.monospacedDigit())
                }
                Text(sub).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Tab 1: Manual Fan Speed

    private var manualFanSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Fan Mode").font(.headline)
                        Spacer()
                        Button("Restore Auto") { model.setFanAuto(showFeedbackHUD: true) }
                            .glassButtonStyle()
                        Button(model.state.fanBoost ? "Stop Boost" : "Max Boost") {
                            model.setFanBoost(!model.state.fanBoost, showFeedbackHUD: true)
                        }
                        .glassButtonStyle(prominent: model.state.fanBoost)
                    }

                    Divider()

                    Toggle("Link CPU & GPU fan speeds", isOn: $model.linkManualFans)
                        .onChange(of: model.linkManualFans) { linked in
                            if linked { model.manualGpuPercent = model.manualCpuPercent }
                        }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(model.linkManualFans ? "Dual Fan Target Speed" : "CPU Fan Target Speed")
                                .fontWeight(.medium)
                            Spacer()
                            Text("\(model.manualCpuPercent)%")
                                .font(.body.monospacedDigit().weight(.semibold))
                        }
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
                    }

                    if !model.linkManualFans {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("GPU Fan Target Speed").fontWeight(.medium)
                                Spacer()
                                Text("\(model.manualGpuPercent)%")
                                    .font(.body.monospacedDigit().weight(.semibold))
                            }
                            Slider(
                                value: Binding(
                                    get: { Double(model.manualGpuPercent) },
                                    set: { model.manualGpuPercent = Int($0.rounded()) }
                                ),
                                in: 0...100,
                                step: 5
                            )
                        }
                    }

                    HStack(spacing: 8) {
                        ForEach([0, 30, 50, 70, 100], id: \.self) { pct in
                            Button("\(pct)%") {
                                model.manualCpuPercent = pct
                                if model.linkManualFans { model.manualGpuPercent = pct }
                                model.applyManualFanSpeed()
                            }
                            .glassButtonStyle()
                        }
                        Spacer()
                        Button("Apply Manual Speed") { model.applyManualFanSpeed() }
                            .glassButtonStyle(prominent: true)
                            .disabled(!model.driverConnected)
                    }
                }
                .padding(6)
            }

            Label(
                "Hardware thermal fail-safe active: if CPU temperature reaches 96°C, the EC automatically overrides manual duty to 100% even if this app is closed.",
                systemImage: "shield.checkered"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    // MARK: - Tab 2: 16-Step RamFan1p5 Fan Curve

    private var fanCurveSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Temperature → Fan Duty Curve").font(.headline)
                        Spacer()
                        Button("Quiet") { model.loadCurvePreset("quiet") }.glassButtonStyle()
                        Button("Balanced") { model.loadCurvePreset("balanced") }.glassButtonStyle()
                        Button("Aggressive") { model.loadCurvePreset("aggressive") }.glassButtonStyle()
                    }

                    FanCurveChartView(points: $model.cpuCurve, liveTempC: model.state.sensors.cpuTempC)
                        .frame(height: 170)

                    // Compact 8-column sliders for exact per-point adjustment
                    HStack(alignment: .bottom, spacing: 8) {
                        ForEach(model.cpuCurve.indices, id: \.self) { idx in
                            VStack(spacing: 4) {
                                Text("\(model.cpuCurve[idx].duty)%")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Stepper(
                                    "",
                                    value: Binding(
                                        get: { model.cpuCurve[idx].duty },
                                        set: { newDuty in
                                            model.cpuCurve[idx].duty = min(100, max(0, newDuty))
                                            enforceMonotonic(&model.cpuCurve, changedIndex: idx)
                                        }
                                    ),
                                    in: 0...100,
                                    step: 5
                                )
                                .labelsHidden()
                                Text("\(model.cpuCurve[idx].temp)°")
                                    .font(.caption2.monospacedDigit().weight(.semibold))
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }

                    Divider()

                    Toggle(isOn: $model.linkCurveToCPU) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Link GPU fan curve to CPU temperature (Recommended for Hackintosh)")
                            Text("Since the NVIDIA RTX 4060 dGPU is disabled in macOS and reports 0°C, linking ensures both fans cool the shared heatpipes together.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    HStack {
                        Button("Restore Auto") { model.setFanAuto(showFeedbackHUD: true) }
                            .glassButtonStyle()
                        Spacer()
                        Button("Write Curve to EC") { model.applyFanCurve() }
                            .glassButtonStyle(prominent: true)
                            .disabled(!model.driverConnected)
                    }
                }
                .padding(6)
            }
        }
    }

    // MARK: - Tab 3: Custom CPU Power Limits & Intel TCC

    private var powerLimitsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Custom Mode CPU Power Limits (i7-12650H)").font(.headline)
                    Text("Writing custom limits automatically activates Custom performance mode (EC 0x0706 = 65) and enforces PL1 ≤ PL2 and PL4 ≥ PL2 + 20W to prevent VRM BD PROCHOT throttling.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    powerSlider(
                        label: "PL1 Sustained Power",
                        value: Binding(
                            get: { model.customProfile.pl1Watts },
                            set: { v in
                                model.customProfile.pl1Watts = v
                                model.customProfile = model.customProfile.validated()
                            }
                        ),
                        range: 15...115
                    )

                    powerSlider(
                        label: "PL2 Short-Term Burst",
                        value: Binding(
                            get: { model.customProfile.pl2Watts },
                            set: { v in
                                model.customProfile.pl2Watts = v
                                model.customProfile = model.customProfile.validated()
                            }
                        ),
                        range: 25...135
                    )

                    powerSlider(
                        label: "PL4 Peak Current Ceiling (≥ PL2 + 20W)",
                        value: Binding(
                            get: { model.customProfile.pl4Watts },
                            set: { v in
                                model.customProfile.pl4Watts = v
                                model.customProfile = model.customProfile.validated()
                            }
                        ),
                        range: 45...180
                    )

                    Divider()

                    Toggle("Enable Intel TCC Thermal Ceiling", isOn: $model.customProfile.tccEnabled)

                    if model.customProfile.tccEnabled {
                        HStack {
                            Text("Target Max CPU Temperature")
                            Spacer()
                            Text("\(model.customProfile.tccTargetC)°C")
                                .font(.body.monospacedDigit().weight(.semibold))
                                .foregroundStyle(model.customProfile.tccTargetC >= 95 ? .orange : .primary)
                        }
                        Slider(
                            value: Binding(
                                get: { Double(model.customProfile.tccTargetC) },
                                set: { model.customProfile.tccTargetC = Int($0.rounded()) }
                            ),
                            in: 75...100,
                            step: 1
                        )
                    }

                    HStack {
                        Button("Silent 35/50W") {
                            model.customProfile = CustomPowerProfile(pl1Watts: 35, pl2Watts: 50, pl4Watts: 90, tccEnabled: true, tccTargetC: 85)
                        }.glassButtonStyle()
                        Button("Balanced 55/75W") {
                            model.customProfile = CustomPowerProfile(pl1Watts: 55, pl2Watts: 75, pl4Watts: 115, tccEnabled: true, tccTargetC: 92)
                        }.glassButtonStyle()
                        Button("Full 80/105W") {
                            model.customProfile = CustomPowerProfile(pl1Watts: 80, pl2Watts: 105, pl4Watts: 135, tccEnabled: true, tccTargetC: 95)
                        }.glassButtonStyle()
                        Spacer()
                        Button("Apply Power Limits") { model.applyCustomPowerProfile() }
                            .glassButtonStyle(prominent: true)
                            .disabled(!model.driverConnected)
                    }
                }
                .padding(6)
            }
        }
    }

    private func powerSlider(label: LocalizedStringKey, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).fontWeight(.medium)
                Spacer()
                Text("\(value.wrappedValue) W").font(.body.monospacedDigit().weight(.semibold))
            }
            Slider(
                value: Binding(get: { Double(value.wrappedValue) }, set: { value.wrappedValue = Int($0.rounded()) }),
                in: Double(range.lowerBound)...Double(range.upperBound),
                step: 5
            )
        }
    }

    private func enforceMonotonic(_ pts: inout [FanCurvePoint], changedIndex: Int) {
        let target = pts[changedIndex].duty
        for i in 0..<changedIndex where pts[i].duty > target {
            pts[i].duty = target
        }
        for i in (changedIndex + 1)..<pts.count where pts[i].duty < target {
            pts[i].duty = target
        }
    }

    private func formatFan(rpm: Int?, duty: Int?) -> String {
        let rpmStr: String
        if let r = rpm {
            rpmStr = r == 0 ? L("FanOff") : "\(r) \(L("rpm"))"
        } else {
            rpmStr = "—"
        }
        if let d = duty {
            return "\(rpmStr) (\(d)%)"
        }
        return rpmStr
    }

    private func tempColor(_ t: Int?) -> Color {
        guard let t else { return .secondary }
        if t >= 85 { return .red }
        if t >= 70 { return .orange }
        return .green
    }
}

/// Interactive visual fan curve graph with live CPU temperature indicator line and draggable points.
struct FanCurveChartView: View {
    @Binding var points: [FanCurvePoint]
    let liveTempC: Int?

    private let minTemp: Double = 30
    private let maxTemp: Double = 100
    private let padL: CGFloat = 32
    private let padR: CGFloat = 12
    private let padT: CGFloat = 10
    private let padB: CGFloat = 22

    private func xFor(_ temp: Int, width w: CGFloat) -> CGFloat {
        padL + CGFloat((Double(temp) - minTemp) / (maxTemp - minTemp)) * w
    }

    private func yFor(_ duty: Int, height h: CGFloat) -> CGFloat {
        padT + (1.0 - CGFloat(duty) / 100.0) * h
    }

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width - padL - padR)
            let h = max(1, geo.size.height - padT - padB)

            ZStack(alignment: .topLeading) {
                // Horizontal grid lines (0%, 25%, 50%, 75%, 100%)
                ForEach([0, 25, 50, 75, 100], id: \.self) { pct in
                    let y = yFor(pct, height: h)
                    Path { p in
                        p.move(to: CGPoint(x: padL, y: y))
                        p.addLine(to: CGPoint(x: padL + w, y: y))
                    }
                    .stroke(Color.secondary.opacity(0.18), lineWidth: 0.75)

                    Text("\(pct)%")
                        .font(.system(size: 9).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .position(x: 14, y: y)
                }

                // Live CPU temperature marker
                if let live = liveTempC, live >= 30 && live <= 100 {
                    let lx = xFor(live, width: w)
                    Path { p in
                        p.move(to: CGPoint(x: lx, y: padT))
                        p.addLine(to: CGPoint(x: lx, y: padT + h))
                    }
                    .stroke(Color.orange.opacity(0.75), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                }

                // Area fill under curve
                Path { p in
                    guard let first = points.first else { return }
                    p.move(to: CGPoint(x: xFor(first.temp, width: w), y: padT + h))
                    for pt in points {
                        p.addLine(to: CGPoint(x: xFor(pt.temp, width: w), y: yFor(pt.duty, height: h)))
                    }
                    if let last = points.last {
                        p.addLine(to: CGPoint(x: xFor(last.temp, width: w), y: padT + h))
                    }
                    p.closeSubpath()
                }
                .fill(LinearGradient(colors: [Color.accentColor.opacity(0.28), Color.accentColor.opacity(0.03)],
                                     startPoint: .top, endPoint: .bottom))

                // Curve stroke
                Path { p in
                    guard let first = points.first else { return }
                    p.move(to: CGPoint(x: xFor(first.temp, width: w), y: yFor(first.duty, height: h)))
                    for pt in points.dropFirst() {
                        p.addLine(to: CGPoint(x: xFor(pt.temp, width: w), y: yFor(pt.duty, height: h)))
                    }
                }
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))

                // Draggable control dots
                ForEach(points.indices, id: \.self) { idx in
                    let pt = points[idx]
                    Circle()
                        .fill(Color.accentColor)
                        .overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
                        .frame(width: 12, height: 12)
                        .position(x: xFor(pt.temp, width: w), y: yFor(pt.duty, height: h))
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    let normY = 1.0 - Double((value.location.y - padT) / h)
                                    let snapped = Int((min(1, max(0, normY)) * 100.0 / 5.0).rounded()) * 5
                                    points[idx].duty = min(100, max(0, snapped))
                                    // Keep curve monotonic non-decreasing
                                    for i in 0..<idx where points[i].duty > points[idx].duty {
                                        points[i].duty = points[idx].duty
                                    }
                                    for i in (idx + 1)..<points.count where points[i].duty < points[idx].duty {
                                        points[i].duty = points[idx].duty
                                    }
                                }
                        )
                }

                // Bottom temperature labels
                ForEach([35, 50, 65, 80, 95], id: \.self) { t in
                    Text("\(t)°C")
                        .font(.system(size: 9).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .position(x: xFor(t, width: w), y: padT + h + 11)
                }
            }
        }
    }
}
