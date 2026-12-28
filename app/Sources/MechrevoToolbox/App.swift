import SwiftUI
import AppKit
import MechrevoKit

extension Notification.Name {
    static let openPowerTab = Notification.Name("local.mechrevo.openPowerTab")
    static let requestPowerWindow = Notification.Name("local.mechrevo.requestPowerWindow")
    /// Cross-process command from ClearPower (works when Toolbox is already running).
    static let toolboxCommand = Notification.Name("local.mechrevo.toolbox.command")
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Standalone windows and the menu-bar popover are mutually exclusive so they
    /// never cover each other on screen.
    private static let standaloneWindowTitles: Set<String> = [
        "Battery & Power", "Fan & Power Control", "Hardware Overview", "Water Cooling"
    ]
    static func closeMenuBarPanel() {
        NSApp.windows.first { $0.className.contains("MenuBarExtra") }?.close()
    }
    static func closeStandaloneWindows() {
        for window in Array(NSApp.windows) where
            !window.className.contains("MenuBarExtra") &&
            standaloneWindowTitles.contains(window.title) {
            window.close()
        }
    }

    /// Set by the App so pending (debounced) preference writes are flushed on quit.
    static weak var model: ToolboxModel?
    /// Set by the App's menu-bar label once the SwiftUI scene graph is live, so the
    /// `--open-overview` QA argument can open the Hardware Overview window.
    static var openOverviewAction: (() -> Void)?
    static var openTuningAction: (() -> Void)?
    /// Set by ToolboxView so ClearPower (lightweight entry) can jump to the Power tab.
    static var openPowerAction: (() -> Void)?
    static var openCoolerAction: (() -> Void)?
    static var openMotionLabAction: (() -> Void)?
    /// Set by ToolboxView to switch the menu bar panel's active tab directly.
    static var selectTabAction: ((PanelTab) -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        MotionLab.shared.installPointerMonitor()
        if CommandLine.arguments.contains("--scan-all") {
            CoolerDiscoveryProbe().run()
            return
        }
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleToolboxCommand(_:)),
            name: NSNotification.Name.toolboxCommand,
            object: nil
        )
        // SwiftUI scenes can intercept URL events before NSApplicationDelegate
        // sees them; register the low-level AppleEvent handler as well.
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleURLEvent(_:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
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
        // ClearPower entry point: --set-limit=<40..100> writes through the Toolbox EC driver.
        for arg in args where arg.hasPrefix("--set-limit=") {
            if let pct = Int(arg.dropFirst("--set-limit=".count)), (40...100).contains(pct) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    Self.model?.setBatteryChargeLimit(pct)
                }
            }
        }
        let qaOpenPower = defaults.bool(forKey: "qaOpenPower")
        if args.contains("--open-power") || args.contains("--open-battery") {
            // Consumed by menuBarLabel.onAppear / ToolboxView.onAppear once the
            // MenuBarExtra is shown, then opens the dedicated Battery & Power window.
            defaults.set(true, forKey: "qaOpenPower")
        } else if !qaOpenPower {
            defaults.removeObject(forKey: "qaOpenPower")
        }
        if args.contains("--open-settings") {
            Self.dispatchCommand("settings", limit: nil, attempt: 0)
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

    /// URL scheme entry (`mechrevotoolbox://power`, `mechrevotoolbox://limit/80`).
    /// Works whether Toolbox is already running or launched cold by LaunchServices.
    static func handleURL(_ url: URL) {
        guard url.scheme?.lowercased() == "mechrevotoolbox" else { return }
        let cmd = (url.host ?? "").lowercased()
        let limit = Int(url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")))
        dispatchCommand(cmd, limit: limit, attempt: 0)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls { Self.handleURL(url) }
    }

    @objc private func handleURLEvent(_ event: NSAppleEventDescriptor,
                                      withReplyEvent reply: NSAppleEventDescriptor) {
        guard let raw = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
              let url = URL(string: raw) else { return }
        Self.handleURL(url)
    }

    @objc private func handleToolboxCommand(_ note: Notification) {
        guard let cmd = note.userInfo?["cmd"] as? String else { return }
        let limit = (note.userInfo?["limit"] as? NSNumber)?.intValue
        Self.dispatchCommand(cmd, limit: limit, attempt: 0)
    }

    /// Open SwiftUI's Settings scene via its app-menu item (same action as the
    /// menu-bar gear's OpenSettingsButton), avoiding bare sendAction timing issues.
    @discardableResult
    private static func openSettingsViaMenu() -> Bool {
        for menu in NSApp.mainMenu?.items ?? [] {
            guard let sub = menu.submenu else { continue }
            for item in sub.items where item.title.contains("Settings") || item.title.contains("设置") {
                guard let action = item.action else { continue }
                return NSApp.sendAction(action, to: item.target, from: item)
            }
        }
        return false
    }

    /// Fallback: trigger SwiftUI's "Window > Battery & Power" menu item directly,
    /// which does not depend on a captured OpenWindowAction environment value.
    @discardableResult
    private static func openPowerWindowViaMenu() -> Bool {
        let windowMenu = NSApp.mainMenu?.items.first {
            $0.title == "Window" || $0.title == "窗口"
        }?.submenu
        guard let item = windowMenu?.items.first(where: {
            $0.title == "Battery & Power" || $0.title == "电池与功耗"
        }), let action = item.action else { return false }
        return NSApp.sendAction(action, to: item.target, from: item)
    }

    private static func dispatchCommand(_ cmd: String, limit: Int?, attempt: Int) {
        DispatchQueue.main.async {
            switch cmd {
            case "power", "battery", "open-power", "open-battery":
                // Toolbox is already running; launch arguments were not re-parsed.
                if openPowerAction != nil {
                    UserDefaults.standard.removeObject(forKey: "qaOpenPower")
                    openPowerAction?()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        let shown = NSApp.windows.contains {
                            ($0.title == "Battery & Power" || $0.title == "电池与功耗") && $0.isVisible
                        }
                        if !shown { _ = openPowerWindowViaMenu() }
                    }
                } else if attempt < 20 {
                    // Scene graph not ready yet (cold launch); retry until onAppear wires it up.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        dispatchCommand(cmd, limit: limit, attempt: attempt + 1)
                    }
                } else {
                    UserDefaults.standard.set(true, forKey: "qaOpenPower")
                }
            case "cooler", "water-cooling":
                NSApp.activate(ignoringOtherApps: true)
                AppDelegate.openCoolerAction?()
            case "overview", "hardware":
                NSApp.activate(ignoringOtherApps: true)
                AppDelegate.openOverviewAction?()
            case "tuning", "fan-control":
                NSApp.activate(ignoringOtherApps: true)
                AppDelegate.openTuningAction?()
            case "performance", "power-tab", "lighting", "cooler-tab":
                let tab: PanelTab = {
                    switch cmd {
                    case "performance": return .performance
                    case "power-tab":   return .power
                    case "lighting":    return .lighting
                    default:            return .cooler
                    }
                }()
                NSApp.activate(ignoringOtherApps: true)
                AppDelegate.closeStandaloneWindows()
                if let panel = NSApp.windows.first(where: { $0.className.contains("MenuBarExtra") }) {
                    panel.makeKeyAndOrderFront(nil)
                }
                if let select = selectTabAction {
                    select(tab)
                } else if attempt < 20 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        dispatchCommand(cmd, limit: limit, attempt: attempt + 1)
                    }
                }
            case "motion-lab", "animation-lab":
                NSApp.activate(ignoringOtherApps: true)
                AppDelegate.openMotionLabAction?()
            case "settings", "open-settings":
                NSApp.activate(ignoringOtherApps: true)
                let isSettingsWindow: (NSWindow) -> Bool = {
                    $0.title == "General" || $0.title == "通用"
                }
                if let existing = NSApp.windows.first(where: isSettingsWindow) {
                    existing.makeKeyAndOrderFront(nil)
                    return
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    if !openSettingsViaMenu() {
                        for sel in ["showSettingsWindow:", "openSettings:"] {
                            NSApp.sendAction(NSSelectorFromString(sel), to: nil, from: nil)
                        }
                    }
                    if attempt < 12 {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            if !NSApp.windows.contains(where: isSettingsWindow) {
                                dispatchCommand(cmd, limit: limit, attempt: attempt + 1)
                            }
                        }
                    }
                }
            case "limit", "set-limit":
                if model != nil {
                    if let pct = limit, (40...100).contains(pct) {
                        model?.setBatteryChargeLimit(pct)
                    }
                } else if attempt < 20 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        dispatchCommand(cmd, limit: limit, attempt: attempt + 1)
                    }
                }
            default:
                break
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        DistributedNotificationCenter.default().removeObserver(self)
        NSAppleEventManager.shared().removeEventHandler(
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL)
        )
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
    @StateObject private var model: ToolboxModel

    init() {
        let shared = ToolboxModel.shared
        _model = StateObject(wrappedValue: shared)
        AppDelegate.model = shared
    }

    @AppStorage("mbLayout") private var mbLayoutRaw = MenuBarLayoutStyle.stacked.rawValue
    @AppStorage("mbShowModeText") private var mbShowModeText = false
    @AppStorage("mbShowCPU") private var mbShowCPU = true
    @AppStorage("mbShowGPU") private var mbShowGPU = true
    @AppStorage("mbShowFans") private var mbShowFans = true
    @AppStorage("mbShowBattery") private var mbShowBattery = false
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
                    AppDelegate.openPowerAction = {
                        NotificationCenter.default.post(name: .requestPowerWindow, object: nil)
                    }
                    AppDelegate.openCoolerAction = { open(id: "cooler") }
                    AppDelegate.openTuningAction = { open(id: "tuning") }
                    AppDelegate.openMotionLabAction = { open(id: "motion-lab") }
                    if UserDefaults.standard.bool(forKey: "qaOpenPower") {
                        UserDefaults.standard.removeObject(forKey: "qaOpenPower")
                        AppDelegate.openPowerAction?()
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: .requestPowerWindow)) { _ in
                    AppDelegate.closeMenuBarPanel()
                    openWindow(id: "power")
                    NSApp.activate(ignoringOtherApps: true)
                }
                .onOpenURL { url in AppDelegate.handleURL(url) }
        }
        .menuBarExtraStyle(.window)

        Window("Fan & Power Control", id: "tuning") {
            FanControlWindow()
                .environmentObject(model)
        }
        .windowResizability(.contentSize)

        Window("Battery & Power", id: "power") {
            PowerWindow()
                .environmentObject(model)
        }
        .windowResizability(.contentSize)

        Window("Water Cooling", id: "cooler") {
            WaterCoolingWindow()
                .environmentObject(model)
        }
        .windowResizability(.contentSize)

        Window("Hardware Overview", id: "overview") {
            HardwareOverviewWindow()
                .environmentObject(model)
        }
        .windowResizability(.contentSize)

        Window("Animation Lab", id: "motion-lab") {
            MotionLabView()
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
                fan2Text: nil,
                batteryText: batteryMenuText()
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
            fan2Text: f2,
            batteryText: batteryMenuText()
        )
    }

    /// Compact menu-bar battery capsule: "100%" or "80% · 100" (charge · limit).
    private func batteryMenuText() -> String? {
        guard mbShowBattery, let b = model.battery, let pct = b.percent else { return nil }
        let limit = model.state.chargeLimitPercent
        return limit < 100 ? "\(pct)%·\(limit)%" : "\(pct)%"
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
    let batteryText: String?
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
            spec.fan1Text ?? "-", spec.fan2Text ?? "-", spec.batteryText ?? "-",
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
        if hasTemp && hasFans { totalW += 7.25 } // subtle hairline separator + breathing room
        else if hasFans { totalW += 5.5 }
        if hasFans { totalW += fanBlockW }
        let batIcon = NSImage(systemSymbolName: "battery.75percent", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 10, weight: .medium))
        let batIconW = batIcon?.size.width ?? 0
        let batAttr = spec.batteryText.map { NSAttributedString(string: $0, attributes: singleAttrs) }
        let batW = batAttr.map { ceil($0.size().width) } ?? 0
        if batAttr != nil { totalW += 6.5 + batIconW + 2 + batW }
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
                }
                x += fanIconW + 2.5
                if hasBothFans, let f1 = f1Attr, let f2 = f2Attr {
                    let valRight = x + fanValW
                    f1.draw(at: NSPoint(x: valRight - f1.size().width, y: topY))
                    f2.draw(at: NSPoint(x: valRight - f2.size().width, y: botY))
                } else if let solo = f1Attr ?? f2Attr {
                    solo.draw(at: NSPoint(x: x, y: (height - solo.size().height) / 2.0))
                }
                x += fanValW
            }

            if let bat = batAttr {
                x += 6.5
                if let icon = batIcon {
                    let iy = (height - icon.size.height) / 2.0
                    icon.draw(in: NSRect(x: x, y: iy, width: icon.size.width, height: icon.size.height),
                              from: .zero, operation: .sourceOver, fraction: 0.90)
                    x += batIconW + 2
                }
                bat.draw(at: NSPoint(x: x, y: (height - bat.size().height) / 2.0))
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
        if let bat = spec.batteryText {
            let ic = NSImage(systemSymbolName: "battery.75percent", accessibilityDescription: nil)?
                .withSymbolConfiguration(symConfig)
            entries.append((ic, NSAttributedString(string: bat, attributes: attrs)))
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

enum PanelTab: String, CaseIterable, Identifiable {
    case performance, power, lighting, cooler
    var id: String { rawValue }

    var titleKey: String {
        switch self {
        case .performance: return "Performance"
        case .power:       return "Battery & Power"
        case .lighting:    return "Lighting"
        case .cooler:      return "Cooler"
        }
    }

    var title: LocalizedStringKey { LocalizedStringKey(titleKey) }

    var symbol: String {
        switch self {
        case .performance: return "gauge.with.dots.needle.67percent"
        case .power:       return "battery.75percent"
        case .lighting:    return "light.beacon.max"
        case .cooler:      return "snowflake"
        }
    }
}

/// Apple-native NSSegmentedControl for the four panel tabs.
struct NativeTabSegmentedControl: NSViewRepresentable {
    @Binding var selection: PanelTab
    var onSelect: (PanelTab) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onSelect: onSelect) }

    final class Coordinator {
        var onSelect: (PanelTab) -> Void
        init(onSelect: @escaping (PanelTab) -> Void) { self.onSelect = onSelect }
        @objc func valueChanged(_ sender: NSSegmentedControl) {
            let tabs = PanelTab.allCases
            guard sender.selectedSegment >= 0, sender.selectedSegment < tabs.count else { return }
            onSelect(tabs[sender.selectedSegment])
        }
    }

    func makeNSView(context: Context) -> NSSegmentedControl {
        let c = NSSegmentedControl()
        c.segmentStyle = .automatic
        c.trackingMode = .selectOne
        c.font = .systemFont(ofSize: 11, weight: .medium)
        c.target = context.coordinator
        c.action = #selector(Coordinator.valueChanged(_:))
        configure(c)
        return c
    }

    func updateNSView(_ c: NSSegmentedControl, context: Context) {
        context.coordinator.onSelect = onSelect
        configure(c)
        let idx = PanelTab.allCases.firstIndex(of: selection) ?? 0
        if c.selectedSegment != idx { c.selectedSegment = idx }
    }

    private func configure(_ c: NSSegmentedControl) {
        let tabs = PanelTab.allCases
        if c.segmentCount != tabs.count { c.segmentCount = tabs.count }
        for (i, tab) in tabs.enumerated() {
            c.setLabel(NSLocalizedString(tab.titleKey, comment: ""), forSegment: i)
            let img = NSImage(systemSymbolName: tab.symbol, accessibilityDescription: nil)
            img?.isTemplate = true
            c.setImage(img, forSegment: i)
            c.setImageScaling(.scaleProportionallyDown, forSegment: i)
        }
    }
}

/// Primary menu bar control island in macOS 26 Tahoe Liquid Glass style.
struct ToolboxView: View {
    @EnvironmentObject var model: ToolboxModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.colorScheme) var colorScheme
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @AppStorage(PanelAppearance.key) private var appearanceRaw = PanelAppearance.auto.rawValue
    @AppStorage(PanelBackdropStyle.key) private var backdropRaw = PanelBackdropStyle.liquid.rawValue
    @AppStorage("adaptAppearance") private var adaptAppearance = true
    @State var activeTab: PanelTab
    @State private var displayedTab: PanelTab
    @State private var contentOpacity: CGFloat = 1
    @State private var contentSlide: CGFloat = 0
    @State private var contentBlur: CGFloat = 0
    @State private var contentScale: CGFloat = 1
    @State private var transitionPulse = 0
    @State private var transitionTime: Date = .distantPast
    @State private var pendingSwitch: DispatchWorkItem?
    @State private var tabDirection: CGFloat = 1
    @State var paletteEditorExpanded = false
    @State var kbdProfileSlot = 1
    @State var lbPaletteSlot = 1
    @State var lbPaletteExpanded = false
    @State var coolerLightExpanded = false
    @State private var measuredContentHeight: CGFloat = 0
    @StateObject var sankey = ToolboxSankeyModel()
    /// When true, the view is hosted in a dedicated single-purpose window.
    var powerOnly = false

    init(powerOnly: Bool = false, initialTab: PanelTab? = nil) {
        self.powerOnly = powerOnly
        let start = initialTab
            ?? (UserDefaults.standard.bool(forKey: "qaOpenPower") ? .power : .performance)
        _activeTab = State(initialValue: start)
        _displayedTab = State(initialValue: start)
    }

    var appearance: PanelAppearance { PanelAppearance(rawValue: appearanceRaw) ?? .auto }
    var backdrop: PanelBackdropStyle { PanelBackdropStyle(rawValue: backdropRaw) ?? .liquid }
    var effectiveAppearance: PanelAppearance {
        // Adaptive mode: follow the user's PanelAppearance (.auto = macOS system),
        // compensating tone via AdaptiveToneVeil instead of locking the scheme.
        if adaptAppearance { return appearance }
        return backdrop.forcesDark ? .dark : (backdrop.forcesLight ? .light : appearance)
    }
    var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }
    /// Keyboard brightness to use when turning lights on or switching modes from an off state.
    var activeKbdBrightness: Int {
        model.kbdBrightness > 0 ? model.kbdBrightness : 25
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            header
            if !powerOnly { tabBar }
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 10) {
                    if let err = model.driverError {
                        driverWarningCard(err)
                    }
                    // Single content view with a two-phase fade/slide: no two tabs
                    // ever coexist in the layout, so text cannot overlap or double.
                    tabContent
                        .opacity(contentOpacity)
                        .offset(x: contentSlide)
                        .scaleEffect(contentScale)
                        .blur(radius: contentBlur)
                        .overlay(
                            GlassTransitionOverlay(
                                pulse: transitionPulse, pulseTime: transitionTime,
                                direction: tabDirection, dark: colorScheme == .dark,
                                reduced: false
                            )
                            .allowsHitTesting(false)
                        )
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
                .background(GeometryReader { geo in
                    Color.clear.preference(key: PanelContentHeightKey.self, value: geo.size.height)
                })
            }
            .frame(height: scrollHeight)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: scrollHeight)
            .onPreferenceChange(PanelContentHeightKey.self) { measuredContentHeight = $0 }
            footer
        }
        .padding(14)
        .frame(width: 368)
        .background(PanelGlassBackground(cornerRadius: panelCornerRadius, appearance: effectiveAppearance,
                                         style: backdrop, adapt: adaptAppearance,
                                         pulse: transitionPulse, pulseTime: transitionTime,
                                         direction: tabDirection).equatable())
        .panelAppearance(effectiveAppearance)
        .onAppear {
            model.setPanelVisible(true)
            if !powerOnly { AppDelegate.closeStandaloneWindows() }
            let m = model
            AppDelegate.selectTabAction = { [weak m] tab in
                switchTab(to: tab)
                m?.setPanelVisible(true)
            }
        }
        .onDisappear { model.setPanelVisible(false) }
        .onReceive(NotificationCenter.default.publisher(for: .openPowerTab)) { _ in
            switchTab(to: .power)
            model.setPanelVisible(true)
        }
    }

    /// Fit the popover to its measured content height, capped by the available screen
    /// so long tabs scroll instead of overflowing the display.
    var scrollHeight: CGFloat {
        let tabCap: CGFloat
        switch activeTab {
        case .performance: tabCap = 560
        case .power:       tabCap = 680
        case .lighting:    tabCap = 560
        case .cooler:      tabCap = 560
        }
        let screenCap = max(280, (NSScreen.main?.visibleFrame.height ?? 900) - 150)
        let maxHeight = min(tabCap, screenCap)
        let measured = measuredContentHeight > 0 ? measuredContentHeight : maxHeight
        return min(max(measured, 180), maxHeight)
    }

    @ViewBuilder
    private var tabContent: some View {
        switch displayedTab {
        case .performance:
            performanceCard
            fanControlCard
        case .power:
            powerCard
        case .lighting:
            keyboardCard
            if model.capabilities.supportsLightBar {
                lightBarCard
            }
        case .cooler:
            coolerCard
        }
    }

    private func switchTab(to tab: PanelTab) {
        guard tab != activeTab else { return }
        let from = PanelTab.allCases.firstIndex(of: activeTab) ?? 0
        let dest = PanelTab.allCases.firstIndex(of: tab) ?? 0
        pendingSwitch?.cancel()
        tabDirection = dest > from ? 1 : -1
        transitionPulse += 1
        transitionTime = MotionLab.shared.date()
        withAnimation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.86)) {
            activeTab = tab
        }
        if reduceMotion {
            displayedTab = tab
            contentOpacity = 1
            contentSlide = 0
            contentBlur = 0
            contentScale = 1
            return
        }
        withAnimation(.easeOut(duration: 0.07)) {
            contentOpacity = 0.42
            contentSlide = tabDirection * -6
            contentBlur = 1.0
            contentScale = 0.992
        }
        let work = DispatchWorkItem {
            displayedTab = tab
            withAnimation(.spring(response: 0.20, dampingFraction: 0.84)) {
                contentOpacity = 1
                contentSlide = 0
                contentBlur = 0
                contentScale = 1
            }
        }
        pendingSwitch = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09, execute: work)
    }

    private var tabBar: some View {
        NativeTabSegmentedControl(selection: $activeTab) { switchTab(to: $0) }
            .frame(height: 28)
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
                        "\(L("Charge Limit")) \(model.state.chargeLimitPercent)%",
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

    func openTuningWindow() {
        AppDelegate.closeMenuBarPanel()
        openWindow(id: "tuning")
        NSApp.activate(ignoringOtherApps: true)
    }

    func openOverviewWindow() {
        AppDelegate.closeMenuBarPanel()
        openWindow(id: "overview")
        NSApp.activate(ignoringOtherApps: true)
    }

    func formatRpm(_ rpm: Int?) -> String {
        guard let rpm else { return "—" }
        return rpm == 0 ? L("FanOff") : rpm.formatted(.number.grouping(.automatic)) + " " + L("rpm")
    }

}

// MARK: - Windows-style lighting effect chips

struct LightingChip: Identifiable {
    let id: String
    let title: String
    let selected: Bool
    let action: () -> Void
}

func lightingChipGrid(_ chips: [LightingChip], perRow: Int = 3, tint: Color = .indigo) -> some View {
    LazyVGrid(
        columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 5), count: perRow),
        alignment: .leading,
        spacing: 5
    ) {
        ForEach(chips) { chip in
            Button {
                if chip.selected { return }
                withAnimation(.easeInOut(duration: 0.18)) { chip.action() }
            } label: {
                Text(chip.title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PanelPillButtonStyle(active: chip.selected, tint: tint, compact: true))
            .font(.caption2)
            .controlSize(.mini)
            .animation(.easeInOut(duration: 0.18), value: chip.selected)
        }
    }
}

// MARK: - Software Q-Key lamp
/// Mirrors the physical mode-key LED colour in the panel. The real LED is wired to
/// EC firmware on this model and cannot be driven at runtime from macOS, so this
/// dot is the reliable visual indicator of the selected performance mode.
struct ModeLampIndicator: View {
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
                Circle()
                    .fill(enabled ? lamp : Color.gray.opacity(0.35))
                    .frame(width: 9, height: 9)
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.28), lineWidth: 0.5))
                    .shadow(color: enabled ? lamp.opacity(0.8) : .clear, radius: 4)
                if enabled {
                    Circle()
                        .fill(lamp.opacity(0.30))
                        .frame(width: 9, height: 9)
                        .scaleEffect(1.75)
                        .blur(radius: 2.5)
                }
            }
            .frame(width: 16, height: 14)
            .animation(.easeInOut(duration: 0.28), value: mode)
            .animation(.easeInOut(duration: 0.28), value: enabled)
        }
        .help(L("Q-Key Lamp Help"))
        .accessibilityLabel(Text(enabled ? "\(L("Q-Key Lamp")): \(mode.title)" : L("Driver Offline")))
    }
}

// MARK: - Key Grid Canvas (replaces 126 per-key SwiftUI Buttons)

/// Draws the 6x21 ITE 8291 per-key matrix in a single Canvas and resolves taps
/// geometrically. Previously the grid was 126 nested `Button` + shape views, rebuilt on
/// every panel update; that dominated the menu-bar panel's layout cost.
struct KeyGridCanvas: View {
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

private struct PanelContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
