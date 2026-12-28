import SwiftUI
import AppKit

/// macOS 26+ native Liquid Glass primitives.
/// Every native glass API call is gated by `#available(macOS 26.0, *)`; on
/// macOS 13–25 the app keeps its legacy translucent surfaces unchanged.
enum NativeLiquidGlass {
    static let minimumVersion = "26.0"

    static var isNativeAvailable: Bool {
        if #available(macOS 26.0, *) { return true }
        return false
    }

    /// Applies the macOS 26+ native glass material to `view` inside `shape`.
    /// Two explicit branches keep SwiftUI's opaque GlassEffectStyle generic
    /// inferred without naming a private type.
    @ViewBuilder
    static func applyGlass<S: Shape, V: View>(
        _ style: LiquidGlassStyle,
        in shape: S,
        to view: V
    ) -> some View {
        if #available(macOS 26.0, *) {
            switch style {
            case .clear:
                view.glassEffect(.regular.interactive(), in: shape)
            case .tinted:
                view.glassEffect(
                    .regular.tint(Color(red: 0.62, green: 0.76, blue: 1.0).opacity(0.30)).interactive(),
                    in: shape
                )
            }
        } else {
            view
        }
    }

    @available(macOS 26.0, *)
    static func nsStyle(_ style: LiquidGlassStyle) -> NSGlassEffectView.Style {
        style == .clear ? .clear : .regular
    }

    @available(macOS 26.0, *)
    static func nsTint(_ style: LiquidGlassStyle, dark: Bool) -> NSColor? {
        guard style == .tinted else { return nil }
        return NSColor(red: 0.62, green: 0.76, blue: 1.0,
                       alpha: dark ? 0.16 : 0.22)
    }

}

/// AppKit-backed native Liquid Glass layer for the menu bar panel.
/// `NSGlassEffectView` (macOS 26+) refracts whatever sits behind the popover;
/// the hosted SwiftUI layer carries only the subtle brand texture so the
/// system glass remains the dominant material.
@available(macOS 26.0, *)
struct NativeGlassBackdrop: NSViewRepresentable, Equatable {
    let style: LiquidGlassStyle
    let cornerRadius: CGFloat
    let dark: Bool
    let reduced: Bool

    static func == (lhs: NativeGlassBackdrop, rhs: NativeGlassBackdrop) -> Bool {
        lhs.style == rhs.style && lhs.cornerRadius == rhs.cornerRadius
            && lhs.dark == rhs.dark && lhs.reduced == rhs.reduced
    }

    func makeNSView(context: Context) -> NSGlassEffectView {
        let view = NSGlassEffectView()
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: NSGlassEffectView, context: Context) {
        view.style = NativeLiquidGlass.nsStyle(style)
        view.tintColor = NativeLiquidGlass.nsTint(style, dark: dark)
        view.cornerRadius = cornerRadius
        let hosted = NSHostingView(rootView: GlassTexture(dark: dark, reduced: reduced))
        hosted.frame = view.bounds
        hosted.autoresizingMask = [.width, .height]
        view.contentView = hosted
    }

    private struct GlassTexture: View {
        let dark: Bool
        let reduced: Bool

        var body: some View {
            ZStack {
                if !reduced {
                    RadialGradient(
                        colors: [Color(red: 0.90, green: 0.12, blue: 0.20).opacity(dark ? 0.10 : 0.06), .clear],
                        center: .topTrailing, startRadius: 0, endRadius: 220
                    )
                    RadialGradient(
                        colors: [Color(red: 0.14, green: 0.42, blue: 0.94).opacity(dark ? 0.10 : 0.08), .clear],
                        center: .bottomLeading, startRadius: 8, endRadius: 260
                    )
                }
                VStack(spacing: 0) {
                    Rectangle()
                        .fill(LinearGradient(
                            colors: [dark ? Color.white.opacity(0.20) : Color.white.opacity(0.65), .clear],
                            startPoint: .top, endPoint: .bottom
                        ))
                        .frame(height: 1.5)
                    Spacer(minLength: 0)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// Selectable particle light + caustics, 30 fps, deterministic, Reduce Motion aware.
/// `pulse` / `pulseTime` fire a short-lived caustic wave + particle burst on transitions.
struct PanelParticleGlow: View {
    let dark: Bool
    let reduced: Bool
    var pulse: Int = 0
    var pulseTime: Date = .distantPast
    var direction: CGFloat = 1
    var motionGain: Double = 0
    @ObservedObject private var lab = MotionLab.shared
    @AppStorage(ParticleGlowStyle.key) private var glowStyleRaw = ParticleGlowStyle.aurora.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let style = ParticleGlowStyle(rawValue: glowStyleRaw) ?? .aurora
        let activeStyle = lab.particlesEnabled ? style : .off
        let show = !reduced && !reduceTransparency && !reduceMotion
            && (activeStyle != .off || (motionGain > 0 && lab.pointerEnabled))
        if show {
            TimelineView(.animation(minimumInterval: lab.interval)) { _ in
                Canvas { ctx, size in
                    guard size.width > 4, size.height > 4 else { return }
                    let now = lab.date()
                    let t = now.timeIntervalSinceReferenceDate
                    let age = t - pulseTime.timeIntervalSinceReferenceDate
                    let pointerActive = max(0, 1 - now.timeIntervalSince(lab.pointerAt) / 1.15) * motionGain
                    let ripples = lab.ripples
                    ParticleGlowRenderer.draw(ctx: ctx, size: size, t: t, age: age,
                                              style: activeStyle, dark: dark, direction: direction,
                                              pointer: lab.pointer, pointerActive: pointerActive,
                                              ripples: ripples, rippleGain: motionGain,
                                              now: now)
                    HarmonyMotionRenderer.draw(ctx: ctx, size: size, now: now,
                                               point: lab.pointer, lastMove: lab.pointerAt,
                                               ripples: ripples, gain: motionGain, dark: dark)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// Liquid-glass lens + spark shower that rides over the content during a tab transition.
/// Uses a native `.glassEffect` sweep on macOS 26+ and a translucent refraction wash below.
struct GlassTransitionOverlay: View {
    let pulse: Int
    let pulseTime: Date
    let direction: CGFloat
    let dark: Bool
    let reduced: Bool
    @ObservedObject private var lab = MotionLab.shared
    @AppStorage(ParticleGlowStyle.key) private var glowStyleRaw = ParticleGlowStyle.aurora.rawValue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let style = ParticleGlowStyle(rawValue: glowStyleRaw) ?? .aurora
        if !reduced && !reduceTransparency && !reduceMotion && lab.transitionsEnabled
            && pulse > 0 && style != .off {
            TimelineView(.animation(minimumInterval: lab.interval)) { _ in
                let age = DisplayRefresh.now - pulseTime.timeIntervalSinceReferenceDate
                if age >= 0, age <= 0.52 {
                    GeometryReader { geo in
                        let w = geo.size.width
                        let h = geo.size.height
                        let p = min(1.0, max(0.0, age / 0.52))
                        let env = sin(p * .pi)
                        let lensX = (direction >= 0 ? (-0.30 + p * 1.6) : (1.30 - p * 1.6)) * w
                        let lensW = w * 0.44
                        ZStack {
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .fill(LinearGradient(
                                    colors: [.clear,
                                             (dark ? Color.white.opacity(0.16) : Color.white.opacity(0.50)),
                                             style.accent.opacity(dark ? 0.10 : 0.18),
                                             .clear],
                                    startPoint: .leading, endPoint: .trailing
                                ))
                                .frame(width: lensW, height: h)
                                .offset(x: lensX - lensW * 0.5)
                                .opacity(env * 0.60)

                            if #available(macOS 26.0, *) {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .frame(width: lensW * 0.78, height: h * 0.94)
                                    .offset(x: lensX - lensW * 0.39)
                                    .glassEffect(.regular)
                                    .opacity(env * 0.28)
                            }

                            Canvas { ctx, size in
                                for i in 0..<12 {
                                    let s = Double(i)
                                    let a = ParticleGlowRenderer.fract(sin(s * 19.37 + 0.8) * 43758.5453)
                                    let b = ParticleGlowRenderer.fract(sin(s * 53.11 + 2.4) * 24634.6345)
                                    let x = lensX + (a - 0.5) * lensW * 0.85
                                    let y = (b + p * 0.18) * size.height
                                    let r = 0.7 + b * 1.1
                                    let alpha = env * (0.30 + a * 0.35)
                                    ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r,
                                                                    width: r * 2, height: r * 2)),
                                             with: .color(style.accent.opacity(alpha)))
                                }
                            }
                        }
                        .allowsHitTesting(false)
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// Applies the active personalized Liquid Glass backdrop (plus particle light) to
/// standalone windows, keeping them visually identical to the menu bar panel.
struct PanelSurface: ViewModifier {
    @AppStorage(PanelAppearance.key) private var appearanceRaw = PanelAppearance.auto.rawValue
    @AppStorage(PanelBackdropStyle.key) private var backdropRaw = PanelBackdropStyle.liquid.rawValue
    @AppStorage("adaptAppearance") private var adaptRaw = true
    @State private var appearPulse = 0
    @State private var appearTime: Date = .distantPast

    func body(content: Content) -> some View {
        let appearance = PanelAppearance(rawValue: appearanceRaw) ?? .auto
        let backdrop = PanelBackdropStyle(rawValue: backdropRaw) ?? .liquid
        let effective: PanelAppearance = adaptRaw
            ? appearance
            : (backdrop.forcesDark ? .dark : (backdrop.forcesLight ? .light : appearance))
        content
            .background(PanelGlassBackground(cornerRadius: 0, appearance: effective,
                                             style: backdrop, adapt: adaptRaw,
                                             pulse: appearPulse, pulseTime: appearTime).equatable())
            .panelAppearance(effective)
            .onAppear {
                appearPulse += 1
                appearTime = MotionLab.shared.date()
            }
    }
}

extension View {
    func panelSurface() -> some View { modifier(PanelSurface()) }
}

/// Native Liquid Glass header strip for standalone windows (classic material on older macOS).
struct PanelHeaderMaterial: ViewModifier {
    @AppStorage(LiquidGlassStyle.key) private var glassStyleRaw = LiquidGlassStyle.clear.rawValue
    @AppStorage(PanelBackdropStyle.key) private var backdropRaw = PanelBackdropStyle.liquid.rawValue

    func body(content: Content) -> some View {
        let style = LiquidGlassStyle(rawValue: glassStyleRaw) ?? .clear
        let backdrop = PanelBackdropStyle(rawValue: backdropRaw) ?? .liquid
        if #available(macOS 26.0, *), backdrop != .glass {
            NativeLiquidGlass.applyGlass(style, in: Rectangle(), to: content)
        } else {
            content.background(.ultraThinMaterial)
        }
    }
}

extension View {
    func panelHeaderMaterial() -> some View { modifier(PanelHeaderMaterial()) }
}
