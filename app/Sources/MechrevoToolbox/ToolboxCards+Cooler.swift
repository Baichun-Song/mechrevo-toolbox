import SwiftUI
import AppKit
import MechrevoKit

// MARK: - Panel card: external water cooler controls (Mechrevo Control Center "水冷" layout).
extension ToolboxView {
    // MARK: - External Water Cooler Card

    var coolerActiveOrBusy: Bool {
        model.coolerState.isReady || model.coolerState.isBusy
    }

    var coolerStatusText: String {
        switch model.coolerState {
        case .idle:            return L("Not connected")
        case .scanning:        return L("Scanning for water cooler…")
        case .connecting:      return L("Connecting…")
        case .handshaking:     return L("Handshaking…")
        case .notFound:        return L("Cooler not found — power it on with the blue LED blinking, then retry.")
        case .disconnected:    return L("Disconnected")
        case .bluetoothOff:    return L("Bluetooth is off")
        case .unauthorized:    return L("Bluetooth permission denied")
        case .failed(let msg): return msg
        case .ready:           return L("Connected")
        }
    }

    var coolerFirmwareVersion: String? {
        guard let raw = model.coolerFirmware else { return nil }
        let pattern = #"(\d+(?:\.\d+)+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.matches(in: raw, range: NSRange(raw.startIndex..., in: raw)).last,
              let range = Range(match.range(at: 1), in: raw) else { return nil }
        return "v" + String(raw[range])
    }

    var coolerDeviceFlowStatus: (text: String, color: Color) {
        if model.coolerFlowFaultConfirmed { return (L("Flow Fault"), .red) }
        if model.coolerMeterOK == true { return (L("Flow OK"), .green) }
        return (L("Checking flow…"), .secondary)
    }

    var coolerCard: some View {
        PanelCard {
            VStack(alignment: .leading, spacing: 8) {
                // Header: "水冷" + info badge + brand pump emblem
                HStack(spacing: 6) {
                    Text(L("Water Cooling"))
                        .font(.title2.weight(.bold))
                    Image(systemName: "info.circle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    CoolerBadgeIcon()
                        .frame(width: 34, height: 34)
                }

                // Monitor: two tiles (fan status / pump status)
                PanelSectionLabel(title: "Monitor")
                HStack(spacing: 8) {
                    CoolerMonitorTile(title: L("Fan Status")) {
                        HStack(spacing: 10) {
                            CoolerOctagonFanIcon()
                                .frame(width: 44, height: 44)
                            CoolerPercentRing(duty: model.coolerFanEffectiveDuty)
                        }
                    }
                    CoolerMonitorTile(title: L("Pump Status")) {
                        HStack(spacing: 6) {
                            CoolerOctagonTankIcon()
                                .frame(width: 44, height: 44)
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(model.coolerPumpProfile == .off ? Color.secondary : Color.green)
                                .animation(.easeInOut(duration: 0.25), value: model.coolerPumpProfile == .off)
                            CoolerPumpLaptopIcon()
                                .frame(width: 54, height: 28)
                        }
                    }
                }

                // Device rows
                PanelSectionLabel(title: "Device")
                VStack(spacing: 0) {
                    coolerDeviceRow("Device") {
                        Text(verbatim: model.coolerName ?? "CoolingSystem LCT22002")
                            .font(.caption2.weight(.medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        if let fw = coolerFirmwareVersion {
                            Text(verbatim: fw)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                    }
                    coolerDeviceRow("Status") {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(model.coolerState.isReady ? Color.green : Color.secondary)
                                .frame(width: 5, height: 5)
                                .shadow(color: model.coolerState.isReady ? Color.green.opacity(0.6) : .clear, radius: 3)
                                .animation(.easeInOut(duration: 0.25), value: model.coolerState.isReady)
                            Text(model.coolerState.isReady ? L("Connected") : coolerStatusText)
                                .font(.caption2)
                                .lineLimit(1)
                            let flow = coolerDeviceFlowStatus
                            Text(flow.text)
                                .font(.caption2)
                                .foregroundStyle(flow.color)
                        }
                        Spacer(minLength: 4)
                        HStack(spacing: 5) {
                            Button(L("Connect")) { model.coolerConnect() }
                                .buttonStyle(PanelPillButtonStyle(compact: true))
                                .disabled(coolerActiveOrBusy)
                            Button(L("Disconnect")) { model.coolerDisconnect() }
                                .buttonStyle(PanelPillButtonStyle(compact: true))
                                .disabled(!model.coolerState.isReady)
                        }
                    }

                    if model.coolerState.isReady {
                        coolerDeviceRow("Filling Mode") {
                            coolerTankToggle(L("Auto-Prime on Connect"), on: model.coolerAutoPrimeOnConnect) {
                                model.setCoolerAutoPrimeOnConnect($0)
                            }
                            Spacer(minLength: 4)
                            Button(model.coolerPriming ? L("Stop Filling") : L("Fill Water")) {
                                if model.coolerPriming { model.coolerStopPriming() } else { model.coolerStartPriming() }
                            }
                            .buttonStyle(PanelPillButtonStyle(compact: true))
                            .frame(width: 74)
                        }
                        coolerDeviceRow("Reset") {
                            HStack(spacing: 5) {
                                coolerActionButton(L("Pump Off")) { model.applyCoolerPumpProfile(.off) }
                                coolerActionButton(L("Sleep")) { model.coolerSleep() }
                                coolerActionButton(L("Line-Off")) { model.coolerLineOff() }
                                coolerActionButton(L("Reset")) { model.coolerReset() }
                            }
                        }
                    }
                }

                if model.coolerState.isReady {
                    PanelSectionLabel(title: "Cooling Strategy")
                    lightingChipGrid(
                        CoolerStrategy.allCases.map { s in
                            LightingChip(
                                id: s.id,
                                title: s.title,
                                selected: model.coolerStrategy == s,
                                action: { withAnimation(.spring(response: 0.28, dampingFraction: 0.74)) { model.setCoolerStrategy(s) } }
                            )
                        },
                        perRow: 3,
                        tint: .cyan
                    )
                    .animation(.spring(response: 0.28, dampingFraction: 0.74), value: model.coolerStrategy == .custom)

                    if model.coolerStrategy == .custom {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text(L("Pump Voltage")).font(.caption).foregroundStyle(.secondary)
                                Spacer()
                                Picker("", selection: Binding(
                                    get: { model.coolerPumpCustomVoltage },
                                    set: { model.applyCoolerPumpCustom(voltage: $0) }
                                )) {
                                    ForEach(CoolerPumpVoltage.allCases) { v in Text(v.title).tag(v) }
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                                .controlSize(.mini)
                                .frame(width: 70)
                            }
                            HStack(spacing: 6) {
                                Text(L("Pump Speed")).font(.caption).foregroundStyle(.secondary)
                                Slider(value: Binding(
                                    get: { Double(model.coolerPumpEffectiveDuty) },
                                    set: { model.applyCoolerPumpCustom(duty: Int($0.rounded())) }
                                ), in: 0...100, step: 1)
                                .controlSize(.mini)
                                Text("\(model.coolerPumpEffectiveDuty)%")
                                    .font(.caption2.monospacedDigit())
                                    .frame(width: 34, alignment: .trailing)
                            }
                            HStack(spacing: 6) {
                                Text(L("Fan Speed")).font(.caption).foregroundStyle(.secondary)
                                Slider(value: Binding(
                                    get: { Double(model.coolerFanEffectiveDuty) },
                                    set: { model.applyCoolerFanCustom(duty: Int($0.rounded())) }
                                ), in: 0...100, step: 1)
                                .controlSize(.mini)
                                Text("\(model.coolerFanEffectiveDuty)%")
                                    .font(.caption2.monospacedDigit())
                                    .frame(width: 34, alignment: .trailing)
                            }
                            Text(L("Voltage rail 7 V / 8 V / 11 V / 12 V; duty is sent as-is (0–100%)."))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .transition(.opacity.combined(with: .move(edge: .top)).combined(with: .scale(scale: 0.98)))
                    }

                    PanelSectionLabel(title: "Water Tank Light")
                    HStack(spacing: 12) {
                        coolerTankToggle(L("Breathing"), on: model.coolerTankBreath) {
                            model.setCoolerTankFlags(breath: $0, colorful: model.coolerTankColorful,
                                                     rotate: model.coolerTankRotate, rainbow: model.coolerTankRainbow)
                        }
                        coolerTankToggle(L("Colorful"), on: model.coolerTankColorful) {
                            model.setCoolerTankFlags(breath: model.coolerTankBreath, colorful: $0,
                                                     rotate: model.coolerTankRotate, rainbow: model.coolerTankRainbow)
                        }
                        coolerTankToggle(L("Rotate"), on: model.coolerTankRotate) {
                            model.setCoolerTankFlags(breath: model.coolerTankBreath, colorful: model.coolerTankColorful,
                                                     rotate: $0, rainbow: model.coolerTankRainbow)
                        }
                        coolerTankToggle(L("Rainbow"), on: model.coolerTankRainbow) {
                            model.setCoolerTankFlags(breath: model.coolerTankBreath, colorful: model.coolerTankColorful,
                                                     rotate: model.coolerTankRotate, rainbow: $0)
                        }
                        Spacer(minLength: 0)
                    }
                    DisclosureGroup(isExpanded: $coolerLightExpanded) {
                        VStack(alignment: .leading, spacing: 7) {
                            coolerTankRGBSlider(title: L("Red"), value: model.coolerLightColor.r) { r in
                                model.previewCoolerLightColor(LEDColor(r: r, g: model.coolerLightColor.g, b: model.coolerLightColor.b))
                            }
                            coolerTankRGBSlider(title: L("Green"), value: model.coolerLightColor.g) { g in
                                model.previewCoolerLightColor(LEDColor(r: model.coolerLightColor.r, g: g, b: model.coolerLightColor.b))
                            }
                            coolerTankRGBSlider(title: L("Blue"), value: model.coolerLightColor.b) { b in
                                model.previewCoolerLightColor(LEDColor(r: model.coolerLightColor.r, g: model.coolerLightColor.g, b: b))
                            }
                            Text(L("Rotating Spot / Fan Spin / Fan Rainbow require LCT22002 fan LEDs."))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, 4)
                    } label: {
                        HStack(spacing: 6) {
                            Text(L("RGB Color")).font(.caption2).foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                            Text(model.coolerLightProfile.title)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .animation(.easeInOut(duration: 0.22), value: coolerLightExpanded)
                } else if model.coolerState.isBusy {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(coolerStatusText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    func coolerDeviceRow<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(L(label))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(width: 58, alignment: .leading)
            content()
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(height: 0.5)
        }
    }

    func coolerActionButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(PanelPillButtonStyle(compact: true))
            .frame(maxWidth: .infinity)
    }

    func coolerTankToggle(_ title: String, on: Bool, onChange: @escaping (Bool) -> Void) -> some View {
        Toggle(isOn: Binding(get: { on }, set: onChange)) {
            Text(title).font(.caption2)
        }
        .toggleStyle(.checkbox)
        .controlSize(.mini)
    }

    func coolerTankRGBSlider(title: String, value: UInt8, onChange: @escaping (UInt8) -> Void) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.caption2).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
            Slider(value: Binding(
                get: { Double(value) },
                set: { onChange(UInt8(min(255, max(0, $0.rounded())))) }
            ), in: 0...255, step: 1)
            .controlSize(.mini)
            Text("\(value)").font(.caption2.monospacedDigit()).foregroundStyle(.tertiary).frame(width: 26, alignment: .trailing)
        }
    }
}

// MARK: - Control Center styled monitor graphics

private struct CoolerMonitorTile<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ink = PanelInk(scheme: scheme)
        VStack(spacing: 6) {
            HStack { content }
                .frame(maxWidth: .infinity, minHeight: 58, alignment: .center)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 8).fill(ink(0.045)))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(ink(0.14), lineWidth: 0.6)
        )
        .overlay(CoolerCornerFrame())
    }
}

private struct CoolerCornerFrame: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height, s: CGFloat = 7
            Path { p in
                p.move(to: CGPoint(x: 0, y: s)); p.addLine(to: CGPoint(x: 0, y: 0)); p.addLine(to: CGPoint(x: s, y: 0))
                p.move(to: CGPoint(x: w - s, y: 0)); p.addLine(to: CGPoint(x: w, y: 0)); p.addLine(to: CGPoint(x: w, y: s))
                p.move(to: CGPoint(x: w, y: h - s)); p.addLine(to: CGPoint(x: w, y: h)); p.addLine(to: CGPoint(x: w - s, y: h))
                p.move(to: CGPoint(x: s, y: h)); p.addLine(to: CGPoint(x: 0, y: h)); p.addLine(to: CGPoint(x: 0, y: h - s))
            }
            .stroke(PanelInk(scheme: scheme)(0.55), lineWidth: 1)
        }
        .allowsHitTesting(false)
    }
}

private struct CoolerPercentRing: View {
    let duty: Int
    var body: some View {
        ZStack {
            RingGauge(fraction: Double(min(100, max(0, duty))) / 100.0, tint: .white, lineWidth: 3)
                .frame(width: 42, height: 42)
            Text("\(duty)%")
                .font(.caption2.monospacedDigit().weight(.bold))
        }
        .foregroundStyle(.primary)
    }
}

private struct CoolerBadgeIcon: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let ink = PanelInk(scheme: scheme)
        ZStack {
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(ink(0.85), lineWidth: 1.5)
            CoolerOctagonBlades()
                .stroke(ink(0.9), lineWidth: 1.2)
        }
    }
}

private struct CoolerOctagonFanIcon: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let ink = PanelInk(scheme: scheme)
        ZStack {
            CoolerOctagonFrame()
                .stroke(ink(0.85), lineWidth: 1.2)
            CoolerOctagonBlades()
                .fill(ink(0.9))
        }
    }
}

private struct CoolerOctagonTankIcon: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        let ink = PanelInk(scheme: scheme)
        ZStack {
            CoolerOctagonFrame().stroke(ink(0.85), lineWidth: 1.2)
            Circle()
                .stroke(ink(0.9), lineWidth: 1.2)
                .frame(width: 24, height: 24)
            Path { p in
                p.move(to: CGPoint(x: 9, y: 22))
                p.addArc(center: CGPoint(x: 22, y: 22), radius: 13,
                         startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
                p.closeSubpath()
            }
            .fill(ink(0.9))
        }
    }
}

/// Blue laptop from About This Mac, background removed (transparent PNG asset).
private struct CoolerPumpLaptopIcon: View {
    private static let image: NSImage? = {
        guard let url = Bundle.main.url(forResource: "LaptopBlueTransparent", withExtension: "png")
        else { return nil }
        return NSImage(contentsOf: url)
    }()

    var body: some View {
        Group {
            if let img = Self.image {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                // Fallback drawn replica (no dark background).
                VStack(spacing: 0) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 1.6).fill(Color(white: 0.05))
                        RoundedRectangle(cornerRadius: 0.4)
                            .fill(Color(red: 0.18, green: 0.51, blue: 0.78))
                            .padding(.horizontal, 1.6)
                            .padding(.vertical, 1.6)
                    }
                    .frame(width: 23, height: 14)
                    Rectangle().fill(Color(white: 0.16)).frame(width: 24, height: 1)
                    Path { p in
                        p.move(to: CGPoint(x: 1.2, y: 0))
                        p.addLine(to: CGPoint(x: 26.8, y: 0))
                        p.addLine(to: CGPoint(x: 28, y: 2.2))
                        p.addLine(to: CGPoint(x: 0, y: 2.2))
                        p.closeSubpath()
                    }
                    .fill(Color(white: 0.86))
                    .frame(width: 28, height: 2.2)
                }
            }
        }
        .frame(width: 54, height: 28)
    }
}

private struct CoolerOctagonFrame: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            let cx = rect.midX, cy = rect.midY
            let r = min(rect.width, rect.height) * 0.46
            for i in 0..<8 {
                let a = CGFloat(i) * .pi / 4 + .pi / 8
                let pt = CGPoint(x: cx + r * cos(a), y: cy + r * sin(a))
                if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
            }
            p.closeSubpath()
        }
    }
}

private struct CoolerOctagonBlades: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            let cx = rect.midX, cy = rect.midY
            let r = min(rect.width, rect.height) * 0.34
            for i in 0..<5 {
                let a = CGFloat(i) * 2 * .pi / 5 - .pi / 2
                let tip = CGPoint(x: cx + r * cos(a), y: cy + r * sin(a))
                let c1 = CGPoint(x: cx + r * 0.45 * cos(a - 0.55), y: cy + r * 0.45 * sin(a - 0.55))
                let c2 = CGPoint(x: cx + r * 0.45 * cos(a + 0.55), y: cy + r * 0.45 * sin(a + 0.55))
                p.move(to: CGPoint(x: cx, y: cy))
                p.addCurve(to: tip, control1: c1, control2: c2)
                p.closeSubpath()
            }
            p.addEllipse(in: CGRect(x: cx - 2.5, y: cy - 2.5, width: 5, height: 5))
        }
    }
}
