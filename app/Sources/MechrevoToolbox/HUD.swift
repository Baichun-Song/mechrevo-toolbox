import SwiftUI
import AppKit
import MechrevoKit

/// Top-right translucent HUD popup triggered by Mechrevo hardware hotkeys
/// (Q-Key performance mode switch, Fn+1 Fan Boost, Fn+F6/F7 backlight, Camera cutoff).
/// Uses macOS 26's native `NSGlassEffectView` when built with Xcode 26 SDK and falls back
/// cleanly to `.hudWindow` vibrancy on macOS 13–15 / Xcode 16 builds.
struct HUDContent: Equatable {
    enum Row: Equatable {
        case bar(fraction: Double, low: String, high: String, steps: Int)
        case state(symbol: String, text: String)
    }
    var title: String
    var row: Row
}

private let hudSize = CGSize(width: 320, height: 76)
private let hudCornerRadius: CGFloat = 24

@MainActor
final class HUD {
    static let shared = HUD()
    private var panel: NSPanel?
    private let model = HUDModel()
    private var hideWork: DispatchWorkItem?

    func show(_ content: HUDContent, seconds: Double = 1.6) {
        model.content = content
        let p = panel ?? makePanel()
        panel = p
        position(p)

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if !p.isVisible {
            p.alphaValue = 0
            p.orderFrontRegardless()
        }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = reduceMotion ? 0 : 0.15
            p.animator().alphaValue = 1
        }
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func hide() {
        guard let p = panel else { return }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = reduceMotion ? 0 : 0.28
            p.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                if let p = self?.panel, p.alphaValue == 0 { p.orderOut(nil) }
            }
        })
    }

    private func makePanel() -> NSPanel {
        let p = NSPanel(
            contentRect: NSRect(origin: .zero, size: hudSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .statusBar
        p.ignoresMouseEvents = true
        p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let host = NSHostingView(rootView: HUDView(model: model))
        host.frame = p.contentLayoutRect
        host.autoresizingMask = [.width, .height]

        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            p.hasShadow = false
            let glass = NSGlassEffectView(frame: p.contentLayoutRect)
            glass.style = .clear
            glass.cornerRadius = hudCornerRadius
            glass.contentView = host
            glass.autoresizingMask = [.width, .height]

            let container = NSView(frame: p.contentLayoutRect)
            let blur = NSVisualEffectView(frame: container.bounds)
            blur.blendingMode = .behindWindow
            blur.state = .active
            blur.material = .hudWindow
            blur.maskImage = Self.roundedMask(size: hudSize, radius: hudCornerRadius)
            blur.alphaValue = 0.74
            blur.autoresizingMask = [.width, .height]
            container.addSubview(blur)
            container.addSubview(glass)
            p.contentView = container
        } else {
            p.contentView = makeBlurContainer(host: host, rect: p.contentLayoutRect)
        }
        #else
        p.contentView = makeBlurContainer(host: host, rect: p.contentLayoutRect)
        #endif

        p.appearance = NSAppearance(named: .darkAqua)
        return p
    }

    private func makeBlurContainer(host: NSView, rect: NSRect) -> NSView {
        let blur = NSVisualEffectView(frame: rect)
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.material = .hudWindow
        blur.maskImage = Self.roundedMask(size: hudSize, radius: hudCornerRadius)
        blur.autoresizingMask = [.width, .height]
        blur.addSubview(host)
        return blur
    }

    static func roundedMask(size: CGSize, radius: CGFloat) -> NSImage {
        let img = NSImage(size: size, flipped: false) { r in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill()
            return true
        }
        img.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        img.resizingMode = .stretch
        return img
    }

    private func position(_ p: NSPanel) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let vf = screen?.visibleFrame else { return }
        p.setFrameOrigin(NSPoint(x: vf.maxX - hudSize.width - 12, y: vf.maxY - hudSize.height - 8))
    }
}

@MainActor
private final class HUDModel: ObservableObject {
    @Published var content = HUDContent(title: "", row: .state(symbol: "fan", text: ""))
}

private struct HUDView: View {
    @ObservedObject var model: HUDModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let c = model.content
        VStack(alignment: .leading, spacing: 10) {
            Text(c.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
            switch c.row {
            case let .bar(fraction, low, high, steps):
                HStack(spacing: 10) {
                    Image(systemName: low).font(.system(size: 13, weight: .semibold)).frame(width: 18)
                    LevelBar(fraction: fraction, ticks: steps)
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: fraction)
                    Image(systemName: high).font(.system(size: 13, weight: .semibold)).frame(width: 22)
                }
            case let .state(symbol, text):
                HStack(spacing: 8) {
                    icon(symbol).font(.system(size: 14, weight: .semibold)).frame(width: 18)
                    Text(text).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .frame(width: hudSize.width, height: hudSize.height, alignment: .leading)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func icon(_ name: String) -> some View {
        if #available(macOS 14.0, *), !reduceMotion {
            Image(systemName: name).contentTransition(.symbolEffect(.replace))
        } else {
            Image(systemName: name)
        }
    }
}

private struct LevelBar: View {
    let fraction: Double
    let ticks: Int

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.22))
                Capsule().fill(.white)
                    .frame(width: max(0, min(1, fraction)) * g.size.width)
            }
        }
        .frame(height: 6)
        .overlay(alignment: .top) {
            GeometryReader { g in
                ForEach(1..<(ticks + 1), id: \.self) { i in
                    Circle().fill(.white.opacity(0.35))
                        .frame(width: 2.5, height: 2.5)
                        .position(x: 1.25 + (g.size.width - 2.5) * CGFloat(i) / CGFloat(max(1, ticks)), y: 1.25)
                }
            }
            .frame(height: 3)
            .offset(y: 11)
        }
    }
}

// MARK: - HUD Presets

extension HUDContent {
    static func performance(_ mode: PerformanceMode) -> HUDContent {
        let all = PerformanceMode.allCases
        let idx = Double((all.firstIndex(of: mode) ?? 0) + 1)
        return HUDContent(
            title: mode.title,
            row: .bar(fraction: idx / Double(all.count),
                      low: PerformanceMode.office.symbol,
                      high: PerformanceMode.turbo.symbol,
                      steps: all.count)
        )
    }

    static func fanBoost(_ on: Bool) -> HUDContent {
        HUDContent(
            title: L("Fan Boost"),
            row: .state(symbol: on ? "wind" : "fan",
                        text: on ? L("On · Maximum cooling") : L("Off · Auto cooling"))
        )
    }

    static func fanMode(_ mode: FanControlMode, detail: String? = nil) -> HUDContent {
        HUDContent(
            title: L("Fan Control"),
            row: .state(symbol: mode.symbol, text: detail ?? mode.title)
        )
    }

    static func keyboardBacklight(level: Int, maxLevel: Int = 4) -> HUDContent {
        HUDContent(
            title: L("Keyboard Backlight"),
            row: .bar(fraction: Double(max(0, min(maxLevel, level))) / Double(max(1, maxLevel)),
                      low: "light.min", high: "light.max", steps: maxLevel)
        )
    }

    static func fnLock(_ on: Bool) -> HUDContent {
        HUDContent(
            title: L("Fn Lock"),
            row: .state(symbol: on ? "lock.fill" : "lock.open.fill",
                        text: on ? L("On · Media & shortcut keys") : L("Off · F1–F12 function keys"))
        )
    }

    static func camera(_ enabled: Bool) -> HUDContent {
        HUDContent(
            title: L("Camera"),
            row: .state(symbol: enabled ? "video.fill" : "video.slash.fill",
                        text: enabled ? L("Enabled") : L("Hardware cutoff active"))
        )
    }
}
