import SwiftUI
import AppKit
import MechrevoKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Set by the App so pending (debounced) preference writes are flushed on quit.
    static weak var model: ToolboxModel?
    /// Set by the App's menu-bar label once the SwiftUI scene graph is live, so the
    /// `--open-overview` QA argument can open the Hardware Overview window.
    static var openOverviewAction: (() -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        // One-shot preference flag is more reliable than `--args` when the app is
        // launched through LaunchServices (`open -a`).
        let defaults = UserDefaults.standard
        let qaOpenOverview = defaults.bool(forKey: "qaOpenOverview")
        if qaOpenOverview {
            defaults.removeObject(forKey: "qaOpenOverview")
        } else {
            defaults.removeObject(forKey: "qaOverviewTab")
        }
        if args.contains("--demo-hud") {
            HUD.shared.show(.performance(.turbo), seconds: 4)
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.5) { NSApp.terminate(nil) }
        }
        guard args.contains("--open-overview") || qaOpenOverview else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            AppDelegate.openOverviewAction?()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                NSApp.activate(ignoringOtherApps: true)
                // Window titles are localized ("Hardware Overview" / "硬件总览").
                let overview = NSApp.windows.first { w in
                    w.identifier?.rawValue == "overview"
                        || w.title == "Hardware Overview"
                        || w.title == "硬件总览"
                }
                overview?.makeKeyAndOrderFront(nil)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if Thread.isMainThread {
            MainActor.assumeIsolated { Self.model?.flushPreferences() }
        } else {
            DispatchQueue.main.sync { MainActor.assumeIsolated { Self.model?.flushPreferences() } }
        }
    }
}

enum MenuBarFanFormat: String, CaseIterable, Identifiable {
    case compact, rpm, duty
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .compact: return "Compact (2.2k/2.3k)"
        case .rpm:     return "Full RPM (2200/2286)"
        case .duty:    return "Duty (40%/40%)"
        }
    }
}

enum MenuBarLayoutStyle: String, CaseIterable, Identifiable {
    case stacked, singleRow
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .stacked:   return "Stacked (2 rows)"
        case .singleRow: return "Single row"
        }
    }
}

@main
struct MechrevoToolboxApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = ToolboxModel()

    @AppStorage("mbLayout") private var mbLayoutRaw = MenuBarLayoutStyle.stacked.rawValue
    @AppStorage("mbShowModeText") private var mbShowModeText = false
    @AppStorage("mbShowCPU") private var mbShowCPU = true
    @AppStorage("mbShowGPU") private var mbShowGPU = true
    @AppStorage("mbShowFans") private var mbShowFans = true
    @AppStorage("mbFanFormat") private var mbFanFormatRaw = MenuBarFanFormat.compact.rawValue
    @Environment(\.openWindow) private var openWindow

    private var fanFormat: MenuBarFanFormat {
        MenuBarFanFormat(rawValue: mbFanFormatRaw) ?? .compact
    }

    private var layoutStyle: MenuBarLayoutStyle {
        MenuBarLayoutStyle(rawValue: mbLayoutRaw) ?? .stacked
    }

    var body: some Scene {
        MenuBarExtra {
            ToolboxView()
                .environmentObject(model)
        } label: {
            menuBarLabel
                .onAppear {
                    AppDelegate.model = model
                    let open = openWindow
                    AppDelegate.openOverviewAction = { open(id: "overview") }
                }
        }
        .menuBarExtraStyle(.window)

        Window("Fan & Power Control", id: "tuning") {
            FanControlWindow()
                .environmentObject(model)
        }
        .windowResizability(.contentSize)

        Window("Hardware Overview", id: "overview") {
            HardwareOverviewWindow()
                .environmentObject(model)
        }
        .windowResizability(.contentSize)

        Settings {
            SettingsView()
                .environmentObject(model)
        }
    }

    @ViewBuilder
    private var menuBarLabel: some View {
        let spec = buildMenuBarSpec()
        if let img = MenuBarRenderer.render(spec: spec) {
            Image(nsImage: img)
                .accessibilityLabel("Mechrevo Toolbox, \(model.state.performanceMode.title)")
        } else {
            Image(systemName: model.driverConnected ? model.state.performanceMode.symbol : "laptopcomputer")
                .accessibilityLabel("Mechrevo Toolbox, \(model.state.performanceMode.title)")
        }
    }

    private func buildMenuBarSpec() -> MenuBarSpec {
        guard model.driverConnected else {
            return MenuBarSpec(
                layout: layoutStyle,
                modeSymbol: "laptopcomputer",
                modeText: nil,
                boostActive: false,
                cpuTemp: nil,
                gpuTemp: nil,
                fan1Text: nil,
                fan2Text: nil
            )
        }

        let s = model.state.sensors
        let cpuText = mbShowCPU ? s.cpuTempC.map { "\($0)°" } : nil
        let gpuText = (mbShowGPU && (s.gpuTempC ?? 0) > 0) ? s.gpuTempC.map { "\($0)°" } : nil
        let (f1, f2): (String?, String?) = mbShowFans ? formatFanPair(s) : (nil, nil)

        return MenuBarSpec(
            layout: layoutStyle,
            modeSymbol: model.state.fanBoost ? "wind" : model.state.performanceMode.symbol,
            modeText: mbShowModeText ? shortModeTitle() : nil,
            boostActive: model.state.fanBoost,
            cpuTemp: cpuText,
            gpuTemp: gpuText,
            fan1Text: f1,
            fan2Text: f2
        )
    }

    private func shortModeTitle() -> String {
        if model.state.fanBoost { return L("ModeShort.boost") }
        switch model.state.performanceMode {
        case .office:   return L("ModeShort.office")
        case .balanced: return L("ModeShort.balanced")
        case .turbo:    return L("ModeShort.turbo")
        case .custom:   return L("ModeShort.custom")
        }
    }

    private func formatFanPair(_ s: Sensors) -> (String?, String?) {
        switch fanFormat {
        case .compact:
            let a = s.cpuFanRPM.map { $0 == 0 ? "0" : String(format: "%.1fk", Double($0) / 1000.0) }
            let b = s.gpuFanRPM.map { $0 == 0 ? "0" : String(format: "%.1fk", Double($0) / 1000.0) }
            return (a, b)
        case .rpm:
            let a = s.cpuFanRPM.map { "\($0)" }
            let b = s.gpuFanRPM.map { "\($0)" }
            return (a, b)
        case .duty:
            let a = s.cpuFanDutyPercent.map { "\($0)%" }
            let b = s.gpuFanDutyPercent.map { "\($0)%" }
            return (a, b)
        }
    }
}

private struct MenuBarSpec {
    let layout: MenuBarLayoutStyle
    let modeSymbol: String
    let modeText: String?
    let boostActive: Bool
    let cpuTemp: String?
    let gpuTemp: String?
    let fan1Text: String?
    let fan2Text: String?
}

/// Renders an iStat Menus / Stats-inspired compact template NSImage (`isTemplate = true`) for the
/// macOS menu bar. Adapts natively to light/dark menu bars, wallpapers, and active highlights.
private enum MenuBarRenderer {
    private static let height: CGFloat = 22

    /// Small cache so re-rendering an identical spec (SwiftUI body re-evaluation on every
    /// @Published change) reuses the NSImage instead of rasterizing the symbol glyphs again.
    private static var cache: [String: NSImage] = [:]
    private static var cacheOrder: [String] = []
    private static let cacheLimit = 96

    private static func cacheInsert(_ key: String, _ image: NSImage) {
        if cache[key] == nil { cacheOrder.append(key) }
        cache[key] = image
        // Evict oldest entries so RPM/temperature churn cannot grow the map forever.
        while cacheOrder.count > cacheLimit {
            let old = cacheOrder.removeFirst()
            cache.removeValue(forKey: old)
        }
    }

    private static func cacheKey(_ spec: MenuBarSpec) -> String {
        [
            spec.layout.rawValue, spec.modeSymbol, spec.modeText ?? "-",
            spec.boostActive ? "1" : "0",
            spec.cpuTemp ?? "-", spec.gpuTemp ?? "-",
            spec.fan1Text ?? "-", spec.fan2Text ?? "-",
        ].joined(separator: "|")
    }

    static func render(spec: MenuBarSpec) -> NSImage? {
        let key = cacheKey(spec)
        if let hit = cache[key] { return hit }
        let img: NSImage?
        switch spec.layout {
        case .stacked:   img = renderStacked(spec)
        case .singleRow: img = renderSingleRow(spec)
        }
        if let img { cacheInsert(key, img) }
        return img
    }

    // MARK: - Compact 2-Row Stacked Style (Default)
    // Layout: [ModeBadge]  C 59°  |  [fan] 2.0k
    //                      G 49°  |        2.1k
    private static func renderStacked(_ spec: MenuBarSpec) -> NSImage? {
        let badgeSize: CGFloat = 16.5
        let modeGlyphCfg = NSImage.SymbolConfiguration(pointSize: 10.0, weight: .semibold)
        let fanIconCfg   = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .medium)

        let modeIcon = (NSImage(systemSymbolName: spec.modeSymbol, accessibilityDescription: nil)
            ?? NSImage(systemSymbolName: "gauge", accessibilityDescription: nil))?
            .withSymbolConfiguration(modeGlyphCfg)
        let fanIcon = (NSImage(systemSymbolName: "fan.fill", accessibilityDescription: nil)
            ?? NSImage(systemSymbolName: "fanblades.fill", accessibilityDescription: nil))?
            .withSymbolConfiguration(fanIconCfg)

        let modeTextFont = NSFont.systemFont(ofSize: 11, weight: .medium)
        let tagFont      = NSFont.systemFont(ofSize: 8.0, weight: .bold)
        let valFont      = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .semibold)
        let singleFont   = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)

        let primaryAttrs: [NSAttributedString.Key: Any] = [
            .font: valFont, .foregroundColor: NSColor.black
        ]
        let singleAttrs: [NSAttributedString.Key: Any] = [
            .font: singleFont, .foregroundColor: NSColor.black
        ]
        let tagAttrs: [NSAttributedString.Key: Any] = [
            .font: tagFont, .foregroundColor: NSColor.black.withAlphaComponent(0.62)
        ]
        let modeTextAttrs: [NSAttributedString.Key: Any] = [
            .font: modeTextFont, .foregroundColor: NSColor.black
        ]

        let modeAttr = spec.modeText.map { NSAttributedString(string: $0, attributes: modeTextAttrs) }
        let hasTemp = (spec.cpuTemp != nil || spec.gpuTemp != nil)
        let hasBothTemps = (spec.cpuTemp != nil && spec.gpuTemp != nil)
        let hasFans = (spec.fan1Text != nil || spec.fan2Text != nil)
        let hasBothFans = (spec.fan1Text != nil && spec.fan2Text != nil)

        // Measure temperature block
        let cTag = NSAttributedString(string: "C", attributes: tagAttrs)
        let gTag = NSAttributedString(string: "G", attributes: tagAttrs)
        let tagColW = ceil(max(cTag.size().width, gTag.size().width))

        let cpuValAttr = spec.cpuTemp.map { NSAttributedString(string: $0, attributes: hasBothTemps ? primaryAttrs : singleAttrs) }
        let gpuValAttr = spec.gpuTemp.map { NSAttributedString(string: $0, attributes: hasBothTemps ? primaryAttrs : singleAttrs) }
        let tempValW: CGFloat = {
            if hasBothTemps {
                // Keep a stable minimum width for 2-digit temps ("88°") to eliminate menu bar jitter.
                let minW = ceil(NSAttributedString(string: "88°", attributes: primaryAttrs).size().width)
                return max(minW, ceil(cpuValAttr?.size().width ?? 0), ceil(gpuValAttr?.size().width ?? 0))
            }
            return ceil(max(cpuValAttr?.size().width ?? 0, gpuValAttr?.size().width ?? 0))
        }()
        let tempBlockW: CGFloat = hasTemp ? (hasBothTemps ? (tagColW + 2.5 + tempValW) : tempValW) : 0

        // Measure fan block
        let f1Attr = spec.fan1Text.map { NSAttributedString(string: $0, attributes: hasBothFans ? primaryAttrs : singleAttrs) }
        let f2Attr = spec.fan2Text.map { NSAttributedString(string: $0, attributes: hasBothFans ? primaryAttrs : singleAttrs) }
        let fanIconW = fanIcon?.size.width ?? 0
        let fanValW: CGFloat = {
            if hasBothFans {
                let sample = (spec.fan1Text?.count ?? 0) >= 4 ? "8.8k" : "88%"
                let minW = ceil(NSAttributedString(string: sample, attributes: primaryAttrs).size().width)
                return max(minW, ceil(f1Attr?.size().width ?? 0), ceil(f2Attr?.size().width ?? 0))
            }
            return ceil(max(f1Attr?.size().width ?? 0, f2Attr?.size().width ?? 0))
        }()
        let fanBlockW: CGFloat = hasFans ? (fanIconW + 2.5 + fanValW) : 0

        // Compute total width
        var totalW: CGFloat = 1 + badgeSize
        if let m = modeAttr { totalW += 3.5 + ceil(m.size().width) }
        if hasTemp { totalW += 5.5 + tempBlockW }
        if hasTemp && hasFans { totalW += 6.5 } // subtle hairline separator + breathing room
        else if hasFans { totalW += 5.5 }
        if hasFans { totalW += fanBlockW }
        totalW = max(20, ceil(totalW) + 1.5)

        let image = NSImage(size: NSSize(width: totalW, height: height), flipped: false) { _ in
            var x: CGFloat = 1

            // 1. Refined rounded-square Performance Mode badge
            let badgeRect = NSRect(x: x, y: (height - badgeSize) / 2.0, width: badgeSize, height: badgeSize)
            let badgePath = NSBezierPath(roundedRect: badgeRect, xRadius: 4.5, yRadius: 4.5)
            let fitBadgeIcon: (NSImage) -> NSRect = { icon in
                let maxSide: CGFloat = 11.8
                let scale = min(1.0, maxSide / max(icon.size.width, icon.size.height, 1.0))
                let w = icon.size.width * scale
                let h = icon.size.height * scale
                return NSRect(x: badgeRect.midX - w / 2.0, y: badgeRect.midY - h / 2.0, width: w, height: h)
            }
            if spec.boostActive {
                // Solid inverted pill when Max Fan Boost is active
                NSColor.black.withAlphaComponent(0.92).setFill()
                badgePath.fill()
                if let icon = modeIcon {
                    icon.draw(in: fitBadgeIcon(icon), from: .zero, operation: .destinationOut, fraction: 1.0)
                }
            } else {
                NSColor.black.withAlphaComponent(0.11).setFill()
                badgePath.fill()
                NSColor.black.withAlphaComponent(0.55).setStroke()
                badgePath.lineWidth = 1.05
                badgePath.stroke()
                if let icon = modeIcon {
                    icon.draw(in: fitBadgeIcon(icon), from: .zero, operation: .sourceOver, fraction: 1.0)
                }
            }
            x += badgeSize

            if let m = modeAttr {
                x += 3.5
                m.draw(at: NSPoint(x: x, y: (height - m.size().height) / 2.0))
                x += ceil(m.size().width)
            }

            let topY: CGFloat = 10.3
            let botY: CGFloat = 0.5

            // 2. Temperature block (2 stacked rows: C top, G bottom)
            if hasTemp {
                x += 5.5
                if hasBothTemps, let cpu = cpuValAttr, let gpu = gpuValAttr {
                    cTag.draw(at: NSPoint(x: x, y: topY + 0.8))
                    gTag.draw(at: NSPoint(x: x, y: botY + 0.8))
                    let valRight = x + tagColW + 2.5 + tempValW
                    cpu.draw(at: NSPoint(x: valRight - cpu.size().width, y: topY))
                    gpu.draw(at: NSPoint(x: valRight - gpu.size().width, y: botY))
                } else if let solo = cpuValAttr ?? gpuValAttr {
                    solo.draw(at: NSPoint(x: x, y: (height - solo.size().height) / 2.0))
                }
                x += tempBlockW
            }

            // Subtle hairline divider between temperatures and fans
            if hasTemp && hasFans {
                x += 3.0
                NSColor.black.withAlphaComponent(0.28).setFill()
                NSRect(x: x, y: 4.5, width: 0.75, height: 13.0).fill()
                x += 3.5
            } else if hasFans {
                x += 5.5
            }

            // 3. Fan block (centered crisp fan icon + 2 stacked right-aligned fan speeds)
            if hasFans {
                if let icon = fanIcon {
                    let iy = (height - icon.size.height) / 2.0
                    icon.draw(in: NSRect(x: x, y: iy, width: icon.size.width, height: icon.size.height),
                              from: .zero, operation: .sourceOver, fraction: 0.92)
                    x += icon.size.width + 2.5
                }
                if hasBothFans, let f1 = f1Attr, let f2 = f2Attr {
                    let valRight = x + fanValW
                    f1.draw(at: NSPoint(x: valRight - f1.size().width, y: topY))
                    f2.draw(at: NSPoint(x: valRight - f2.size().width, y: botY))
                } else if let solo = f1Attr ?? f2Attr {
                    solo.draw(at: NSPoint(x: x, y: (height - solo.size().height) / 2.0))
                }
            }

            return true
        }
        image.isTemplate = true
        return image
    }

    // MARK: - Single-Row Alternative Style
    private static func renderSingleRow(_ spec: MenuBarSpec) -> NSImage? {
        let iconGap: CGFloat = 3
        let itemGap: CGFloat = 7
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        let symConfig = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .medium)

        var entries: [(icon: NSImage?, text: NSAttributedString?)] = []
        let modeIcon = (NSImage(systemSymbolName: spec.modeSymbol, accessibilityDescription: nil)
            ?? NSImage(systemSymbolName: "gauge", accessibilityDescription: nil))?
            .withSymbolConfiguration(symConfig)
        entries.append((modeIcon, spec.modeText.map { NSAttributedString(string: $0, attributes: attrs) }))

        if let c = spec.cpuTemp, let g = spec.gpuTemp {
            let ic = NSImage(systemSymbolName: "thermometer.medium", accessibilityDescription: nil)?.withSymbolConfiguration(symConfig)
            entries.append((ic, NSAttributedString(string: "\(c)/\(g)", attributes: attrs)))
        } else if let solo = spec.cpuTemp ?? spec.gpuTemp {
            let ic = NSImage(systemSymbolName: "cpu", accessibilityDescription: nil)?.withSymbolConfiguration(symConfig)
            entries.append((ic, NSAttributedString(string: solo, attributes: attrs)))
        }

        if let f1 = spec.fan1Text {
            let ic = (NSImage(systemSymbolName: "fan.fill", accessibilityDescription: nil)
                ?? NSImage(systemSymbolName: "fanblades.fill", accessibilityDescription: nil))?
                .withSymbolConfiguration(symConfig)
            let txt = spec.fan2Text.map { "\(f1)/\($0)" } ?? f1
            entries.append((ic, NSAttributedString(string: txt, attributes: attrs)))
        }

        let contentW = entries.enumerated().reduce(CGFloat(0)) { acc, pair in
            let (i, e) = pair
            let iw = e.icon?.size.width ?? 0
            let tw = e.text.map { ceil($0.size().width) } ?? 0
            let gap = (e.icon != nil && e.text != nil) ? iconGap : 0
            return acc + (i > 0 ? itemGap : 0) + iw + gap + tw
        }
        let totalW = max(18, ceil(contentW) + 2)

        let image = NSImage(size: NSSize(width: totalW, height: height), flipped: false) { _ in
            var x: CGFloat = 1
            for (i, e) in entries.enumerated() {
                if i > 0 { x += itemGap }
                if let icon = e.icon {
                    let iy = (height - icon.size.height) / 2.0
                    icon.draw(in: NSRect(x: x, y: iy, width: icon.size.width, height: icon.size.height),
                              from: .zero, operation: .sourceOver, fraction: 1.0)
                    x += icon.size.width
                    if e.text != nil { x += iconGap }
                }
                if let t = e.text {
                    t.draw(at: NSPoint(x: x, y: (height - t.size().height) / 2.0))
                    x += ceil(t.size().width)
                }
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

private enum PanelTab: String, CaseIterable, Identifiable {
    case performance, lighting, cooler
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .performance: return "Performance"
        case .lighting:    return "Lighting"
        case .cooler:      return "Cooler"
        }
    }

    var symbol: String {
        switch self {
        case .performance: return "gauge.with.dots.needle.67percent"
        case .lighting:    return "light.beacon.max"
        case .cooler:      return "snowflake"
        }
    }
}

/// Primary menu bar control island in macOS 26 Tahoe Liquid Glass style.
struct ToolboxView: View {
    @EnvironmentObject var model: ToolboxModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(PanelAppearance.key) private var appearanceRaw = PanelAppearance.auto.rawValue
    @State private var activeTab: PanelTab = .performance
    @State private var paletteEditorExpanded = false
    @State private var kbdProfileSlot = 1
    @State private var lbPaletteSlot = 1
    @State private var lbPaletteExpanded = false
    @State private var coolerLightExpanded = false

    private var appearance: PanelAppearance { PanelAppearance(rawValue: appearanceRaw) ?? .auto }
    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }
    /// Keyboard brightness to use when turning lights on or switching modes from an off state.
    private var activeKbdBrightness: Int {
        model.kbdBrightness > 0 ? model.kbdBrightness : 25
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            header
            tabBar
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 10) {
                    if let err = model.driverError {
                        driverWarningCard(err)
                    }
                    switch activeTab {
                    case .performance:
                        performanceCard
                        fanControlCard
                    case .lighting:
                        keyboardCard
                        if model.capabilities.supportsLightBar {
                            lightBarCard
                        }
                    case .cooler:
                        coolerCard
                    }
                    if let err = model.lastError {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 4)
                    }
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 1)
            }
            .frame(height: scrollHeight)
            footer
        }
        .padding(14)
        .frame(width: 368)
        .background(PanelGlassBackground(cornerRadius: panelCornerRadius, appearance: appearance).equatable())
        .panelAppearance(appearance)
        .onAppear {
            model.setPanelVisible(true)
            model.refresh()
        }
        .onDisappear { model.setPanelVisible(false) }
    }

    /// Adapt the popover height to the active tab so short tabs don't leave a large
    /// empty void and the whole panel stays comfortably inside smaller displays.
    private var scrollHeight: CGFloat {
        switch activeTab {
        case .performance: return 494
        case .lighting:    return 548
        case .cooler:      return coolerActiveOrBusy ? 548 : 300
        }
    }

    private var tabBar: some View {
        Picker("", selection: $activeTab) {
            ForEach(PanelTab.allCases) { tab in
                Label(tab.title, systemImage: tab.symbol).tag(tab)
            }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            Text("Mechrevo Toolbox").font(.headline)
            if model.driverConnected {
                Text(verbatim: "v" + appVersion)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            } else {
                Text("Driver Offline")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.orange)
            }
            Spacer(minLength: 6)
            Button {
                openOverviewWindow()
            } label: {
                Image(systemName: "waveform.path.ecg.rectangle")
            }
            .buttonStyle(PanelCircleButtonStyle())
            .help(L("Hardware Overview"))
            .accessibilityLabel(Text(L("Hardware Overview")))
        }
        .padding(.horizontal, 4)
    }

    private func driverWarningCard(_ message: String) -> some View {
        PanelCard {
            Label(message, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Text("Add MechrevoEC.kext to EFI/OC/Kexts and reboot.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Retry") { model.connectAndStart() }
                    .buttonStyle(PanelPillButtonStyle())
            }
        }
    }

    // MARK: - Performance Mode & Live Sensors Card

    private var performanceCard: some View {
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
                                   lines: temperatureLines, color: .red)
                        sensorTile(title: L("Fans"), symbol: "fan.fill",
                                   lines: fanLines, color: .teal)
                    }
                    powerGaugeTile
                }
            }
        }
    }

    // MARK: - Live whole-machine power gauge

    private var powerGaugeTile: some View {
        let pl1 = model.customProfile.pl1Watts
        let pl2 = model.customProfile.pl2Watts
        let pl4 = model.customProfile.pl4Watts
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
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Image(systemName: "bolt.fill")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                Text(L("Power")).font(.caption2).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if let aw = model.battery?.adapterWatts {
                    Text("\(L("Adapter")) \(aw) W")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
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
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(PanelInk(scheme: colorScheme)(0.045))
        )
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

    private func powerMeterRow(label: String, watts: Int, scale: Double, color: Color) -> some View {
        meterRow(
            label: label,
            valueText: watts > 0 ? "\(watts)W" : "—",
            fraction: watts > 0 ? min(1, Double(watts) / scale) : 0,
            color: color
        )
    }

    private func meterRow(label: String, valueText: String, fraction: Double, color: Color) -> some View {
        HStack(spacing: 5) {
            Text(label)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.tertiary)
                .frame(width: 34, alignment: .leading)
                .lineLimit(1)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(PanelInk(scheme: colorScheme)(0.09))
                    Capsule()
                        .fill(color.opacity(0.85))
                        .frame(width: max(0, geo.size.width * fraction))
                }
                .clipShape(Capsule())
            }
            .frame(height: 5)
            Text(verbatim: valueText)
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.primary)
                .frame(width: 46, alignment: .trailing)
                .lineLimit(1)
        }
    }

    private var temperatureLines: [String] {
        var lines: [String] = []
        if let cpu = model.state.sensors.cpuTempC { lines.append("CPU \(cpu)°C") }
        if let gpu = model.state.sensors.gpuTempC, gpu > 0 { lines.append("GPU \(gpu)°C") }
        return lines.isEmpty ? ["—"] : lines
    }

    private var fanLines: [String] {
        let f1 = formatRpm(model.state.sensors.cpuFanRPM)
        let f2 = formatRpm(model.state.sensors.gpuFanRPM)
        var lines = ["CPU \(f1)", "GPU \(f2)"]
        if let d1 = model.state.sensors.cpuFanDutyPercent {
            lines.append("\(L("Fan Duty")) \(d1)%")
        }
        return lines
    }

    private func sensorTile(title: String, symbol: String, lines: [String], color: Color) -> some View {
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
                .fill(PanelInk(scheme: colorScheme)(0.045))
        )
    }

    // MARK: - Fan Control Card

    private var fanControlCard: some View {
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

    // MARK: - Keyboard Backlight & Quick Switches Card

    private var keyboardCard: some View {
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
                    HStack(spacing: 7) {
                        colorDot(.white, display: .white)
                        colorDot(.cyan, display: .cyan)
                        colorDot(.blue, display: .blue)
                        colorDot(.green, display: .green)
                        colorDot(.orange, display: .orange)
                        colorDot(.purple, display: .purple)
                        colorDot(.red, display: .red)
                        Spacer()
                        Button("Rainbow") {
                            let lvl = max(1, model.kbdLevel)
                            model.applyKeyboardLighting(effect: .rainbow, level: lvl)
                        }
                        .buttonStyle(PanelPillButtonStyle(
                            active: model.kbdEffect == .rainbow && model.kbdLevel > 0,
                            tint: .purple
                        ))
                    }
                }
            }
        }
    }

    // MARK: - ITE 8291 Rich Keyboard Lighting Controls

    private var iteLightingControls: some View {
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

    private var kbdEffectChips: [LightingChip] {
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
    private var iteEffectControls: some View {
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
    private var iteSolidControls: some View {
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
    private var itePerKeyControls: some View {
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
    private var iteProfileControls: some View {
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

    private func kbdProfileExists(_ slot: Int) -> Bool {
        model.kbdProfiles.indices.contains(slot - 1) && model.kbdProfiles[slot - 1] != nil
    }

    private func kbdProfileTitle(_ slot: Int) -> String {
        kbdProfileExists(slot) ? L("Slot %d", slot) : L("Slot %d (empty)", slot)
    }

    // Write-to-flash + firmware version (single line, no label wrapping at 368 pt)
    private var iteFlashControls: some View {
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
    private var itePaletteEditor: some View {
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

    private var lightBarCard: some View {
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

    private var lbEffectChips: [LightingChip] {
        Ite8291LightBarEffect.allCases.map { e in
            LightingChip(id: "lb-\(e.rawValue)", title: e.title, selected: model.lbEffect == e) {
                model.applyIteLightBar(effect: e)
            }
        }
    }

    // MARK: - External Water Cooler Card

    private var coolerActiveOrBusy: Bool {
        model.coolerState.isReady || model.coolerState.isBusy
    }

    private var coolerStatusText: String {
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

    private var coolerFanSummary: String {
        if model.coolerFanIsAuto { return "\(L("Auto")) · \(model.coolerFanEffectiveDuty)%" }
        return "\(model.coolerFanEffectiveDuty)%"
    }

    private var coolerPumpSummary: String {
        if model.coolerPumpProfile == .off { return L("Off") }
        let duty = "\(model.coolerPumpEffectiveDuty)%"
        if model.coolerPumpIsAuto { return "\(L("Auto")) · \(duty)" }
        if let v = model.coolerPumpGearVoltage { return "\(duty) · \(v)" }
        return duty
    }

    private var coolerSummaryText: String {
        guard model.coolerState.isReady else { return coolerStatusText }
        return "\(L("Connected")) · \(L("Pump")) \(coolerPumpSummary) · \(L("Fan")) \(coolerFanSummary)"
    }

    /// Inline auto-tier ladder: shows the live gear, and when the next threshold kicks in.
    @ViewBuilder
    private var coolerPumpTierHints: some View {
        if model.coolerPumpIsAuto {
            HStack(spacing: 4) {
                autoTierChip(L("45%"), active: model.coolerAutoPumpDuty < 100)
                Image(systemName: "arrow.right").font(.system(size: 8)).foregroundStyle(.tertiary)
                autoTierChip(L("Max"), active: model.coolerAutoPumpDuty >= 100)
                Spacer(minLength: 0)
                if let step = model.coolerNextAutoPumpStep {
                    Text(String(format: L("Next: %d °C → %d%%"), step.thresholdC, step.duty))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    @ViewBuilder
    private var coolerFanTierHints: some View {
        if model.coolerFanIsAuto {
            HStack(spacing: 3) {
                ForEach(Array(ToolboxModel.coolerFanGears.enumerated()), id: \.offset) { _, gear in
                    autoTierChip("\(gear)%", active: model.coolerAutoFanDuty == gear)
                }
                Spacer(minLength: 0)
                if let step = model.coolerNextAutoFanStep {
                    Text(String(format: L("Next: %d °C → %d%%"), step.thresholdC, step.duty))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }

    private func autoTierChip(_ text: String, active: Bool) -> some View {
        Text(text)
            .font(.system(size: 9, weight: active ? .semibold : .regular).monospacedDigit())
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(Capsule().fill(active ? Color.blue.opacity(0.22) : Color.primary.opacity(0.05)))
            .foregroundStyle(active ? Color.primary : Color.secondary)
    }

    private var coolerCard: some View {
        PanelCard {
            PanelRow(
                title: "Water Cooler",
                subtitle: "External liquid cooling (BLE)",
                symbol: "snowflake",
                color: .blue
            ) {
                HStack(spacing: 6) {
                    Text(coolerSummaryText)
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
                HStack(spacing: 7) {
                    Image(systemName: model.coolerFlowFaultConfirmed
                          ? "exclamationmark.triangle.fill"
                          : (model.coolerMeterOK == true ? "checkmark.circle.fill" : "questionmark.circle"))
                        .foregroundStyle(model.coolerFlowFaultConfirmed
                                         ? Color.red
                                         : (model.coolerMeterOK == true ? Color.green : Color.secondary))
                    Text(model.coolerFlowFaultConfirmed
                         ? L("Flow Fault")
                         : (model.coolerMeterOK == true ? L("Flow OK") : L("Checking flow…")))
                        .font(.caption.weight(.medium))
                    Spacer(minLength: 0)
                    if let fw = model.coolerFirmware {
                        Text(L("FW %@", fw))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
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
                    .frame(width: 118)
                }

                PanelDivider()
                PanelSectionLabel(title: "Speeds")

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(L("Pump Speed")).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button(L("Auto")) {
                            model.setCoolerPumpAuto(!model.coolerPumpIsAuto)
                        }
                        .buttonStyle(PanelPillButtonStyle(active: model.coolerPumpIsAuto, tint: .blue))
                        .help(L("Auto switches to Max above 76 °C"))
                    }
                    HStack(spacing: 6) {
                        Slider(value: Binding(
                            get: { Double(model.coolerPumpEffectiveDuty) },
                            set: { model.applyCoolerPumpCustom(duty: Int($0.rounded())) }
                        ), in: 0...100, step: 5)
                        .controlSize(.mini)
                        Text("\(model.coolerPumpEffectiveDuty)%")
                            .font(.caption2.monospacedDigit())
                            .frame(width: 34, alignment: .trailing)
                        Picker("", selection: Binding(
                            get: { model.coolerPumpCustomVoltage },
                            set: { model.applyCoolerPumpCustom(voltage: $0) }
                        )) {
                            ForEach(CoolerPumpVoltage.allCases) { v in
                                Text(v.title).tag(v)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .controlSize(.mini)
                        .frame(width: 56)
                    }
                    coolerPumpTierHints
                    Text(model.coolerPumpIsAuto
                         ? L("Auto switches to Max above 76 °C")
                         : L("Stepless pump duty 0–100% (0x1C frame: voltage rail + duty)."))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(L("Fan Speed")).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button(L("Auto")) {
                            model.setCoolerFanAuto(!model.coolerFanIsAuto)
                        }
                        .buttonStyle(PanelPillButtonStyle(active: model.coolerFanIsAuto, tint: .blue))
                        .help(L("Auto steps 40 / 50 / 60 / 90 / 100% at 43 / 56 / 69 / 81 °C"))
                    }
                    HStack(spacing: 6) {
                        Slider(value: Binding(
                            get: { Double(model.coolerFanEffectiveDuty) },
                            set: { model.applyCoolerFanCustom(duty: Int($0.rounded())) }
                        ), in: 0...100, step: 5)
                        .controlSize(.mini)
                        Text("\(model.coolerFanEffectiveDuty)%")
                            .font(.caption2.monospacedDigit())
                            .frame(width: 34, alignment: .trailing)
                    }
                    coolerFanTierHints
                    Text(model.coolerFanIsAuto
                         ? L("Auto steps 40 / 50 / 60 / 90 / 100% at 43 / 56 / 69 / 81 °C")
                         : L("Stepless fan duty 0–100% (sent as duty byte 0x1B)."))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }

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

                PanelDivider()
                PanelSectionLabel(title: "Actions")

                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3),
                    alignment: .leading,
                    spacing: 6
                ) {
                    coolerActionButton(model.coolerPriming ? L("Stop Filling") : L("Fill Water")) {
                        if model.coolerPriming { model.coolerStopPriming() } else { model.coolerStartPriming() }
                    }
                    coolerActionButton(L("Sleep")) { model.coolerSleep() }
                    coolerActionButton(L("Line-Off")) { model.coolerLineOff() }
                    coolerActionButton(L("Pump Off")) { model.applyCoolerPumpProfile(.off) }
                    coolerActionButton(L("Reset")) { model.coolerReset() }
                }
                .font(.caption2)
                .controlSize(.mini)

                HStack {
                    if let name = model.coolerName {
                        Text(verbatim: name)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 0)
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

    private static let presetColors: [(LEDColor, Color)] = [
        (.white, .white), (.cyan, .cyan), (.blue, .blue),
        (.green, .green), (.orange, .orange), (.purple, .purple), (.red, .red),
    ]

    private static let paletteSwatches: [(LEDColor, Color)] = [
        (.white, .white), (.red, .red), (.orange, .orange),
        (.green, .green), (.blue, .blue), (.purple, .purple),
    ]

    private func iteColorDot(_ rgb: LEDColor, display: Color) -> some View {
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

    private func lbColorDot(_ rgb: LEDColor, display: Color) -> some View {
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

    private func colorDot(_ rgb: LEDColor, display: Color) -> some View {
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

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 8) {
            // Icon-only circles keep the footer inside the 368 pt panel width even in
            // the longest localization (Chinese labels + battery capsule).
            Button {
                openTuningWindow()
            } label: {
                Image(systemName: "slider.horizontal.3")
            }
            .buttonStyle(PanelCircleButtonStyle())
            .help(L("Fan & Power"))
            .accessibilityLabel(Text("Fan & Power"))

            if model.driverConnected {
                Button {
                    let next = model.state.chargeLimitPercent < 100 ? 100 : 80
                    model.setBatteryChargeLimit(next)
                } label: {
                    Label(
                        model.state.chargeLimitPercent < 100 ? "\(model.state.chargeLimitPercent)%" : "100%",
                        systemImage: model.state.chargeLimitPercent < 100 ? "battery.75percent" : "battery.100percent"
                    )
                    .fixedSize()
                }
                .buttonStyle(PanelCapsuleButtonStyle())
                .help(L("Toggle 80% battery conservation limit"))
            }

            Spacer(minLength: 6)

            Group {
                OpenSettingsButton()
                Button { NSApplication.shared.terminate(nil) } label: {
                    Image(systemName: "power")
                }
                .help(L("Quit"))
                .accessibilityLabel(Text("Quit"))
            }
            .buttonStyle(PanelCircleButtonStyle())
        }
        .padding(.horizontal, 4)
    }

    // MARK: - Helpers

    private func openTuningWindow() {
        NSApp.windows.first { $0.className.contains("MenuBarExtra") }?.close()
        openWindow(id: "tuning")
        NSApp.activate(ignoringOtherApps: true)
    }

    private func openOverviewWindow() {
        NSApp.windows.first { $0.className.contains("MenuBarExtra") }?.close()
        openWindow(id: "overview")
        NSApp.activate(ignoringOtherApps: true)
    }

    private func formatRpm(_ rpm: Int?) -> String {
        guard let rpm else { return "—" }
        return rpm == 0 ? L("FanOff") : rpm.formatted(.number.grouping(.automatic)) + " " + L("rpm")
    }

    private func coolerActionButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(PanelPillButtonStyle(compact: true))
            .frame(maxWidth: .infinity)
    }

    private func coolerStatusRing(title: String, duty: Int, tint: Color) -> some View {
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

    private func coolerTankToggle(_ title: String, on: Bool, onChange: @escaping (Bool) -> Void) -> some View {
        Toggle(isOn: Binding(get: { on }, set: onChange)) {
            Text(title).font(.caption2)
        }
        .toggleStyle(.checkbox)
        .controlSize(.mini)
    }

    private func coolerTankRGBSlider(title: String, value: UInt8, onChange: @escaping (UInt8) -> Void) -> some View {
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

    private func modeAccent(_ mode: PerformanceMode) -> Color {
        switch mode {
        case .office:   return .green
        case .balanced: return .blue
        case .turbo:    return .orange
        case .custom:   return .purple
        }
    }

    private func fanAccent(_ mode: FanControlMode) -> Color {
        switch mode {
        case .auto:   return .blue
        case .boost:  return .red
        case .manual: return .cyan
        case .curve:  return .teal
        }
    }
}

// MARK: - Windows-style lighting effect chips

private struct LightingChip: Identifiable {
    let id: String
    let title: String
    let selected: Bool
    let action: () -> Void
}

private func lightingChipGrid(_ chips: [LightingChip], perRow: Int = 3) -> some View {
    LazyVGrid(
        columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 5), count: perRow),
        alignment: .leading,
        spacing: 5
    ) {
        ForEach(chips) { chip in
            Button { chip.action() } label: {
                Text(chip.title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PanelPillButtonStyle(active: chip.selected, tint: .indigo, compact: true))
            .font(.caption2)
            .controlSize(.mini)
        }
    }
}

// MARK: - Software Q-Key lamp
/// Mirrors the physical mode-key LED colour in the panel. The real LED is wired to
/// EC firmware on this model and cannot be driven at runtime from macOS, so this
/// dot is the reliable visual indicator of the selected performance mode.
private struct ModeLampIndicator: View {
    let mode: PerformanceMode
    var enabled: Bool = true

    private var lamp: Color {
        switch mode {
        case .office:   return .green
        case .balanced: return .blue
        case .turbo:    return .purple
        case .custom:   return .white
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            Text("Q-Key Lamp").font(.caption2).foregroundStyle(.secondary)
            ZStack {
                if enabled {
                    Circle().fill(lamp)
                } else {
                    Circle().fill(Color.gray.opacity(0.35))
                }
            }
            .frame(width: 9, height: 9)
                .overlay(
                    Circle().strokeBorder(Color.primary.opacity(0.28), lineWidth: 0.5)
                )
                .shadow(color: enabled ? lamp.opacity(0.8) : .clear, radius: 4)
        }
        .help(L("Q-Key Lamp Help"))
        .accessibilityLabel(Text(enabled ? "\(L("Q-Key Lamp")): \(mode.title)" : L("Driver Offline")))
    }
}

// MARK: - Key Grid Canvas (replaces 126 per-key SwiftUI Buttons)

/// Draws the 6x21 ITE 8291 per-key matrix in a single Canvas and resolves taps
/// geometrically. Previously the grid was 126 nested `Button` + shape views, rebuilt on
/// every panel update; that dominated the menu-bar panel's layout cost.
private struct KeyGridCanvas: View {
    let keys: [[LEDColor]]
    let onTap: (Int, Int) -> Void

    private static let cell: CGFloat = 13
    private static let gap: CGFloat = 2
    private static let radius: CGFloat = 2.5

    private static var gridSize: CGSize {
        CGSize(
            width: CGFloat(KeyGrid.cols) * cell + CGFloat(KeyGrid.cols - 1) * gap,
            height: CGFloat(KeyGrid.rows) * cell + CGFloat(KeyGrid.rows - 1) * gap
        )
    }

    var body: some View {
        Canvas { context, _ in
            for r in 0..<KeyGrid.rows {
                for c in 0..<KeyGrid.cols {
                    let color: LEDColor = {
                        guard r < keys.count, c < keys[r].count else { return LEDColor(r: 0, g: 0, b: 0) }
                        return keys[r][c]
                    }()
                    let origin = CGPoint(
                        x: CGFloat(c) * (Self.cell + Self.gap),
                        y: CGFloat(r) * (Self.cell + Self.gap)
                    )
                    let rect = CGRect(origin: origin, size: CGSize(width: Self.cell, height: Self.cell))
                    let shape = Path(roundedRect: rect, cornerRadius: Self.radius)
                    context.fill(shape, with: .color(Color(led: color)))
                    context.stroke(shape, with: .color(Color.primary.opacity(0.18)), lineWidth: 0.5)
                }
            }
        }
        .frame(width: Self.gridSize.width, height: Self.gridSize.height)
        .contentShape(Rectangle())
        .onTapGesture { location in
            let c = Int(floor(location.x / (Self.cell + Self.gap)))
            let r = Int(floor(location.y / (Self.cell + Self.gap)))
            guard r >= 0, r < KeyGrid.rows, c >= 0, c < KeyGrid.cols else { return }
            // Ignore taps that land in the gap between cells.
            let withinX = location.x.truncatingRemainder(dividingBy: Self.cell + Self.gap)
            let withinY = location.y.truncatingRemainder(dividingBy: Self.cell + Self.gap)
            guard withinX <= Self.cell, withinY <= Self.cell else { return }
            onTap(r, c)
        }
        .accessibilityLabel(Text(L("Per-key colors")))
    }
}
