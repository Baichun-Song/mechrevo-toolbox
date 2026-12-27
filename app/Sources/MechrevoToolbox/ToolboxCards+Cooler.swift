import SwiftUI
import AppKit
import MechrevoKit

// MARK: - Panel card: external water cooler controls.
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

    var coolerDeviceFlowStatus: (text: String, color: Color) {
        if model.coolerFlowFaultConfirmed { return (L("Flow Fault"), .red) }
        if model.coolerMeterOK == true { return (L("Flow OK"), .green) }
        return (L("Checking flow…"), .secondary)
    }

    var coolerCard: some View {
        PanelCard {
            PanelRow(
                title: "Water Cooler",
                subtitle: "External liquid cooling (BLE)",
                symbol: "snowflake",
                color: .blue
            ) {
                HStack(spacing: 6) {
                    Text(model.coolerState.isReady ? L("Connected") : coolerStatusText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Button(coolerActiveOrBusy ? "Disconnect" : "Connect") {
                        if coolerActiveOrBusy { model.coolerDisconnect() } else { model.coolerConnect() }
                    }
                    .buttonStyle(PanelPillButtonStyle())
                }
            }

            if model.coolerState.isReady {
                // Dedicated device identity row: name followed by connection + flow status.
                HStack(spacing: 6) {
                    Image(systemName: "cpu.fill")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Text(verbatim: model.coolerName ?? "CoolingSystem LCT22002")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    HStack(spacing: 4) {
                        Circle().fill(Color.blue).frame(width: 5, height: 5)
                        Text(L("Connected")).font(.caption2.weight(.medium))
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.blue.opacity(0.15)))
                    .foregroundStyle(Color.blue)
                    let flow = coolerDeviceFlowStatus
                    HStack(spacing: 4) {
                        Circle().fill(flow.color).frame(width: 5, height: 5)
                        Text(flow.text).font(.caption2.weight(.medium))
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(flow.color.opacity(0.15)))
                    .foregroundStyle(flow.color)
                    Spacer(minLength: 0)
                }
                if let fw = model.coolerFirmware {
                    Text(L("FW %@", fw))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                if model.coolerMeterOK == false && !model.coolerFlowFaultConfirmed
                    && model.coolerPumpProfile != .off {
                    Text(L("Waiting for confirmed fault (2 samples / 8 s)…"))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    coolerStatusRing(title: L("Fan Speed"), duty: model.coolerFanEffectiveDuty, tint: .cyan)
                    Spacer(minLength: 0)
                    coolerStatusRing(title: L("Pump Speed"), duty: model.coolerPumpEffectiveDuty, tint: .blue)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 2)

                PanelFieldRow(title: "Cooling Strategy") {
                    Picker("", selection: Binding(
                        get: { model.coolerStrategy },
                        set: { model.setCoolerStrategy($0) }
                    )) {
                        ForEach(CoolerStrategy.allCases) { s in Text(s.title).tag(s) }
                    }
                    .labelsHidden()
                    .controlSize(.mini)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if model.coolerStrategy == .custom {
                    PanelDivider()
                    PanelSectionLabel(title: "Speeds")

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
                }

                PanelDivider()
                PanelSectionLabel(title: "Actions")

                VStack(spacing: 6) {
                    coolerTankToggle(L("Auto-Prime on Connect"), on: model.coolerAutoPrimeOnConnect) {
                        model.setCoolerAutoPrimeOnConnect($0)
                    }
                    HStack(spacing: 6) {
                        coolerActionButton(model.coolerPriming ? L("Stop Filling") : L("Fill Water")) {
                            if model.coolerPriming { model.coolerStopPriming() } else { model.coolerStartPriming() }
                        }
                        coolerActionButton(L("Pump Off")) { model.applyCoolerPumpProfile(.off) }
                    }
                    HStack(spacing: 6) {
                        coolerActionButton(L("Sleep")) { model.coolerSleep() }
                        coolerActionButton(L("Line-Off")) { model.coolerLineOff() }
                    }
                    coolerActionButton(L("Reset")) { model.coolerReset() }
                }
                .font(.caption2)
                .controlSize(.mini)

                PanelDivider()

                DisclosureGroup(isExpanded: $coolerLightExpanded) {
                    VStack(alignment: .leading, spacing: 7) {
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
                        Label(L("Cooler Lighting"), systemImage: "light.beacon.max")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                        Text(model.coolerLightProfile.title)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
            } else {
                HStack(spacing: 8) {
                    if model.coolerState.isBusy {
                        ProgressView().controlSize(.small)
                    }
                    Text(coolerStatusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    func coolerActionButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(PanelPillButtonStyle(compact: true))
            .frame(maxWidth: .infinity)
    }

    func coolerStatusRing(title: String, duty: Int, tint: Color) -> some View {
        VStack(spacing: 2) {
            ZStack {
                RingGauge(fraction: Double(min(100, max(0, duty))) / 100.0, tint: tint, lineWidth: 4)
                    .frame(width: 42, height: 42)
                Text("\(duty)%")
                    .font(.caption2.monospacedDigit().weight(.semibold))
            }
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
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
