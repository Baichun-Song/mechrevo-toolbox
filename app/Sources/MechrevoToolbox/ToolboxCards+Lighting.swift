import SwiftUI
import AppKit
import MechrevoKit

// MARK: - Panel cards: keyboard backlight, ITE 8291 lighting controls, coastline light bar.
extension ToolboxView {
    // MARK: - Keyboard Backlight & Quick Switches Card

    var keyboardCard: some View {
        PanelCard {
            PanelRow(
                title: "Fn Lock",
                subtitle: "Use media & hotkey shortcuts without holding Fn",
                symbol: "keyboard.fill",
                color: .blue
            ) {
                Toggle("", isOn: Binding(
                    get: { model.state.fnLock },
                    set: { model.setFnLock($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .disabled(!model.driverConnected)
            }

            if model.driverConnected && model.capabilities.keyboardBackend != .none {
                PanelDivider()
                PanelRow(title: "Keyboard Backlight", symbol: "light.max", color: .indigo, bold: false) {
                    if model.capabilities.keyboardBackend == .ite8291HID {
                        Toggle("", isOn: Binding(
                            get: { model.kbdBrightness > 0 },
                            set: { on in
                                model.applyIteLighting(brightness: on ? activeKbdBrightness : 0, showFeedbackHUD: true)
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                    } else {
                        Picker("", selection: Binding(
                            get: { model.kbdLevel },
                            set: { lvl in
                                model.applyKeyboardLighting(
                                    effect: lvl == 0 ? .off : (model.kbdEffect == .off ? .staticColor : model.kbdEffect),
                                    level: lvl,
                                    showFeedbackHUD: true
                                )
                            }
                        )) {
                            Text("Off").tag(0)
                            Text("1").tag(1)
                            Text("2").tag(2)
                            Text("3").tag(3)
                            Text("4").tag(4)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 155)
                    }
                }

                if model.capabilities.keyboardBackend == .ite8291HID {
                    iteLightingControls
                } else if model.capabilities.keyboardBackend == .iteFourZoneHID || model.capabilities.keyboardBackend == .ecSingleZoneRGB {
                    VStack(spacing: 7) {
                        HStack(spacing: 0) {
                            colorDot(.white, display: .white)
                            colorDot(.cyan, display: .cyan)
                            colorDot(.blue, display: .blue)
                            colorDot(.green, display: .green)
                            colorDot(.orange, display: .orange)
                            colorDot(.purple, display: .purple)
                            colorDot(.red, display: .red)
                        }
                        .frame(maxWidth: .infinity)
                        Button("Rainbow") {
                            let lvl = max(1, model.kbdLevel)
                            model.applyKeyboardLighting(effect: .rainbow, level: lvl)
                        }
                        .buttonStyle(PanelPillButtonStyle(
                            active: model.kbdEffect == .rainbow && model.kbdLevel > 0,
                            tint: .purple
                        ))
                        .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
            }
        }
    }

    // MARK: - ITE 8291 Rich Keyboard Lighting Controls

    var iteLightingControls: some View {
        VStack(alignment: .leading, spacing: 9) {
            PanelFieldRow(title: "Brightness", valueWidth: 24) {
                Slider(
                    value: Binding(
                        get: { Double(model.kbdBrightness) },
                        set: { model.kbdBrightness = Int($0.rounded()) }
                    ),
                    in: 0...50,
                    step: 1,
                    onEditingChanged: { editing in
                        if !editing { model.applyIteLighting(brightness: model.kbdBrightness) }
                    }
                )
            } value: {
                Text("\(model.kbdBrightness)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            PanelSectionLabel(title: "Effects")
            // Windows control-center effect chips: Solid / 11 effects / Custom per-key
            lightingChipGrid(kbdEffectChips, perRow: 3)

            switch model.kbdIteMode {
            case .effect:
                iteEffectControls
            case .solid:
                iteSolidControls
            case .perKey:
                itePerKeyControls
            }

            PanelSectionLabel(title: "Schedule & Tools")
            PanelFieldRow(title: "Sleep Timer") {
                HStack(spacing: 6) {
                    Picker("", selection: Binding(
                        get: { model.kbdSleepMinutes },
                        set: { model.setKbdSleepMinutes($0) }
                    )) {
                        ForEach([0, 1, 5, 10, 30, 60], id: \.self) { m in
                            Text(m == 0 ? L("Never") : L("%d min", m)).tag(m)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.mini)
                    .frame(width: 78)
                    Spacer(minLength: 0)
                    Button(model.kbdCalibrationMode ? L("Exit Calibration") : L("Calibration")) {
                        model.toggleKbdCalibrationMode()
                    }
                    .buttonStyle(PanelPillButtonStyle(active: model.kbdCalibrationMode, tint: .indigo))
                    .font(.caption2)
                    .controlSize(.mini)
                    .help(L("Calibration Help"))
                }
            }

            iteProfileControls
            iteFlashControls
            itePaletteEditor
        }
    }

    var kbdEffectChips: [LightingChip] {
        var chips: [LightingChip] = [
            LightingChip(id: "solid", title: L("Solid"), selected: model.kbdIteMode == .solid) {
                model.applyIteLighting(mode: .solid, brightness: activeKbdBrightness)
            }
        ]
        for eff in Ite8291Effect.windowsOrder {
            chips.append(LightingChip(
                id: "eff-\(eff.rawValue)",
                title: eff.title,
                selected: model.kbdIteMode == .effect && model.kbdIteEffect == eff
            ) {
                model.applyIteLighting(effect: eff, mode: .effect, brightness: activeKbdBrightness)
            })
        }
        chips.append(LightingChip(
            id: "perKey",
            title: L("Custom Keyboard"),
            selected: model.kbdIteMode == .perKey
        ) {
            model.applyIteLighting(mode: .perKey, brightness: activeKbdBrightness)
        })
        return chips
    }

    // Speed + palette/color + direction + reactive (effect chosen via chips above)
    var iteEffectControls: some View {
        VStack(alignment: .leading, spacing: 9) {
            if model.kbdIteEffect.usesSpeed {
                PanelFieldRow(title: "Speed", valueWidth: 20) {
                    Slider(
                        value: Binding(
                            get: { Double(model.kbdSpeed) },
                            set: { model.kbdSpeed = Int($0.rounded()) }
                        ),
                        in: 0...11,
                        step: 1,
                        onEditingChanged: { editing in
                            if !editing { model.applyIteLighting(speed: model.kbdSpeed) }
                        }
                    )
                } value: {
                    Text("\(model.kbdSpeed)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            if model.kbdIteEffect == .breathing {
                HStack(spacing: 7) {
                    ForEach(Array(Self.presetColors.enumerated()), id: \.offset) { _, item in
                        iteColorDot(item.0, display: item.1)
                    }
                    ColorPicker("", selection: Binding(
                        get: { Color(led: model.kbdColor) },
                        set: { c in if let led = c.toLED() { model.previewIteColor(led) } }
                    ), supportsOpacity: false)
                    .labelsHidden()
                    Spacer(minLength: 0)
                }
            } else if model.kbdIteEffect.usesColor {
                PanelFieldRow(title: "Color") {
                    Picker("", selection: Binding(
                        get: { Int(model.kbdPalette.rawValue) },
                        set: { raw in
                            if let p = Ite8291Palette(rawValue: UInt8(raw)) {
                                model.applyIteLighting(brightness: activeKbdBrightness, palette: p)
                            }
                        }
                    )) {
                        ForEach(Ite8291Palette.selectable) { p in
                            Text(p.title).tag(Int(p.rawValue))
                        }
                    }
                    .labelsHidden()
                }
            }

            if model.kbdIteEffect.usesDirection {
                PanelFieldRow(title: "Direction") {
                    HStack(spacing: 5) {
                        ForEach(Ite8291Direction.selectable) { d in
                            let label = ["←→", "→←", "↑↓", "↓↑"][Int(d.rawValue) - 1]
                            Button(label) {
                                model.applyIteLighting(brightness: activeKbdBrightness, direction: d)
                            }
                            .buttonStyle(PanelPillButtonStyle(active: model.kbdDirection == d, tint: .indigo, compact: true))
                            .font(.caption2)
                            .controlSize(.mini)
                        }
                        Spacer(minLength: 0)
                    }
                }
            }

            if model.kbdIteEffect.usesReactive {
                Toggle(isOn: Binding(
                    get: { model.kbdReactive },
                    set: { on in model.applyIteLighting(brightness: activeKbdBrightness, reactive: on) }
                )) {
                    Text("Reactive")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
            }
        }
    }

    // Solid color: preset swatches + system color picker
    var iteSolidControls: some View {
        HStack(spacing: 7) {
            ForEach(Array(Self.presetColors.enumerated()), id: \.offset) { _, item in
                iteColorDot(item.0, display: item.1)
            }
            ColorPicker("", selection: Binding(
                get: { Color(led: model.kbdColor) },
                set: { c in if let led = c.toLED() { model.previewIteColor(led) } }
            ), supportsOpacity: false)
            .labelsHidden()
            Spacer(minLength: 0)
        }
    }

    // Per-key DIY editor: 6 x 21 matrix, brush, patterns
    var itePerKeyControls: some View {
        VStack(alignment: .leading, spacing: 7) {
            PanelFieldRow(title: "Brush") {
                HStack(spacing: 7) {
                    ForEach(Array(Self.presetColors.enumerated()), id: \.offset) { _, item in
                        Button {
                            model.kbdBrush = item.0
                        } label: {
                            Circle()
                                .fill(item.1)
                                .frame(width: 14, height: 14)
                                .overlay(Circle().strokeBorder(model.kbdBrush == item.0 ? Color.white : Color.primary.opacity(0.25), lineWidth: model.kbdBrush == item.0 ? 2 : 0.7))
                        }
                        .buttonStyle(.plain)
                    }
                    ColorPicker("", selection: Binding(
                        get: { Color(led: model.kbdBrush) },
                        set: { c in if let led = c.toLED() { model.kbdBrush = led } }
                    ), supportsOpacity: false)
                    .labelsHidden()
                    Spacer(minLength: 0)
                }
            }

            KeyGridCanvas(keys: model.kbdKeys) { r, c in model.paintIteKey(row: r, col: c) }
                .frame(maxWidth: .infinity, alignment: .center)

            HStack(spacing: 5) {
                Menu {
                    ForEach(KeyPattern.allCases) { p in
                        Button(p.title) { model.applyIteKeyPattern(p) }
                    }
                } label: {
                    Text("Patterns")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Button("Fill") { model.fillIteKeys(model.kbdBrush) }
                    .buttonStyle(PanelPillButtonStyle())
                Button("Clear") { model.fillIteKeys(LEDColor(r: 0, g: 0, b: 0)) }
                    .buttonStyle(PanelPillButtonStyle())
                Spacer(minLength: 0)
                Button("Apply") { model.applyIteLighting() }
                    .buttonStyle(PanelPillButtonStyle(active: true, tint: .indigo))
            }
            .font(.caption)
            .controlSize(.mini)
        }
    }

    // 5 profile slots (save / load / delete)
    var iteProfileControls: some View {
        PanelFieldRow(title: "Profile") {
            HStack(spacing: 5) {
                Picker("", selection: $kbdProfileSlot) {
                    ForEach(1...5, id: \.self) { slot in
                        Text(kbdProfileTitle(slot)).tag(slot)
                    }
                }
                .labelsHidden()
                .frame(width: 92)

                Button("Load") { model.loadKbdProfile(slot: kbdProfileSlot) }
                    .buttonStyle(PanelPillButtonStyle(compact: true))
                    .disabled(!kbdProfileExists(kbdProfileSlot))
                Button("Save") { model.saveKbdProfile(slot: kbdProfileSlot) }
                    .buttonStyle(PanelPillButtonStyle(compact: true))
                Button {
                    model.deleteKbdProfile(slot: kbdProfileSlot)
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(PanelPillButtonStyle(compact: true))
                .disabled(!kbdProfileExists(kbdProfileSlot))
                Spacer(minLength: 0)
            }
            .font(.caption)
            .controlSize(.mini)
        }
    }

    func kbdProfileExists(_ slot: Int) -> Bool {
        model.kbdProfiles.indices.contains(slot - 1) && model.kbdProfiles[slot - 1] != nil
    }

    func kbdProfileTitle(_ slot: Int) -> String {
        kbdProfileExists(slot) ? L("Slot %d", slot) : L("Slot %d (empty)", slot)
    }

    // Write-to-flash + firmware version (single line, no label wrapping at 368 pt)
    var iteFlashControls: some View {
        HStack(spacing: 8) {
            Button {
                model.saveIteLightingToFlash()
            } label: {
                Label("Save to Keyboard", systemImage: "internaldrive")
                    .fixedSize(horizontal: true, vertical: false)
            }
            .buttonStyle(PanelPillButtonStyle(compact: true))
            .controlSize(.mini)
            .font(.caption)
            .help(L("Writes flash"))
            Spacer(minLength: 0)
            if let fw = model.kbdFirmware {
                Text(L("FW %@", fw))
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .fixedSize()
            }
        }
    }

    // 7 hardware palette slots
    var itePaletteEditor: some View {
        DisclosureGroup(isExpanded: $paletteEditorExpanded) {
            HStack(spacing: 7) {
                Picker("", selection: $model.kbdPaletteSlot) {
                    ForEach(1...7, id: \.self) { slot in
                        Text("Slot \(slot)").tag(slot)
                    }
                }
                .labelsHidden()
                .frame(width: 78)
                ForEach(Array(Self.paletteSwatches.enumerated()), id: \.offset) { _, item in
                    Button {
                        model.setItePaletteColor(slot: model.kbdPaletteSlot, color: item.0)
                    } label: {
                        Circle()
                            .fill(item.1)
                            .frame(width: 14, height: 14)
                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.25), lineWidth: 0.7))
                    }
                    .buttonStyle(.plain)
                }
                ColorPicker("", selection: Binding(
                    get: {
                        let idx = model.kbdPaletteSlot - 1
                        let c = model.kbdPaletteColors.indices.contains(idx) ? model.kbdPaletteColors[idx] : .white
                        return Color(led: c)
                    },
                    set: { newColor in
                        if let led = newColor.toLED() {
                            model.setItePaletteColor(slot: model.kbdPaletteSlot, color: led)
                        }
                    }
                ), supportsOpacity: false)
                .labelsHidden()
                Spacer(minLength: 0)
            }
            .padding(.top, 4)
        } label: {
            Text("Palette Colors")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - ITE 8233 Coastline Light Bar Card

    var lightBarCard: some View {
        PanelCard {
            PanelRow(title: "Light Bar", subtitle: "Coastline RGB strip", symbol: "light.beacon.max", color: .teal) {
                Toggle("", isOn: Binding(
                    get: { model.lbEnabled },
                    set: { on in model.applyIteLightBar(enabled: on) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
            }

            if model.lbEnabled {
                PanelSectionLabel(title: "Effects")
                lightingChipGrid(lbEffectChips, perRow: 3)

                PanelFieldRow(title: "Brightness", valueWidth: 26) {
                    Slider(
                        value: Binding(
                            get: { Double(model.lbBrightness) },
                            set: { model.lbBrightness = Int($0.rounded()) }
                        ),
                        in: 0...100,
                        step: 1,
                        onEditingChanged: { editing in
                            if !editing { model.applyIteLightBar() }
                        }
                    )
                } value: {
                    Text("\(model.lbBrightness)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                if model.lbEffect.usesSpeed {
                    PanelFieldRow(title: "Speed", valueWidth: 26) {
                        Slider(
                            value: Binding(
                                get: { Double(model.lbSpeed) },
                                set: { model.lbSpeed = Int($0.rounded()) }
                            ),
                            in: 1...10,
                            step: 1,
                            onEditingChanged: { editing in
                                if !editing { model.applyIteLightBar() }
                            }
                        )
                    } value: {
                        Text("\(model.lbSpeed)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }

                if model.lbEffect.supportsPalette {
                    Picker("", selection: Binding(
                        get: { model.lbMultiColor },
                        set: { multi in model.applyIteLightBar(multiColor: multi) }
                    )) {
                        Text("Single Color").tag(false)
                        Text("Multi Color").tag(true)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                }

                if model.lbMultiColor && model.lbEffect.supportsPalette {
                    DisclosureGroup(isExpanded: $lbPaletteExpanded) {
                        HStack(spacing: 6) {
                            Picker("", selection: $lbPaletteSlot) {
                                ForEach(1...7, id: \.self) { slot in
                                    Text("Slot \(slot)").tag(slot)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 78)
                            ForEach(Array(Self.paletteSwatches.enumerated()), id: \.offset) { _, item in
                                Button {
                                    model.setIteLightBarPaletteColor(slot: lbPaletteSlot, color: item.0)
                                } label: {
                                    Circle()
                                        .fill(item.1)
                                        .frame(width: 14, height: 14)
                                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.25), lineWidth: 0.7))
                                }
                                .buttonStyle(.plain)
                            }
                            ColorPicker("", selection: Binding(
                                get: {
                                    let idx = lbPaletteSlot - 1
                                    let c = model.lbColors.indices.contains(idx) ? model.lbColors[idx] : .white
                                    return Color(led: c)
                                },
                                set: { newColor in
                                    if let led = newColor.toLED() {
                                        model.previewIteLightBarPaletteColor(slot: lbPaletteSlot, color: led)
                                    }
                                }
                            ), supportsOpacity: false)
                            .labelsHidden()
                            Spacer(minLength: 0)
                        }
                        .padding(.top, 4)
                    } label: {
                        Text("Palette Colors")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    HStack(spacing: 7) {
                        ForEach(Array(Self.presetColors.enumerated()), id: \.offset) { _, item in
                            lbColorDot(item.0, display: item.1)
                        }
                        ColorPicker("", selection: Binding(
                            get: { Color(led: model.lbColors.first ?? .cyan) },
                            set: { c in if let led = c.toLED() { model.previewIteLightBarColor(led) } }
                        ), supportsOpacity: false)
                        .labelsHidden()
                        Spacer(minLength: 0)
                    }
                }

                if model.lbEffect.usesDirection {
                    PanelFieldRow(title: "Direction") {
                        HStack(spacing: 5) {
                            ForEach(Ite8291LightBarDirection.selectable) { d in
                                let label = d == .right ? "→" : "←"
                                Button(label) {
                                    model.applyIteLightBar(direction: d)
                                }
                                .buttonStyle(PanelPillButtonStyle(active: model.lbDirection == d, tint: .teal, compact: true))
                                .font(.caption2)
                                .controlSize(.mini)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }

                PanelSectionLabel(title: "Schedule & Options")
                PanelFieldRow(title: "Sleep Timer") {
                    Picker("", selection: Binding(
                        get: { model.lbSleepMinutes },
                        set: { model.setLbSleepMinutes($0) }
                    )) {
                        ForEach([0, 1, 5, 10, 30, 60], id: \.self) { m in
                            Text(m == 0 ? L("Never") : L("%d min", m)).tag(m)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.mini)
                    .frame(width: 82)
                }

                HStack(spacing: 10) {
                    Toggle(isOn: Binding(
                        get: { model.lbShowOnSleepAC },
                        set: { on in model.applyIteLightBar(showOnSleepAC: on) }
                    )) {
                        Text("Show while sleeping on AC")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    Spacer(minLength: 0)
                    if let fw = model.lbFirmware {
                        Text(L("FW %@", fw))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }

                HStack(spacing: 8) {
                    Toggle(isOn: Binding(
                        get: { model.lbSaveToFlash },
                        set: { on in model.applyIteLightBar(saveToFlash: on) }
                    )) {
                        Text("Save to Light Bar Flash")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    var lbEffectChips: [LightingChip] {
        Ite8291LightBarEffect.allCases.map { e in
            LightingChip(id: "lb-\(e.rawValue)", title: e.title, selected: model.lbEffect == e) {
                model.applyIteLightBar(effect: e)
            }
        }
    }

    static let presetColors: [(LEDColor, Color)] = [
        (.white, .white), (.cyan, .cyan), (.blue, .blue),
        (.green, .green), (.orange, .orange), (.purple, .purple), (.red, .red),
    ]

    static let paletteSwatches: [(LEDColor, Color)] = [
        (.white, .white), (.red, .red), (.orange, .orange),
        (.green, .green), (.blue, .blue), (.purple, .purple),
    ]

    func iteColorDot(_ rgb: LEDColor, display: Color) -> some View {
        let selected = model.kbdBrightness > 0 && model.kbdColor == rgb &&
            (model.kbdIteMode == .solid || (model.kbdIteMode == .effect && model.kbdIteEffect == .breathing))
        return Button {
            if model.kbdIteMode == .effect && model.kbdIteEffect == .breathing {
                model.applyIteLighting(effect: .breathing, brightness: activeKbdBrightness, color: rgb)
            } else {
                model.applyIteLighting(mode: .solid, brightness: activeKbdBrightness, color: rgb)
            }
        } label: {
            Circle()
                .fill(display)
                .frame(width: 16, height: 16)
                .overlay(Circle().strokeBorder(selected ? Color.white : Color.primary.opacity(0.25), lineWidth: selected ? 2 : 0.7))
        }
        .buttonStyle(.plain)
    }

    func lbColorDot(_ rgb: LEDColor, display: Color) -> some View {
        let selected = model.lbEnabled && !model.lbMultiColor && model.lbColors.first == rgb
        return Button {
            model.setIteLightBarColor(rgb)
        } label: {
            Circle()
                .fill(display)
                .frame(width: 16, height: 16)
                .overlay(Circle().strokeBorder(selected ? Color.white : Color.primary.opacity(0.25), lineWidth: selected ? 2 : 0.7))
        }
        .buttonStyle(.plain)
    }

    func colorDot(_ rgb: LEDColor, display: Color) -> some View {
        let selected = model.kbdEffect == .staticColor && model.kbdColor == rgb && model.kbdLevel > 0
        return Button {
            let lvl = max(1, model.kbdLevel)
            model.applyKeyboardLighting(effect: .staticColor, level: lvl, color: rgb)
        } label: {
            Circle()
                .fill(display)
                .frame(width: 16, height: 16)
                .overlay(Circle().strokeBorder(selected ? Color.white : Color.primary.opacity(0.25), lineWidth: selected ? 2 : 0.7))
        }
        .buttonStyle(.plain)
    }

    func modeAccent(_ mode: PerformanceMode) -> Color {
        switch mode {
        case .office:   return .green
        case .balanced: return .blue
        case .turbo:    return .orange
        case .custom:   return .purple
        }
    }

    func fanAccent(_ mode: FanControlMode) -> Color {
        switch mode {
        case .auto:   return .blue
        case .boost:  return .red
        case .manual: return .cyan
        case .curve:  return .teal
        }
    }
}
