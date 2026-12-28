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

    /// Circulation indicator: white when the cooler is not connected, red on
    /// abnormal flow while the pump is running, green when flow is OK.
    private var coolerCirculationColor: Color {
        if model.coolerPriming { return .cyan }
        if !model.coolerState.isReady {
            return colorScheme == .dark ? .white : PanelInk(scheme: colorScheme)(0.65)
        }
        if model.coolerPumpProfile != .off,
           model.coolerFlowFaultConfirmed || model.coolerMeterOK == false {
            return .red
        }
        if model.coolerMeterOK == true { return .green }
        return colorScheme == .dark ? .white : PanelInk(scheme: colorScheme)(0.65)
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
                HStack(spacing: 10) {
                    CoolerMonitorTile(title: L("Fan Status")) {
                        HStack(spacing: 6) {
                            CoolerOctagonFanIcon()
                                .frame(width: 42, height: 42)
                            CoolerPercentRing(duty: model.coolerFanEffectiveDuty)
                                .frame(width: 42, height: 42)
                        }
                    }
                    CoolerMonitorTile(title: model.coolerPriming ? L("Filling Water…") : L("Pump Status")) {
                        HStack(spacing: 4) {
                            CoolerOctagonTankIcon(priming: model.coolerPriming,
                                                  lightProfile: model.coolerLightOn ? model.coolerLightProfile : .off,
                                                  lightColor: model.coolerLightColor)
                                .frame(width: 42, height: 42)
                            CoolerCirculationIcon(color: coolerCirculationColor,
                                                  priming: model.coolerPriming)
                            CoolerPumpLaptopIcon(size: 42, priming: model.coolerPriming)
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
                            Text(coolerStatusText)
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
                        coolerDeviceRow("Water Filling") {
                            Text(model.coolerPriming
                                 ? "\(L("Filling")) \(model.coolerPrimeRemaining)s"
                                 : L("Auto on connect / strategy"))
                                .font(.caption2)
                                .foregroundStyle(model.coolerPriming ? Color.cyan : .secondary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Button(model.coolerPriming ? L("Stop Filling") : L("Fill Water")) {
                                if model.coolerPriming { model.coolerStopPriming() } else { model.coolerStartPriming() }
                            }
                            .buttonStyle(PanelPillButtonStyle(active: model.coolerPriming,
                                                              tint: .cyan, compact: true))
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
                                action: { model.setCoolerStrategy(s) }
                            )
                        },
                        perRow: 3,
                        tint: .cyan
                    )
                    .animation(.easeInOut(duration: 0.18), value: model.coolerStrategy)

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

                    HStack(spacing: 8) {
                        PanelSectionLabel(title: "Water Tank Light")
                        Spacer(minLength: 0)
                        Text(model.coolerLightOn ? model.coolerLightProfile.title : L("Off"))
                            .font(.caption2)
                            .foregroundStyle(model.coolerLightOn ? Color.cyan : .secondary)
                            .lineLimit(1)
                        Button(model.coolerLightOn ? L("Light Off") : L("Light On")) {
                            model.setCoolerLightPower(!model.coolerLightOn)
                        }
                        .buttonStyle(PanelPillButtonStyle(active: !model.coolerLightOn,
                                                          tint: .cyan, compact: true))
                        .frame(width: 58)
                    }
                    HStack(spacing: 10) {
                        coolerTankToggle(L("Breathing"), on: model.coolerTankBreath) {
                            model.setCoolerTankFlags(breath: $0, colorful: model.coolerTankColorful,
                                                     rotate: model.coolerTankRotate, rainbow: model.coolerTankRainbow,
                                                     changed: .breath)
                        }
                        coolerTankToggle(L("Colorful"), on: model.coolerTankColorful) {
                            model.setCoolerTankFlags(breath: model.coolerTankBreath, colorful: $0,
                                                     rotate: model.coolerTankRotate, rainbow: model.coolerTankRainbow,
                                                     changed: .colorful)
                        }
                        coolerTankToggle(L("Rotate"), on: model.coolerTankRotate) {
                            model.setCoolerTankFlags(breath: model.coolerTankBreath, colorful: model.coolerTankColorful,
                                                     rotate: $0, rainbow: model.coolerTankRainbow,
                                                     changed: .rotate)
                        }
                        coolerTankToggle(L("Rainbow"), on: model.coolerTankRainbow) {
                            model.setCoolerTankFlags(breath: model.coolerTankBreath, colorful: model.coolerTankColorful,
                                                     rotate: model.coolerTankRotate, rainbow: $0,
                                                     changed: .rainbow)
                        }
                        Spacer(minLength: 0)
                    }
                    DisclosureGroup(isExpanded: $coolerLightExpanded) {
                        VStack(alignment: .leading, spacing: 7) {
                            HStack(spacing: 7) {
                                ForEach(Self.presetColors, id: \.0) { rgb, display in
                                    Button { model.previewCoolerLightColor(rgb) } label: {
                                        Circle()
                                            .fill(display)
                                            .frame(width: 14, height: 14)
                                            .overlay(Circle()
                                                .strokeBorder(model.coolerLightColor == rgb ? Color.primary : Color.primary.opacity(0.18),
                                                              lineWidth: model.coolerLightColor == rgb ? 1.6 : 0.6))
                                    }
                                    .buttonStyle(.plain)
                                    .help(rgb.hexString)
                                }
                                Spacer(minLength: 0)
                                Text(model.coolerLightColor.hexString)
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.tertiary)
                            }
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
                            Text(model.coolerLightColor.hexString)
                                .font(.caption2.monospacedDigit())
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
            Text(title).font(.caption2).fixedSize()
        }
        .toggleStyle(.checkbox)
        .controlSize(.mini)
        .fixedSize()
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
    var priming: Bool = false
    var lightProfile: CoolerLightProfile = .off
    var lightColor: LEDColor = .cyan
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tint: Color {
        let p = lightProfile
        let base = (p == .cyanStatic || p == .cyanBreath) ? LEDColor.cyan : lightColor
        return Color(red: Double(base.r) / 255, green: Double(base.g) / 255, blue: Double(base.b) / 255)
    }

    var body: some View {
        let ink = PanelInk(scheme: scheme)
        ZStack {
            CoolerOctagonFrame().stroke(ink(0.85), lineWidth: 1.2)
            if priming && !reduceMotion {
                TimelineView(.animation(minimumInterval: 1.0 / DisplayRefresh.maxHz)) { _ in
                    let t = DisplayRefresh.now
                    Canvas { ctx, size in
                        let level = size.height * (0.56 + 0.08 * sin(t * 3.8))
                        let wave = Path { p in
                            p.move(to: CGPoint(x: 0, y: size.height))
                            p.addLine(to: CGPoint(x: 0, y: level))
                            for x in stride(from: 0.0, through: size.width, by: 3) {
                                p.addLine(to: CGPoint(x: x, y: level + sin(x * 0.26 + t * 5.2) * 2.4))
                            }
                            p.addLine(to: CGPoint(x: size.width, y: size.height))
                            p.closeSubpath()
                        }
                        ctx.fill(wave, with: .color(Color(red: 0.24, green: 0.78, blue: 1.0).opacity(0.65)))
                        ctx.stroke(wave, with: .color(Color(red: 0.62, green: 0.92, blue: 1.0).opacity(0.85)), lineWidth: 0.8)
                    }
                    .clipShape(CoolerOctagonFrame())
                }
            } else {
                tankLightPreview
                Circle().stroke(ink(lightProfile == .off ? 0.9 : 0.55), lineWidth: 1.2)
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

    /// Live preview of the active tank-light mode inside the octagon.
    @ViewBuilder
    private var tankLightPreview: some View {
        if lightProfile != .off {
            let breath = lightProfile == .cyanBreath || lightProfile == .customBreath
                || lightProfile == .colorfulBreath
            let rainbow = lightProfile == .colorful || lightProfile == .colorfulBreath
                || lightProfile == .fanRainbow
            if reduceMotion {
                Circle().fill(tint.opacity(0.45)).frame(width: 19, height: 19)
                    .shadow(color: tint.opacity(0.6), radius: 5)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / DisplayRefresh.maxHz)) { _ in
                    let t = DisplayRefresh.now
                    let pulse = breath ? 0.28 + 0.42 * (0.5 + 0.5 * sin(t * 2.6)) : 0.62
                    let c: Color = rainbow
                        ? Color(hue: (t * 0.22).truncatingRemainder(dividingBy: 1),
                                saturation: 0.9, brightness: 1.0)
                        : tint
                    Circle()
                        .fill(c.opacity(pulse))
                        .frame(width: 19, height: 19)
                        .shadow(color: c.opacity(0.7), radius: 5)
                        .overlay {
                            if lightProfile == .rotateSpot {
                                Circle().fill(Color.white.opacity(0.95))
                                    .frame(width: 4, height: 4)
                                    .offset(x: cos(t * 3.2) * 8, y: sin(t * 3.2) * 8)
                            }
                        }
                }
            }
        }
    }
}

/// Circulation arrow: rotates while filling, otherwise reflects confirmed flow state.
private struct CoolerCirculationIcon: View {
    let color: Color
    let priming: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if priming && !reduceMotion {
                TimelineView(.animation(minimumInterval: 1.0 / DisplayRefresh.maxHz)) { _ in
                    let angle = (DisplayRefresh.now * 210).truncatingRemainder(dividingBy: 360)
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(color)
                        .rotationEffect(.degrees(angle))
                }
            } else {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(color)
            }
        }
        .frame(width: 22, height: 22)
        .animation(.easeInOut(duration: 0.25), value: color)
    }
}

/// Hand-drawn line-art laptop matching the octagon tank icon's ink weight.
private struct CoolerPumpLaptopIcon: View {
    var size: CGFloat = 42
    var priming: Bool = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let ink = PanelInk(scheme: scheme)
        ZStack {
            RoundedRectangle(cornerRadius: 1.4, style: .continuous)
                .fill(ink(0.06))
                .overlay {
                    if priming && !reduceMotion {
                        TimelineView(.animation(minimumInterval: 1.0 / DisplayRefresh.maxHz)) { _ in
                            let t = DisplayRefresh.now
                            Canvas { ctx, s in
                                let level = s.height * (0.48 + 0.06 * sin(t * 3.8))
                                let wave = Path { p in
                                    p.move(to: CGPoint(x: 0, y: s.height))
                                    p.addLine(to: CGPoint(x: 0, y: level))
                                    for x in stride(from: 0.0, through: s.width, by: 2) {
                                        p.addLine(to: CGPoint(x: x,
                                                              y: level + sin(x * 0.38 + t * 5.2) * 1.5))
                                    }
                                    p.addLine(to: CGPoint(x: s.width, y: s.height))
                                    p.closeSubpath()
                                }
                                ctx.fill(wave, with: .color(Color(red: 0.24, green: 0.78, blue: 1.0).opacity(0.55)))
                            }
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 1.4, style: .continuous))
                .frame(width: 27, height: 16.5)
                .position(x: 21, y: 18.5)

            RoundedRectangle(cornerRadius: 2.4, style: .continuous)
                .stroke(ink(0.88), lineWidth: 1.2)
                .frame(width: 32, height: 22)
                .position(x: 21, y: 19)

            Circle().fill(ink(0.6)).frame(width: 1.4, height: 1.4).position(x: 21, y: 9.2)

            Path { p in
                p.move(to: CGPoint(x: 6, y: 30))
                p.addLine(to: CGPoint(x: 36, y: 30))
                p.addLine(to: CGPoint(x: 39.5, y: 34))
                p.addLine(to: CGPoint(x: 2.5, y: 34))
                p.closeSubpath()
            }
            .stroke(ink(0.88), style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))

            Path { p in
                p.move(to: CGPoint(x: 16.5, y: 32.4))
                p.addLine(to: CGPoint(x: 25.5, y: 32.4))
            }
            .stroke(ink(0.5), lineWidth: 1)
        }
        .frame(width: size, height: size)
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

/// Dedicated Water Cooling window opened by `mechrevotoolbox://cooler`.
struct WaterCoolingWindow: View {
    @EnvironmentObject var model: ToolboxModel

    var body: some View {
        ToolboxView(powerOnly: true, initialTab: .cooler)
            .environmentObject(model)
            .frame(width: 368)
            .onAppear {
                AppDelegate.closeMenuBarPanel()
                model.setDetailedPolling(true)
                NSApp.activate(ignoringOtherApps: true)
            }
            .onDisappear { model.setDetailedPolling(false) }
    }
}
