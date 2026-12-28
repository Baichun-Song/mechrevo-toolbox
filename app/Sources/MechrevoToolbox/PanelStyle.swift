import SwiftUI
import AppKit

/// Menu bar panel visual style inspired by macOS 26 Tahoe Liquid Glass and ThinkBook Toolbox:
/// - Progressive tint over the system panel's own Liquid Glass (solid at top, quintic smoothstep
///   into a translucent veil near the bottom), falling back cleanly to a crisp surface on macOS 13–15
///   or when Reduce Transparency is enabled.
/// - Translucent ink cards (16 pt continuous corners, hairline edge).
/// - Outlined option tiles with selection checkmark badges.
let panelCornerRadius: CGFloat = 24

enum PanelAppearance: String, CaseIterable, Identifiable {
    case auto, dark, light
    var id: String { rawValue }
    static let key = "panelAppearance"

    var title: LocalizedStringKey {
        switch self {
        case .auto:  return "Auto"
        case .dark:  return "Dark"
        case .light: return "Light"
        }
    }

    var scheme: ColorScheme? {
        switch self {
        case .auto:  return nil
        case .dark:  return .dark
        case .light: return .light
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .auto:  return nil
        case .dark:  return NSAppearance(named: .darkAqua)
        case .light: return NSAppearance(named: .aqua)
        }
    }
}

enum LiquidGlassStyle: String, CaseIterable, Identifiable {
    case clear, tinted
    var id: String { rawValue }
    static let key = "liquidGlassStyle"

    var title: LocalizedStringKey {
        switch self {
        case .clear:  return "Liquid Glass Clear"
        case .tinted: return "Liquid Glass Tinted"
        }
    }
}

extension View {
    @ViewBuilder
    func panelAppearance(_ a: PanelAppearance) -> some View {
        if let s = a.scheme { environment(\.colorScheme, s) } else { self }
    }
}

struct PanelInk {
    let scheme: ColorScheme
    var color: Color { scheme == .dark ? .white : .black }
    func callAsFunction(_ opacity: Double) -> Color { color.opacity(opacity) }
}

enum PanelBackdropStyle: String, CaseIterable, Identifiable {
    case liquid, glass, carbon, aurora, blade, cyber, titanium, inferno, tactical, hazard, frostline
    case pure, obsidian, mist, paper
    var id: String { rawValue }
    static let key = "panelBackdropStyle"
    var title: LocalizedStringKey {
        switch self {
        case .liquid:    return "Liquid Glass"
        case .glass:     return "Frosted Glass"
        case .carbon:    return "Carbon Track"
        case .aurora:    return "Aurora Prism"
        case .blade:     return "Crimson Blade"
        case .cyber:     return "Cyber Neon"
        case .titanium:  return "Titanium Armor"
        case .inferno:   return "Radiant Inferno"
        case .tactical:  return "Tactical HUD"
        case .hazard:    return "Race Hazard"
        case .frostline: return "Frostline Core"
        case .pure:      return "Pure White"
        case .obsidian:  return "Obsidian Ink"
        case .mist:      return "Morning Mist"
        case .paper:     return "Paper & Ink"
        }
    }
    var forcesDark: Bool {
        switch self {
        case .carbon, .blade, .cyber, .inferno, .tactical, .frostline, .obsidian: return true
        default: return false
        }
    }
    var forcesLight: Bool {
        switch self {
        case .titanium, .hazard, .pure, .mist, .paper: return true
        default: return false
        }
    }
    /// Styles whose native palette is light; used for adaptive tone compensation.
    var lightPreferred: Bool { forcesLight || self == .aurora }
    /// Miniature swatch shown in Settings > Personalization.
    var swatch: LinearGradient {
        let red = Color(red: 0.90, green: 0.11, blue: 0.19)
        switch self {
        case .liquid:
            return LinearGradient(colors: [Color(red: 0.76, green: 0.89, blue: 1.0),
                                           Color.white.opacity(0.86),
                                           Color(red: 0.84, green: 0.92, blue: 1.0)],
                                  startPoint: .topLeading, endPoint: .bottomTrailing)
        case .glass:
            return LinearGradient(colors: [.white, Color(red: 0.78, green: 0.89, blue: 0.99)], startPoint: .top, endPoint: .bottom)
        case .carbon:
            return LinearGradient(colors: [Color(red: 0.06, green: 0.07, blue: 0.10), red, Color(red: 0.07, green: 0.08, blue: 0.11)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .aurora:
            return LinearGradient(colors: [Color(red: 0.68, green: 0.85, blue: 1), Color(red: 0.95, green: 0.78, blue: 1), Color(red: 1, green: 0.74, blue: 0.83)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .blade:
            return LinearGradient(colors: [Color(red: 0.04, green: 0.05, blue: 0.07), red, Color(red: 0.32, green: 0.04, blue: 0.08)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .cyber:
            return LinearGradient(colors: [Color(red: 0.03, green: 0.05, blue: 0.14), Color(red: 0.12, green: 0.85, blue: 0.95), Color(red: 0.85, green: 0.12, blue: 0.55)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .titanium:
            return LinearGradient(colors: [Color(red: 0.83, green: 0.86, blue: 0.90), Color(red: 0.96, green: 0.97, blue: 0.98), red], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .inferno:
            return LinearGradient(colors: [Color(red: 0.04, green: 0.03, blue: 0.04), Color(red: 0.95, green: 0.26, blue: 0.08), red], startPoint: .bottomLeading, endPoint: .topTrailing)
        case .tactical:
            return LinearGradient(colors: [Color(red: 0.06, green: 0.09, blue: 0.07), Color(red: 0.26, green: 0.34, blue: 0.22), red], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .hazard:
            return LinearGradient(colors: [Color(red: 0.92, green: 0.93, blue: 0.94), red, Color(red: 0.09, green: 0.10, blue: 0.12)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .frostline:
            return LinearGradient(colors: [Color(red: 0.02, green: 0.08, blue: 0.16), Color(red: 0.16, green: 0.72, blue: 0.98), red], startPoint: .bottomLeading, endPoint: .topTrailing)
        case .pure:
            return LinearGradient(colors: [Color.white, Color(red: 0.96, green: 0.96, blue: 0.97)], startPoint: .top, endPoint: .bottom)
        case .obsidian:
            return LinearGradient(colors: [Color(red: 0.05, green: 0.055, blue: 0.065), Color(red: 0.10, green: 0.11, blue: 0.125)], startPoint: .top, endPoint: .bottom)
        case .mist:
            return LinearGradient(colors: [Color(red: 0.98, green: 0.97, blue: 0.95), Color(red: 0.88, green: 0.93, blue: 0.97), Color(red: 0.98, green: 0.91, blue: 0.90)], startPoint: .topLeading, endPoint: .bottomTrailing)
        case .paper:
            return LinearGradient(colors: [Color(red: 0.97, green: 0.95, blue: 0.90), Color(red: 0.93, green: 0.90, blue: 0.83)], startPoint: .top, endPoint: .bottom)
        }
    }
}

struct PanelGlassBackground: View, Equatable {
    let cornerRadius: CGFloat
    let appearance: PanelAppearance
    var style: PanelBackdropStyle = .liquid
    var adapt: Bool = true
    var pulse: Int = 0
    var pulseTime: Date = .distantPast
    var direction: CGFloat = 1
    @AppStorage(LiquidGlassStyle.key) private var glassStyleRaw = LiquidGlassStyle.clear.rawValue
    @AppStorage(HarmonyMotionLevel.key) private var harmonyRaw = HarmonyMotionLevel.standard.rawValue
    @AppStorage(ParticleGlowStyle.key) private var glowStyleRaw = ParticleGlowStyle.aurora.rawValue
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    static func == (lhs: PanelGlassBackground, rhs: PanelGlassBackground) -> Bool {
        lhs.cornerRadius == rhs.cornerRadius && lhs.appearance == rhs.appearance
            && lhs.style == rhs.style && lhs.adapt == rhs.adapt
            && lhs.glassStyleRaw == rhs.glassStyleRaw
            && lhs.pulse == rhs.pulse && lhs.pulseTime == rhs.pulseTime
            && lhs.direction == rhs.direction
    }

    var body: some View {
        // Fill the full container rectangle and let macOS's native MenuBarExtra popover
        // mask clip all four corners to the exact system radius (avoids corner mismatch
        // between 24 pt inner shapes and 10–12 pt compatibility popovers on macOS 26).
        ZStack {
            switch style {
            case .liquid:
                if #available(macOS 26.0, *), !reduceTransparency {
                    NativeGlassBackdrop(
                        style: LiquidGlassStyle(rawValue: glassStyleRaw) ?? .clear,
                        cornerRadius: cornerRadius,
                        dark: scheme == .dark,
                        reduced: reduceTransparency
                    )
                } else {
                    GlassBackdropLayer(scheme: scheme, reduced: reduceTransparency)
                }
            case .glass:
                FrostedGlassBackdrop(scheme: scheme, reduced: reduceTransparency)
            case .carbon:
                CarbonTrackBackdrop(reduced: reduceTransparency)
            case .aurora:
                AuroraPrismBackdrop(reduced: reduceTransparency)
            case .blade:
                CrimsonBladeBackdrop(reduced: reduceTransparency)
            case .cyber:
                CyberNeonBackdrop(reduced: reduceTransparency)
            case .titanium:
                TitaniumArmorBackdrop(reduced: reduceTransparency)
            case .inferno:
                RadiantInfernoBackdrop(reduced: reduceTransparency)
            case .tactical:
                TacticalHUDBackdrop(reduced: reduceTransparency)
            case .hazard:
                RaceHazardBackdrop(reduced: reduceTransparency)
            case .frostline:
                FrostlineCoreBackdrop(reduced: reduceTransparency)
            case .pure:
                PureWhiteBackdrop(reduced: reduceTransparency)
            case .obsidian:
                ObsidianInkBackdrop(reduced: reduceTransparency)
            case .mist:
                MorningMistBackdrop(reduced: reduceTransparency)
            case .paper:
                PaperInkBackdrop(reduced: reduceTransparency)
            }
            if adapt {
                AdaptiveToneVeil(darkPreferred: style.forcesDark, lightPreferred: style.lightPreferred,
                                 reduced: reduceTransparency)
            }
            let motionGain = glowStyleRaw == ParticleGlowStyle.off.rawValue
                ? 0 : (HarmonyMotionLevel(rawValue: harmonyRaw)?.gain ?? 0)
            PanelParticleGlow(dark: scheme == .dark, reduced: reduceTransparency,
                              pulse: pulse, pulseTime: pulseTime, direction: direction,
                              motionGain: motionGain)
            if (LiquidGlassStyle(rawValue: glassStyleRaw) ?? .clear) == .tinted
                && !(style == .liquid && NativeLiquidGlass.isNativeAvailable && !reduceTransparency) {
                LinearGradient(
                    colors: [
                        Color(red: 0.72, green: 0.80, blue: 0.94).opacity(0.18),
                        Color(red: 0.55, green: 0.66, blue: 0.84).opacity(0.10)
                    ],
                    startPoint: .top, endPoint: .bottom
                )
                .allowsHitTesting(false)
            }
        }
        .ignoresSafeArea()
        .background(WindowAppearance(
            appearance: adapt ? appearance.nsAppearance
                : (style.forcesDark ? NSAppearance(named: .darkAqua)
                    : (style.forcesLight ? NSAppearance(named: .aqua) : appearance.nsAppearance))
        ))
    }

    /// Built once per scheme: 26-stop gradients were recreated on every 2 s sensor
    /// refresh, forcing a full Liquid Glass background repaint.
    private static let darkGradient = makeGradient(dark: true)
    private static let lightGradient = makeGradient(dark: false)

    static func gradient(_ scheme: ColorScheme) -> LinearGradient {
        scheme == .dark ? darkGradient : lightGradient
    }

    private static func makeGradient(dark: Bool) -> LinearGradient {
        let tint: Color = dark ? .black : .white
        let top = dark ? 0.86 : 0.80
        let bottom = dark ? 0.16 : 0.28
        let start = 0.30, end = 0.85, steps = 24
        var stops: [Gradient.Stop] = [.init(color: tint.opacity(top), location: 0)]
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            let e = t * t * t * (t * (t * 6 - 15) + 10)
            stops.append(.init(color: tint.opacity(top + (bottom - top) * e), location: start + (end - start) * t))
        }
        stops.append(.init(color: tint.opacity(bottom), location: 1))
        return LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
    }
}

/// Classic frosted glass: soft uniform material blur without native refraction.
/// Offered in Settings → Personalization as the alternative to full Liquid Glass.
private struct FrostedGlassBackdrop: View {
    let scheme: ColorScheme
    let reduced: Bool

    var body: some View {
        ZStack {
            if reduced {
                Rectangle().fill(scheme == .dark ? Color(white: 0.10) : Color(white: 0.96))
            } else {
                Rectangle().fill(.regularMaterial)
                Rectangle().fill(
                    scheme == .dark
                        ? Color(white: 0.16).opacity(0.34)
                        : Color.white.opacity(0.42)
                )
                RadialGradient(
                    colors: [Color(red: 0.62, green: 0.80, blue: 1.0).opacity(scheme == .dark ? 0.10 : 0.14), .clear],
                    center: .topLeading, startRadius: 0, endRadius: 260
                )
            }
            VStack(spacing: 0) {
                Rectangle()
                    .fill(LinearGradient(
                        colors: [scheme == .dark ? Color.white.opacity(0.26) : Color.white.opacity(0.80), .clear],
                        startPoint: .top, endPoint: .bottom
                    ))
                    .frame(height: 1.5)
                Spacer(minLength: 0)
            }
        }
    }
}

private struct GlassBackdropLayer: View {
    let scheme: ColorScheme
    let reduced: Bool

    var body: some View {
        ZStack {
            if #available(macOS 26.0, *), !reduced {
                Rectangle().fill(PanelGlassBackground.gradient(scheme))
            } else {
                Rectangle().fill(scheme == .dark ? Color(white: 0.08).opacity(0.97) : Color(white: 0.96).opacity(0.97))
            }
            PanelAmbientGlow(dark: scheme == .dark, reduced: reduced)
            MechrevoBrandBackdrop(dark: scheme == .dark, reduced: reduced)
            // Top glass specular edge — a subtle refraction highlight along the menu bar side.
            VStack(spacing: 0) {
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [
                                (scheme == .dark ? Color.white.opacity(0.22) : Color.white.opacity(0.75)),
                                (scheme == .dark ? Color.white.opacity(0.04) : Color.white.opacity(0.10)),
                                Color.clear
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(height: 2)
                Spacer(minLength: 0)
            }
        }
    }
}

/// Layered ambient lighting over the frosted glass: a warm Mechrevo-red glow at the
/// top-right and a cool cobalt wash at the bottom-left, turning wallpaper bleed-through
/// into an intentional gradient while keeping text contrast high.
private struct PanelAmbientGlow: View {
    let dark: Bool
    let reduced: Bool

    var body: some View {
        let k = reduced ? 0.45 : 1.0
        let red = Color(red: 0.90, green: 0.12, blue: 0.20)
        let blue = Color(red: 0.14, green: 0.42, blue: 0.94)
        ZStack {
            RadialGradient(
                colors: [red.opacity((dark ? 0.14 : 0.075) * k), red.opacity(0)],
                center: .topTrailing,
                startRadius: 0,
                endRadius: 230
            )
            RadialGradient(
                colors: [blue.opacity((dark ? 0.14 : 0.13) * k), blue.opacity(0)],
                center: .bottomLeading,
                startRadius: 8,
                endRadius: 290
            )
            RadialGradient(
                colors: [Color.white.opacity((dark ? 0.05 : 0.55) * k), Color.white.opacity(0)],
                center: .topLeading,
                startRadius: 0,
                endRadius: 200
            )
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Subtle Mechrevo brand language on the panel glass: diagonal machined grooves
/// fading away from the top-right corner, a red machined bevel, and a low-opacity
/// MECHREVO wordmark.
private struct MechrevoBrandBackdrop: View {
    let dark: Bool
    let reduced: Bool

    var body: some View {
        let ink: Color = dark ? .white : .black
        let red = Color(red: 0.86, green: 0.10, blue: 0.19)
        let strength = reduced ? 0.5 : 1.0
        ZStack {
            Canvas { ctx, size in
                // Machined 45° grooves — brightest near the top-right, fading toward bottom-left.
                let step: CGFloat = 14
                var offset: CGFloat = -size.height
                while offset < size.width + size.height {
                    var path = Path()
                    path.move(to: CGPoint(x: offset, y: size.height))
                    path.addLine(to: CGPoint(x: offset + size.height, y: 0))
                    let proximity = max(0, min(1, (offset + size.height) / (size.width + size.height)))
                    let alpha = (0.006 + 0.034 * proximity) * strength
                    ctx.stroke(path, with: .color(ink.opacity(alpha)), lineWidth: 0.65)
                    offset += step
                }
                // Filled brand bevel wedge + twin machined cuts, confined to top-right corner.
                var wedge = Path()
                wedge.move(to: CGPoint(x: size.width - 34, y: 0))
                wedge.addLine(to: CGPoint(x: size.width, y: 0))
                wedge.addLine(to: CGPoint(x: size.width, y: 34))
                wedge.closeSubpath()
                ctx.fill(wedge, with: .color(red.opacity(0.045 * strength)))

                var topCut = Path()
                topCut.move(to: CGPoint(x: size.width - 26, y: 0.5))
                topCut.addLine(to: CGPoint(x: size.width - 0.5, y: 26))
                ctx.stroke(topCut, with: .color(red.opacity(0.14 * strength)), lineWidth: 0.8)

                var topAccent = Path()
                topAccent.move(to: CGPoint(x: size.width - 17, y: 0.5))
                topAccent.addLine(to: CGPoint(x: size.width - 0.5, y: 17))
                ctx.stroke(topAccent, with: .color(red.opacity(0.28 * strength)), lineWidth: 1.2)

                var bottomCut = Path()
                bottomCut.move(to: CGPoint(x: 0.5, y: size.height - 52))
                bottomCut.addLine(to: CGPoint(x: 52, y: size.height - 0.5))
                ctx.stroke(bottomCut, with: .color(ink.opacity(0.12 * strength)), lineWidth: 0.8)

                var bottomAccent = Path()
                bottomAccent.move(to: CGPoint(x: 0.5, y: size.height - 36))
                bottomAccent.addLine(to: CGPoint(x: 36, y: size.height - 0.5))
                ctx.stroke(bottomAccent, with: .color(red.opacity(0.10 * strength)), lineWidth: 0.8)
            }
            Text("MECHREVO")
                .font(.system(size: 48, weight: .black, design: .rounded))
                .tracking(3)
                .foregroundStyle(ink.opacity((dark ? 0.042 : 0.030) * strength))
                .rotationEffect(.degrees(-12))
                .padding(.trailing, -36)
                .padding(.bottom, -18)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Style B — Carbon Track: dark forged-carbon weave with a bold diagonal red racing
/// sash. High-contrast, hardware-forward look; always renders in dark mode.
private struct CarbonTrackBackdrop: View {
    let reduced: Bool

    var body: some View {
        let red = Color(red: 0.90, green: 0.11, blue: 0.19)
        let k = reduced ? 0.55 : 1.0
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.043, green: 0.055, blue: 0.075),
                    Color(red: 0.105, green: 0.125, blue: 0.165),
                    Color(red: 0.055, green: 0.070, blue: 0.095)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: [Color(red: 0.10, green: 0.40, blue: 0.95).opacity(0.22 * k), .clear],
                center: .bottomLeading, startRadius: 0, endRadius: 260
            )
            Canvas { ctx, size in
                // Forged carbon weave — short alternating 45° dashes on a tight grid.
                let pitch: CGFloat = 9
                var y: CGFloat = 0
                var row = 0
                while y < size.height {
                    var x: CGFloat = 0
                    var col = 0
                    while x < size.width {
                        if (row + col) % 2 == 0 {
                            var p = Path()
                            p.move(to: CGPoint(x: x + 1, y: y + pitch - 1))
                            p.addLine(to: CGPoint(x: x + pitch - 1, y: y + 1))
                            ctx.stroke(p, with: .color(.white.opacity(0.032 * k)), lineWidth: 0.7)
                        } else {
                            var p = Path()
                            p.move(to: CGPoint(x: x + 1, y: y + 1))
                            p.addLine(to: CGPoint(x: x + pitch - 1, y: y + pitch - 1))
                            ctx.stroke(p, with: .color(.white.opacity(0.020 * k)), lineWidth: 0.7)
                        }
                        x += pitch; col += 1
                    }
                    y += pitch; row += 1
                }
                // Bold diagonal racing sash from top-right to bottom-left.
                var sash = Path()
                sash.move(to: CGPoint(x: size.width - 112, y: 0))
                sash.addLine(to: CGPoint(x: size.width + 12, y: 0))
                sash.addLine(to: CGPoint(x: 112, y: size.height))
                sash.addLine(to: CGPoint(x: -12, y: size.height))
                sash.closeSubpath()
                ctx.fill(sash, with: .linearGradient(
                    Gradient(colors: [red.opacity(0.09 * k), red.opacity(0.30 * k), red.opacity(0.09 * k)]),
                    startPoint: CGPoint(x: size.width, y: 0),
                    endPoint: CGPoint(x: 0, y: size.height)
                ))
                var edge1 = Path()
                edge1.move(to: CGPoint(x: size.width - 112, y: 0))
                edge1.addLine(to: CGPoint(x: -12, y: size.height))
                ctx.stroke(edge1, with: .color(red.opacity(0.42 * k)), lineWidth: 1.0)
                var edge2 = Path()
                edge2.move(to: CGPoint(x: size.width + 12, y: 0))
                edge2.addLine(to: CGPoint(x: 112, y: size.height))
                ctx.stroke(edge2, with: .color(red.opacity(0.28 * k)), lineWidth: 1.0)

                var wedge = Path()
                wedge.move(to: CGPoint(x: size.width - 44, y: 0))
                wedge.addLine(to: CGPoint(x: size.width, y: 0))
                wedge.addLine(to: CGPoint(x: size.width, y: 44))
                wedge.closeSubpath()
                ctx.fill(wedge, with: .color(red.opacity(0.60 * k)))
            }
            Text("MECHREVO")
                .font(.system(size: 50, weight: .black, design: .rounded))
                .tracking(3)
                .foregroundStyle(.white.opacity(0.075 * k))
                .rotationEffect(.degrees(-12))
                .padding(.trailing, -36)
                .padding(.bottom, -18)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            VStack(spacing: 0) {
                Rectangle().fill(LinearGradient(colors: [.white.opacity(0.20 * k), .clear], startPoint: .top, endPoint: .bottom))
                    .frame(height: 2)
                Spacer(minLength: 0)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Style C — Aurora Prism: saturated red/violet/cobalt light wash with crystalline
/// diagonal facets and a prominent MECHREVO wordmark. Bright, expressive look.
private struct AuroraPrismBackdrop: View {
    let reduced: Bool

    var body: some View {
        let red = Color(red: 0.94, green: 0.16, blue: 0.28)
        let blue = Color(red: 0.12, green: 0.42, blue: 0.95)
        let violet = Color(red: 0.55, green: 0.24, blue: 0.88)
        let k = reduced ? 0.55 : 1.0
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.68, green: 0.85, blue: 1.00),
                    Color(red: 0.90, green: 0.78, blue: 1.00),
                    Color(red: 1.00, green: 0.74, blue: 0.83),
                    Color(red: 0.66, green: 0.89, blue: 0.99)
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            RadialGradient(colors: [red.opacity(0.38 * k), .clear], center: .topTrailing, startRadius: 0, endRadius: 250)
            RadialGradient(colors: [blue.opacity(0.38 * k), .clear], center: .bottomLeading, startRadius: 0, endRadius: 280)
            RadialGradient(colors: [violet.opacity(0.24 * k), .clear], center: .center, startRadius: 0, endRadius: 240)
            Canvas { ctx, size in
                // Crystalline 45° facets.
                var facet1 = Path()
                facet1.move(to: CGPoint(x: size.width - 190, y: 0))
                facet1.addLine(to: CGPoint(x: size.width, y: 0))
                facet1.addLine(to: CGPoint(x: size.width, y: 190))
                facet1.closeSubpath()
                ctx.fill(facet1, with: .color(.white.opacity(0.24 * k)))

                var facet2 = Path()
                facet2.move(to: CGPoint(x: 0, y: size.height - 150))
                facet2.addLine(to: CGPoint(x: 150, y: size.height))
                facet2.addLine(to: CGPoint(x: 0, y: size.height))
                facet2.closeSubpath()
                ctx.fill(facet2, with: .color(red.opacity(0.12 * k)))

                let step: CGFloat = 18
                var offset: CGFloat = -size.height
                while offset < size.width + size.height {
                    var p = Path()
                    p.move(to: CGPoint(x: offset, y: size.height))
                    p.addLine(to: CGPoint(x: offset + size.height, y: 0))
                    ctx.stroke(p, with: .color(.white.opacity(0.16 * k)), lineWidth: 0.7)
                    offset += step
                }
                var cut = Path()
                cut.move(to: CGPoint(x: size.width - 34, y: 0.5))
                cut.addLine(to: CGPoint(x: size.width - 0.5, y: 34))
                ctx.stroke(cut, with: .color(red.opacity(0.55 * k)), lineWidth: 1.5)
            }
            Text("MECHREVO")
                .font(.system(size: 54, weight: .black, design: .rounded))
                .tracking(3)
                .foregroundStyle(.black.opacity(0.055 * k))
                .rotationEffect(.degrees(-12))
                .padding(.trailing, -28)
                .padding(.bottom, -12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            VStack(spacing: 0) {
                Rectangle().fill(LinearGradient(colors: [.white.opacity(0.65 * k), .clear], startPoint: .top, endPoint: .bottom))
                    .frame(height: 2)
                Spacer(minLength: 0)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Style D — Crimson Blade: mecha armor plates, a razor red energy blade and HUD
/// corner brackets. Aggressive esports language, always dark.
private struct CrimsonBladeBackdrop: View {
    let reduced: Bool
    var body: some View {
        let red = Color(red: 0.92, green: 0.10, blue: 0.18)
        let k = reduced ? 0.55 : 1.0
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.035, green: 0.040, blue: 0.055),
                    Color(red: 0.105, green: 0.045, blue: 0.065),
                    Color(red: 0.030, green: 0.035, blue: 0.050)
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            RadialGradient(colors: [red.opacity(0.22 * k), .clear], center: .topTrailing, startRadius: 0, endRadius: 260)
            Canvas { ctx, size in
                // Upper-left armor plate
                var plate = Path()
                plate.move(to: CGPoint(x: 0, y: 0))
                plate.addLine(to: CGPoint(x: size.width * 0.62, y: 0))
                plate.addLine(to: CGPoint(x: size.width * 0.30, y: size.height * 0.52))
                plate.addLine(to: CGPoint(x: 0, y: size.height * 0.52))
                plate.closeSubpath()
                ctx.fill(plate, with: .color(.white.opacity(0.028 * k)))
                ctx.stroke(plate, with: .color(.white.opacity(0.08 * k)), lineWidth: 0.7)

                // Lower-right crimson armor plate
                var plate2 = Path()
                plate2.move(to: CGPoint(x: size.width, y: size.height * 0.42))
                plate2.addLine(to: CGPoint(x: size.width, y: size.height))
                plate2.addLine(to: CGPoint(x: size.width * 0.22, y: size.height))
                plate2.closeSubpath()
                ctx.fill(plate2, with: .color(red.opacity(0.10 * k)))
                ctx.stroke(plate2, with: .color(red.opacity(0.26 * k)), lineWidth: 0.8)

                // Razor blade slash from bottom-left to top-right
                var blade = Path()
                blade.move(to: CGPoint(x: size.width * 0.20, y: size.height))
                blade.addLine(to: CGPoint(x: size.width * 0.31, y: size.height))
                blade.addLine(to: CGPoint(x: size.width, y: size.height * 0.06))
                blade.addLine(to: CGPoint(x: size.width, y: 0))
                blade.closeSubpath()
                ctx.fill(blade, with: .linearGradient(
                    Gradient(colors: [red.opacity(0.44 * k), red.opacity(0.10 * k)]),
                    startPoint: CGPoint(x: size.width, y: 0),
                    endPoint: CGPoint(x: size.width * 0.2, y: size.height)
                ))
                var bladeEdge = Path()
                bladeEdge.move(to: CGPoint(x: size.width * 0.20, y: size.height))
                bladeEdge.addLine(to: CGPoint(x: size.width, y: 0))
                ctx.stroke(bladeEdge, with: .color(red.opacity(0.85 * k)), lineWidth: 1.6)

                // HUD corner brackets
                var tl = Path()
                tl.move(to: CGPoint(x: 10, y: 22)); tl.addLine(to: CGPoint(x: 10, y: 10)); tl.addLine(to: CGPoint(x: 24, y: 10))
                ctx.stroke(tl, with: .color(.white.opacity(0.22 * k)), lineWidth: 1)
                var br = Path()
                br.move(to: CGPoint(x: size.width - 24, y: size.height - 10))
                br.addLine(to: CGPoint(x: size.width - 10, y: size.height - 10))
                br.addLine(to: CGPoint(x: size.width - 10, y: size.height - 24))
                ctx.stroke(br, with: .color(red.opacity(0.50 * k)), lineWidth: 1)

                // Ruler ticks on the left edge
                for i in 0..<18 {
                    let y = size.height * 0.24 + CGFloat(i) * 14
                    let len: CGFloat = i % 5 == 0 ? 10 : 5
                    var t = Path()
                    t.move(to: CGPoint(x: 0, y: y))
                    t.addLine(to: CGPoint(x: len, y: y))
                    ctx.stroke(t, with: .color(.white.opacity((i % 5 == 0 ? 0.20 : 0.09) * k)), lineWidth: 0.7)
                }
                // Top-right solid brand bevel
                var wedge = Path()
                wedge.move(to: CGPoint(x: size.width - 42, y: 0))
                wedge.addLine(to: CGPoint(x: size.width, y: 0))
                wedge.addLine(to: CGPoint(x: size.width, y: 42))
                wedge.closeSubpath()
                ctx.fill(wedge, with: .color(red.opacity(0.75 * k)))
            }
            Text("MECHREVO")
                .font(.system(size: 56, weight: .black, design: .rounded))
                .tracking(4)
                .foregroundStyle(.white.opacity(0.085 * k))
                .rotationEffect(.degrees(-12))
                .padding(.trailing, -30)
                .padding(.bottom, -10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            VStack(spacing: 0) {
                Rectangle().fill(LinearGradient(colors: [red.opacity(0.45 * k), .clear], startPoint: .top, endPoint: .bottom))
                    .frame(height: 2)
                Spacer(minLength: 0)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Style E — Cyber Neon: RGB esports lighting over a dark circuit grid with
/// scanlines and glowing chamfered traces. Always dark.
private struct CyberNeonBackdrop: View {
    let reduced: Bool
    var body: some View {
        let cyan = Color(red: 0.08, green: 0.86, blue: 0.96)
        let magenta = Color(red: 0.92, green: 0.14, blue: 0.52)
        let red = Color(red: 0.90, green: 0.11, blue: 0.19)
        let k = reduced ? 0.55 : 1.0
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.025, green: 0.040, blue: 0.105),
                    Color(red: 0.080, green: 0.055, blue: 0.165),
                    Color(red: 0.020, green: 0.085, blue: 0.140)
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            RadialGradient(colors: [magenta.opacity(0.30 * k), .clear], center: .topTrailing, startRadius: 0, endRadius: 240)
            RadialGradient(colors: [cyan.opacity(0.28 * k), .clear], center: .bottomLeading, startRadius: 0, endRadius: 260)
            Canvas { ctx, size in
                // Fine circuit grid
                let pitch: CGFloat = 20
                var x: CGFloat = 0
                while x < size.width {
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height))
                    ctx.stroke(p, with: .color(cyan.opacity(0.055 * k)), lineWidth: 0.5)
                    x += pitch
                }
                var y: CGFloat = 0
                while y < size.height {
                    var p = Path()
                    p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y))
                    ctx.stroke(p, with: .color(cyan.opacity(0.045 * k)), lineWidth: 0.5)
                    y += pitch
                }
                // CRT scanlines
                var sy: CGFloat = 0
                while sy < size.height {
                    var p = Path()
                    p.move(to: CGPoint(x: 0, y: sy)); p.addLine(to: CGPoint(x: size.width, y: sy))
                    ctx.stroke(p, with: .color(.black.opacity(0.10 * k)), lineWidth: 0.6)
                    sy += 4
                }
                // Glowing chamfered frame near the top-right
                var frame = Path()
                frame.move(to: CGPoint(x: size.width - 92, y: 8))
                frame.addLine(to: CGPoint(x: size.width - 8, y: 8))
                frame.addLine(to: CGPoint(x: size.width - 8, y: 92))
                ctx.stroke(frame, with: .color(cyan.opacity(0.55 * k)), lineWidth: 1.5)
                var frame2 = Path()
                frame2.move(to: CGPoint(x: 8, y: size.height - 72))
                frame2.addLine(to: CGPoint(x: 8, y: size.height - 8))
                frame2.addLine(to: CGPoint(x: 72, y: size.height - 8))
                ctx.stroke(frame2, with: .color(magenta.opacity(0.45 * k)), lineWidth: 1.3)

                // Circuit traces with solder pads
                let traces: [([CGPoint], Color)] = [
                    ([CGPoint(x: 0, y: 120), CGPoint(x: 38, y: 120), CGPoint(x: 70, y: 88), CGPoint(x: 70, y: 40)], cyan),
                    ([CGPoint(x: size.width, y: 180), CGPoint(x: size.width - 46, y: 180), CGPoint(x: size.width - 82, y: 144)], magenta),
                    ([CGPoint(x: 0, y: size.height - 140), CGPoint(x: 52, y: size.height - 140), CGPoint(x: 96, y: size.height - 96)], cyan)
                ]
                for (pts, col) in traces {
                    var p = Path()
                    p.move(to: pts[0])
                    for pt in pts.dropFirst() { p.addLine(to: pt) }
                    ctx.stroke(p, with: .color(col.opacity(0.32 * k)), lineWidth: 1.0)
                    if let last = pts.last {
                        ctx.fill(Path(ellipseIn: CGRect(x: last.x - 2.5, y: last.y - 2.5, width: 5, height: 5)),
                                 with: .color(col.opacity(0.70 * k)))
                    }
                }
                var wedge = Path()
                wedge.move(to: CGPoint(x: size.width - 36, y: 0))
                wedge.addLine(to: CGPoint(x: size.width, y: 0))
                wedge.addLine(to: CGPoint(x: size.width, y: 36))
                wedge.closeSubpath()
                ctx.fill(wedge, with: .color(red.opacity(0.70 * k)))
            }
            Text("MECHREVO")
                .font(.system(size: 52, weight: .black, design: .rounded))
                .tracking(3)
                .foregroundStyle(cyan.opacity(0.085 * k))
                .rotationEffect(.degrees(-12))
                .padding(.trailing, -30)
                .padding(.bottom, -12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            VStack(spacing: 0) {
                Rectangle().fill(LinearGradient(colors: [cyan.opacity(0.40 * k), .clear], startPoint: .top, endPoint: .bottom))
                    .frame(height: 2)
                Spacer(minLength: 0)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Style F — Titanium Armor: brushed titanium plates, machined seams and a sharp
/// red Mechrevo chamfer. Bright but mechanical and esports-forward.
private struct TitaniumArmorBackdrop: View {
    let reduced: Bool
    var body: some View {
        let red = Color(red: 0.88, green: 0.10, blue: 0.18)
        let k = reduced ? 0.55 : 1.0
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.82, green: 0.85, blue: 0.89),
                    Color(red: 0.95, green: 0.96, blue: 0.98),
                    Color(red: 0.76, green: 0.80, blue: 0.86)
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            Canvas { ctx, size in
                // Brushed metal hairlines
                var sy: CGFloat = 0
                var row = 0
                while sy < size.height {
                    var p = Path()
                    p.move(to: CGPoint(x: 0, y: sy)); p.addLine(to: CGPoint(x: size.width, y: sy))
                    ctx.stroke(p, with: .color(row % 2 == 0 ? .white.opacity(0.32 * k) : .black.opacity(0.025 * k)), lineWidth: 0.6)
                    sy += 3; row += 1
                }
                // Machined armor facets
                var plate = Path()
                plate.move(to: CGPoint(x: 0, y: 0))
                plate.addLine(to: CGPoint(x: size.width * 0.78, y: 0))
                plate.addLine(to: CGPoint(x: size.width * 0.42, y: size.height))
                plate.addLine(to: CGPoint(x: 0, y: size.height))
                plate.closeSubpath()
                ctx.fill(plate, with: .color(.white.opacity(0.22 * k)))
                var seam = Path()
                seam.move(to: CGPoint(x: size.width * 0.78, y: 0))
                seam.addLine(to: CGPoint(x: size.width * 0.42, y: size.height))
                ctx.stroke(seam, with: .color(.black.opacity(0.16 * k)), lineWidth: 0.8)
                var seamHi = Path()
                seamHi.move(to: CGPoint(x: size.width * 0.78 + 1.5, y: 0))
                seamHi.addLine(to: CGPoint(x: size.width * 0.42 + 1.5, y: size.height))
                ctx.stroke(seamHi, with: .color(.white.opacity(0.65 * k)), lineWidth: 0.8)

                // Narrow red racing stripe + brand bevel
                var stripe = Path()
                stripe.move(to: CGPoint(x: size.width - 58, y: 0))
                stripe.addLine(to: CGPoint(x: size.width - 36, y: 0))
                stripe.addLine(to: CGPoint(x: size.width, y: 36))
                stripe.addLine(to: CGPoint(x: size.width, y: 58))
                stripe.closeSubpath()
                ctx.fill(stripe, with: .color(red.opacity(0.55 * k)))
                var wedge = Path()
                wedge.move(to: CGPoint(x: size.width - 36, y: 0))
                wedge.addLine(to: CGPoint(x: size.width, y: 0))
                wedge.addLine(to: CGPoint(x: size.width, y: 36))
                wedge.closeSubpath()
                ctx.fill(wedge, with: .color(red.opacity(0.88 * k)))

                // Machined rivets along the seam
                for i in 1...7 {
                    let t = CGFloat(i) / 8
                    let cx = size.width * (0.78 - 0.36 * t)
                    let cy = size.height * t
                    ctx.fill(Path(ellipseIn: CGRect(x: cx - 1.6, y: cy - 1.6, width: 3.2, height: 3.2)),
                             with: .color(.black.opacity(0.18 * k)))
                }
                var bottomCut = Path()
                bottomCut.move(to: CGPoint(x: 0.5, y: size.height - 46))
                bottomCut.addLine(to: CGPoint(x: 46, y: size.height - 0.5))
                ctx.stroke(bottomCut, with: .color(.black.opacity(0.20 * k)), lineWidth: 0.9)
            }
            Text("MECHREVO")
                .font(.system(size: 54, weight: .black, design: .rounded))
                .tracking(3)
                .foregroundStyle(.black.opacity(0.065 * k))
                .rotationEffect(.degrees(-12))
                .padding(.trailing, -30)
                .padding(.bottom, -12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            VStack(spacing: 0) {
                Rectangle().fill(LinearGradient(colors: [.white.opacity(0.75 * k), .clear], startPoint: .top, endPoint: .bottom))
                    .frame(height: 2)
                Spacer(minLength: 0)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Style G — Radiant Inferno: 耀世 series energy, rising crimson-orange flame
/// tongues over obsidian black with an ignition channel. Always dark.
private struct RadiantInfernoBackdrop: View {
    let reduced: Bool
    var body: some View {
        let red = Color(red: 0.94, green: 0.12, blue: 0.16)
        let ember = Color(red: 1.00, green: 0.42, blue: 0.10)
        let k = reduced ? 0.55 : 1.0
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.035, green: 0.025, blue: 0.035),
                    Color(red: 0.14, green: 0.035, blue: 0.045),
                    Color(red: 0.030, green: 0.020, blue: 0.028)
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            RadialGradient(colors: [ember.opacity(0.32 * k), red.opacity(0.10 * k), .clear],
                           center: .bottomLeading, startRadius: 0, endRadius: 300)
            RadialGradient(colors: [red.opacity(0.26 * k), .clear],
                           center: .topTrailing, startRadius: 0, endRadius: 240)
            Canvas { ctx, size in
                let tongues: [(CGFloat, CGFloat, CGFloat)] = [
                    (0.06, 0.42, 0.14), (0.24, 0.64, 0.16), (0.46, 0.48, 0.13),
                    (0.67, 0.72, 0.18), (0.88, 0.38, 0.12)
                ]
                for (bx, h, w) in tongues {
                    let cx = size.width * bx
                    let topY = size.height * (1 - h)
                    var flame = Path()
                    flame.move(to: CGPoint(x: cx - size.width * w * 0.5, y: size.height))
                    flame.addCurve(to: CGPoint(x: cx, y: topY),
                                   control1: CGPoint(x: cx - size.width * w * 0.55, y: size.height * 0.72),
                                   control2: CGPoint(x: cx - size.width * w * 0.12, y: topY + size.height * 0.16))
                    flame.addCurve(to: CGPoint(x: cx + size.width * w * 0.5, y: size.height),
                                   control1: CGPoint(x: cx + size.width * w * 0.14, y: topY + size.height * 0.18),
                                   control2: CGPoint(x: cx + size.width * w * 0.55, y: size.height * 0.72))
                    flame.closeSubpath()
                    ctx.fill(flame, with: .linearGradient(
                        Gradient(colors: [red.opacity(0.04 * k), ember.opacity(0.20 * k), red.opacity(0.13 * k)]),
                        startPoint: CGPoint(x: cx, y: topY),
                        endPoint: CGPoint(x: cx, y: size.height)
                    ))
                }
                for i in 0..<3 {
                    let off = CGFloat(i) * 10
                    var p = Path()
                    p.move(to: CGPoint(x: off, y: size.height))
                    p.addLine(to: CGPoint(x: size.width * 0.42 + off, y: 0))
                    ctx.stroke(p, with: .color((i == 0 ? ember : red).opacity((0.26 - Double(i) * 0.06) * k)),
                               lineWidth: i == 0 ? 1.3 : 0.7)
                }
                let bar = Path(roundedRect: CGRect(x: 14, y: 8, width: size.width * 0.46, height: 3), cornerRadius: 1.5)
                ctx.fill(bar, with: .linearGradient(
                    Gradient(colors: [red.opacity(0.80 * k), ember.opacity(0.90 * k), .clear]),
                    startPoint: CGPoint(x: 14, y: 9),
                    endPoint: CGPoint(x: size.width * 0.46 + 14, y: 9)
                ))
                var wedge = Path()
                wedge.move(to: CGPoint(x: size.width - 40, y: 0))
                wedge.addLine(to: CGPoint(x: size.width, y: 0))
                wedge.addLine(to: CGPoint(x: size.width, y: 40))
                wedge.closeSubpath()
                ctx.fill(wedge, with: .color(red.opacity(0.80 * k)))
            }
            VStack(alignment: .trailing, spacing: -4) {
                Text("耀世")
                    .font(.system(size: 62, weight: .black, design: .rounded))
                    .foregroundStyle(.white.opacity(0.075 * k))
                Text("MECHREVO")
                    .font(.system(size: 20, weight: .black, design: .rounded))
                    .tracking(4)
                    .foregroundStyle(ember.opacity(0.12 * k))
            }
            .rotationEffect(.degrees(-12))
            .padding(.trailing, -22)
            .padding(.bottom, 30)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            VStack(spacing: 0) {
                Rectangle().fill(LinearGradient(colors: [ember.opacity(0.55 * k), .clear], startPoint: .top, endPoint: .bottom))
                    .frame(height: 2)
                Spacer(minLength: 0)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Style H — Tactical HUD: olive-black combat chassis with targeting reticle,
/// segmented ammo bar and military HUD brackets. Always dark.
private struct TacticalHUDBackdrop: View {
    let reduced: Bool
    var body: some View {
        let olive = Color(red: 0.56, green: 0.68, blue: 0.42)
        let red = Color(red: 0.94, green: 0.12, blue: 0.16)
        let k = reduced ? 0.55 : 1.0
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.045, green: 0.065, blue: 0.050),
                    Color(red: 0.10, green: 0.135, blue: 0.095),
                    Color(red: 0.035, green: 0.050, blue: 0.040)
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            RadialGradient(colors: [olive.opacity(0.26 * k), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 280)
            RadialGradient(colors: [red.opacity(0.20 * k), .clear], center: .topTrailing, startRadius: 0, endRadius: 220)
            Canvas { ctx, size in
                let pitch: CGFloat = 28
                var x: CGFloat = 0
                while x < size.width {
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: size.height))
                    ctx.stroke(p, with: .color(olive.opacity(0.075 * k)), lineWidth: 0.5)
                    x += pitch
                }
                var y: CGFloat = 0
                while y < size.height {
                    var p = Path()
                    p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: size.width, y: y))
                    ctx.stroke(p, with: .color(olive.opacity(0.065 * k)), lineWidth: 0.5)
                    y += pitch
                }
                let cx = size.width * 0.72, cy = size.height * 0.46
                ctx.stroke(Path(ellipseIn: CGRect(x: cx - 46, y: cy - 46, width: 92, height: 92)),
                           with: .color(olive.opacity(0.24 * k)), lineWidth: 0.9)
                ctx.stroke(Path(ellipseIn: CGRect(x: cx - 22, y: cy - 22, width: 44, height: 44)),
                           with: .color(olive.opacity(0.34 * k)), lineWidth: 0.8)
                let segments: [(CGPoint, CGPoint)] = [
                    (CGPoint(x: cx - 62, y: cy), CGPoint(x: cx - 30, y: cy)),
                    (CGPoint(x: cx + 30, y: cy), CGPoint(x: cx + 62, y: cy)),
                    (CGPoint(x: cx, y: cy - 62), CGPoint(x: cx, y: cy - 30)),
                    (CGPoint(x: cx, y: cy + 30), CGPoint(x: cx, y: cy + 62))
                ]
                for (a, b) in segments {
                    var p = Path(); p.move(to: a); p.addLine(to: b)
                    ctx.stroke(p, with: .color(olive.opacity(0.42 * k)), lineWidth: 0.9)
                }
                ctx.fill(Path(ellipseIn: CGRect(x: cx - 2, y: cy - 2, width: 4, height: 4)),
                         with: .color(red.opacity(0.75 * k)))
                for i in 0..<16 {
                    let bx = 14 + CGFloat(i) * 12
                    let seg = Path(roundedRect: CGRect(x: bx, y: 10, width: 8, height: 3), cornerRadius: 1)
                    ctx.fill(seg, with: .color((i < 11 ? red : olive).opacity((i < 11 ? 0.72 : 0.18) * k)))
                }
                var tl = Path()
                tl.move(to: CGPoint(x: 10, y: 26)); tl.addLine(to: CGPoint(x: 10, y: 10)); tl.addLine(to: CGPoint(x: 28, y: 10))
                ctx.stroke(tl, with: .color(olive.opacity(0.40 * k)), lineWidth: 1)
                var br = Path()
                br.move(to: CGPoint(x: size.width - 28, y: size.height - 10))
                br.addLine(to: CGPoint(x: size.width - 10, y: size.height - 10))
                br.addLine(to: CGPoint(x: size.width - 10, y: size.height - 28))
                ctx.stroke(br, with: .color(red.opacity(0.55 * k)), lineWidth: 1)
                for i in 0..<20 {
                    let ty = size.height * 0.18 + CGFloat(i) * 13
                    let len: CGFloat = i % 5 == 0 ? 11 : 5
                    var t = Path()
                    t.move(to: CGPoint(x: 0, y: ty)); t.addLine(to: CGPoint(x: len, y: ty))
                    ctx.stroke(t, with: .color(olive.opacity((i % 5 == 0 ? 0.28 : 0.12) * k)), lineWidth: 0.7)
                }
                var wedge = Path()
                wedge.move(to: CGPoint(x: size.width - 38, y: 0))
                wedge.addLine(to: CGPoint(x: size.width, y: 0))
                wedge.addLine(to: CGPoint(x: size.width, y: 38))
                wedge.closeSubpath()
                ctx.fill(wedge, with: .color(red.opacity(0.78 * k)))
            }
            Text("MECHREVO")
                .font(.system(size: 48, weight: .black, design: .rounded))
                .tracking(3)
                .foregroundStyle(olive.opacity(0.085 * k))
                .rotationEffect(.degrees(-12))
                .padding(.trailing, -30)
                .padding(.bottom, -14)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            VStack(spacing: 0) {
                Rectangle().fill(LinearGradient(colors: [olive.opacity(0.40 * k), .clear], startPoint: .top, endPoint: .bottom))
                    .frame(height: 2)
                Spacer(minLength: 0)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Style I — Race Hazard: white-chassis racing edition with a bold diagonal
/// red/black hazard sash and machined panel seams. Always light.
private struct RaceHazardBackdrop: View {
    let reduced: Bool
    var body: some View {
        let red = Color(red: 0.90, green: 0.10, blue: 0.18)
        let ink = Color(red: 0.08, green: 0.09, blue: 0.12)
        let k = reduced ? 0.55 : 1.0
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.94, green: 0.95, blue: 0.96),
                    Color(red: 0.86, green: 0.88, blue: 0.91),
                    Color(red: 0.96, green: 0.96, blue: 0.97)
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            RadialGradient(colors: [red.opacity(0.14 * k), .clear], center: .topTrailing, startRadius: 0, endRadius: 240)
            Canvas { ctx, size in
                // Diagonal red/black hazard sash from top-right to bottom-left
                let p0 = CGPoint(x: size.width + 72, y: 0)
                let p1 = CGPoint(x: -18, y: size.height)
                let dx = p1.x - p0.x, dy = p1.y - p0.y
                let len = hypot(dx, dy)
                let ux = dx / len, uy = dy / len
                let nx = -uy, ny = ux
                let halfWidth: CGFloat = 20
                var step: CGFloat = 0
                var idx = 0
                while step < len {
                    let next = min(step + 13, len)
                    var band = Path()
                    band.move(to: CGPoint(x: p0.x + ux * step - nx * halfWidth, y: p0.y + uy * step - ny * halfWidth))
                    band.addLine(to: CGPoint(x: p0.x + ux * next - nx * halfWidth, y: p0.y + uy * next - ny * halfWidth))
                    band.addLine(to: CGPoint(x: p0.x + ux * next + nx * halfWidth, y: p0.y + uy * next + ny * halfWidth))
                    band.addLine(to: CGPoint(x: p0.x + ux * step + nx * halfWidth, y: p0.y + uy * step + ny * halfWidth))
                    band.closeSubpath()
                    ctx.fill(band, with: .color((idx % 2 == 0 ? red : ink).opacity((idx % 2 == 0 ? 0.44 : 0.50) * k)))
                    step += 26
                    idx += 1
                }
                // Sash boundary rails
                for s in [-halfWidth, halfWidth] {
                    var rail = Path()
                    rail.move(to: CGPoint(x: p0.x + nx * s, y: p0.y + ny * s))
                    rail.addLine(to: CGPoint(x: p1.x + nx * s, y: p1.y + ny * s))
                    ctx.stroke(rail, with: .color(ink.opacity(0.16 * k)), lineWidth: 0.7)
                }
                // Lower chassis seam
                var seam = Path()
                seam.move(to: CGPoint(x: 0, y: size.height - 54))
                seam.addLine(to: CGPoint(x: size.width * 0.55, y: size.height - 54))
                seam.addLine(to: CGPoint(x: size.width * 0.55 + 30, y: size.height))
                ctx.stroke(seam, with: .color(ink.opacity(0.14 * k)), lineWidth: 0.8)
                var seamHi = Path()
                seamHi.move(to: CGPoint(x: 0, y: size.height - 53))
                seamHi.addLine(to: CGPoint(x: size.width * 0.55, y: size.height - 53))
                ctx.stroke(seamHi, with: .color(.white.opacity(0.85 * k)), lineWidth: 0.8)
                // Brand bevel
                var wedge = Path()
                wedge.move(to: CGPoint(x: size.width - 36, y: 0))
                wedge.addLine(to: CGPoint(x: size.width, y: 0))
                wedge.addLine(to: CGPoint(x: size.width, y: 36))
                wedge.closeSubpath()
                ctx.fill(wedge, with: .color(red.opacity(0.92 * k)))
            }
            Text("MECHREVO")
                .font(.system(size: 52, weight: .black, design: .rounded))
                .tracking(3)
                .foregroundStyle(ink.opacity(0.075 * k))
                .rotationEffect(.degrees(-12))
                .padding(.trailing, -28)
                .padding(.bottom, -12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            VStack(spacing: 0) {
                Rectangle().fill(LinearGradient(colors: [red.opacity(0.50 * k), .clear], startPoint: .top, endPoint: .bottom))
                    .frame(height: 2)
                Spacer(minLength: 0)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Style J — Frostline Core: liquid-cooling coolant loop and hex crystal lattice
/// in ice blue with the signature Mechrevo red bevel. Always dark.
private struct FrostlineCoreBackdrop: View {
    let reduced: Bool
    var body: some View {
        let ice = Color(red: 0.16, green: 0.78, blue: 1.00)
        let deep = Color(red: 0.06, green: 0.36, blue: 0.72)
        let red = Color(red: 0.90, green: 0.11, blue: 0.19)
        let k = reduced ? 0.55 : 1.0
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.020, green: 0.065, blue: 0.135),
                    Color(red: 0.045, green: 0.140, blue: 0.255),
                    Color(red: 0.015, green: 0.045, blue: 0.100)
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            RadialGradient(colors: [ice.opacity(0.28 * k), .clear], center: .bottomLeading, startRadius: 0, endRadius: 290)
            RadialGradient(colors: [deep.opacity(0.32 * k), .clear], center: .topLeading, startRadius: 0, endRadius: 260)
            RadialGradient(colors: [red.opacity(0.20 * k), .clear], center: .topTrailing, startRadius: 0, endRadius: 210)
            Canvas { ctx, size in
                // Hexagonal crystal lattice
                let r: CGFloat = 18
                let dx = sqrt(3) * r
                let dy = 1.5 * r
                var row = 0
                var cy: CGFloat = -r
                while cy < size.height + r {
                    var col = 0
                    var cx: CGFloat = -dx + (row % 2 == 0 ? 0 : dx / 2)
                    while cx < size.width + dx {
                        var hex = Path()
                        for i in 0..<6 {
                            let ang = CGFloat.pi / 180 * CGFloat(60 * i + 30)
                            let px = cx + r * cos(ang)
                            let py = cy + r * sin(ang)
                            if i == 0 { hex.move(to: CGPoint(x: px, y: py)) }
                            else { hex.addLine(to: CGPoint(x: px, y: py)) }
                        }
                        hex.closeSubpath()
                        ctx.stroke(hex, with: .color(ice.opacity(0.055 * k)), lineWidth: 0.5)
                        cx += dx; col += 1
                    }
                    cy += dy; row += 1
                }
                // Coolant loop traces with coupling nodes
                let loops: [([CGPoint], Color, CGFloat)] = [
                    ([CGPoint(x: -10, y: size.height * 0.78), CGPoint(x: size.width * 0.30, y: size.height * 0.78),
                      CGPoint(x: size.width * 0.44, y: size.height * 0.64), CGPoint(x: size.width * 0.44, y: size.height * 0.32),
                      CGPoint(x: size.width * 0.62, y: size.height * 0.14)], ice, 1.4),
                    ([CGPoint(x: size.width + 10, y: size.height * 0.62), CGPoint(x: size.width * 0.78, y: size.height * 0.62),
                      CGPoint(x: size.width * 0.66, y: size.height * 0.50), CGPoint(x: size.width * 0.66, y: size.height * 0.24)], deep.opacity(0.9), 2.0),
                    ([CGPoint(x: 0, y: size.height * 0.30), CGPoint(x: size.width * 0.20, y: size.height * 0.30),
                      CGPoint(x: size.width * 0.28, y: size.height * 0.22)], ice, 0.9)
                ]
                for (pts, col, lw) in loops {
                    var p = Path()
                    p.move(to: pts[0])
                    for pt in pts.dropFirst() { p.addLine(to: pt) }
                    ctx.stroke(p, with: .color(col.opacity(0.38 * k)), lineWidth: lw)
                    for pt in pts.dropFirst() {
                        ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 3, y: pt.y - 3, width: 6, height: 6)),
                                 with: .color(ice.opacity(0.55 * k)))
                        ctx.stroke(Path(ellipseIn: CGRect(x: pt.x - 5, y: pt.y - 5, width: 10, height: 10)),
                                   with: .color(ice.opacity(0.22 * k)), lineWidth: 0.7)
                    }
                }
                // Top-right red brand bevel (Mechrevo signature)
                var wedge = Path()
                wedge.move(to: CGPoint(x: size.width - 40, y: 0))
                wedge.addLine(to: CGPoint(x: size.width, y: 0))
                wedge.addLine(to: CGPoint(x: size.width, y: 40))
                wedge.closeSubpath()
                ctx.fill(wedge, with: .color(red.opacity(0.78 * k)))
            }
            Text("MECHREVO")
                .font(.system(size: 52, weight: .black, design: .rounded))
                .tracking(3)
                .foregroundStyle(ice.opacity(0.10 * k))
                .rotationEffect(.degrees(-12))
                .padding(.trailing, -30)
                .padding(.bottom, -12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            VStack(spacing: 0) {
                Rectangle().fill(LinearGradient(colors: [ice.opacity(0.45 * k), .clear], startPoint: .top, endPoint: .bottom))
                    .frame(height: 2)
                Spacer(minLength: 0)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Style K — Pure White: zero ornament, clean white surface with a hairline
/// separator. Minimalist by design. Always light.
private struct PureWhiteBackdrop: View {
    let reduced: Bool
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color.white, Color(red: 0.965, green: 0.970, blue: 0.978)],
                startPoint: .top, endPoint: .bottom
            )
            VStack(spacing: 0) {
                Rectangle().fill(Color.black.opacity(reduced ? 0.08 : 0.05)).frame(height: 0.5)
                Spacer(minLength: 0)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Style L — Obsidian Ink: flat matte graphite with a single soft sheen and
/// no decoration. Minimalist dark counterpart. Always dark.
private struct ObsidianInkBackdrop: View {
    let reduced: Bool
    var body: some View {
        let k = reduced ? 0.5 : 1.0
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.050, green: 0.055, blue: 0.065),
                    Color(red: 0.082, green: 0.090, blue: 0.105),
                    Color(red: 0.045, green: 0.050, blue: 0.058)
                ],
                startPoint: .top, endPoint: .bottom
            )
            RadialGradient(colors: [Color.white.opacity(0.045 * k), .clear],
                           center: .topLeading, startRadius: 0, endRadius: 260)
            VStack(spacing: 0) {
                Rectangle().fill(Color.white.opacity(0.09 * k)).frame(height: 0.5)
                Spacer(minLength: 0)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Style M — Morning Mist: low-saturation warm-ivory to blue-grey wash with
/// diffuse ambient glow and no graphics. Always light.
private struct MorningMistBackdrop: View {
    let reduced: Bool
    var body: some View {
        let k = reduced ? 0.5 : 1.0
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.985, green: 0.975, blue: 0.955),
                    Color(red: 0.900, green: 0.935, blue: 0.970),
                    Color(red: 0.985, green: 0.930, blue: 0.915)
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            RadialGradient(colors: [Color(red: 0.62, green: 0.78, blue: 0.96).opacity(0.24 * k), .clear],
                           center: .topTrailing, startRadius: 0, endRadius: 260)
            RadialGradient(colors: [Color(red: 0.98, green: 0.72, blue: 0.68).opacity(0.20 * k), .clear],
                           center: .bottomLeading, startRadius: 0, endRadius: 260)
            VStack(spacing: 0) {
                Rectangle().fill(Color.white.opacity(0.70 * k)).frame(height: 1)
                Spacer(minLength: 0)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Style N — Paper & Ink: warm rice-paper surface with fine ruled lines,
/// deterministic fibre flecks and a small vermilion seal. Always light.
private struct PaperInkBackdrop: View {
    let reduced: Bool
    var body: some View {
        let ink = Color(red: 0.28, green: 0.24, blue: 0.20)
        let seal = Color(red: 0.78, green: 0.18, blue: 0.16)
        let k = reduced ? 0.55 : 1.0
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.975, green: 0.958, blue: 0.918),
                    Color(red: 0.945, green: 0.922, blue: 0.872),
                    Color(red: 0.972, green: 0.955, blue: 0.918)
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            Canvas { ctx, size in
                let pitch: CGFloat = 24
                var y: CGFloat = pitch
                while y < size.height {
                    var line = Path()
                    line.move(to: CGPoint(x: 0, y: y))
                    line.addLine(to: CGPoint(x: size.width, y: y))
                    ctx.stroke(line, with: .color(ink.opacity(0.045 * k)), lineWidth: 0.5)
                    y += pitch
                }
                // Deterministic paper fibre flecks (no per-frame randomness)
                for i in 0..<70 {
                    let fx = CGFloat((i * 73) % 997) / 997 * size.width
                    let fy = CGFloat((i * 191 + 37) % 991) / 991 * size.height
                    ctx.fill(Path(ellipseIn: CGRect(x: fx, y: fy, width: 1.1, height: 1.1)),
                             with: .color(ink.opacity(0.055 * k)))
                }
            }
            Text("墨")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(seal.opacity(0.65 * k))
                .frame(width: 16, height: 16)
                .overlay(
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .strokeBorder(seal.opacity(0.55 * k), lineWidth: 1)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .padding(.trailing, 14)
                .padding(.bottom, 14)
            VStack(spacing: 0) {
                Rectangle().fill(Color.white.opacity(0.65 * k)).frame(height: 1)
                Spacer(minLength: 0)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Keeps a style's signature texture visible while adapting its overall tone
/// to the current macOS Light/Dark appearance. No veil is applied when the
/// style's native tone already matches the system (or for .glass, which is
/// natively dual-scheme).
private struct AdaptiveToneVeil: View {
    let darkPreferred: Bool
    let lightPreferred: Bool
    let reduced: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if darkPreferred && scheme == .light {
            LinearGradient(
                colors: [Color.white.opacity(reduced ? 0.86 : 0.78),
                         Color.white.opacity(reduced ? 0.82 : 0.70)],
                startPoint: .top, endPoint: .bottom
            )
            .allowsHitTesting(false)
        } else if lightPreferred && scheme == .dark {
            LinearGradient(
                colors: [Color.black.opacity(reduced ? 0.80 : 0.66),
                         Color.black.opacity(reduced ? 0.86 : 0.74)],
                startPoint: .top, endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
    }
}

private struct WindowAppearance: NSViewRepresentable, Equatable {
    let appearance: NSAppearance?
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ v: Probe, context: Context) { v.appearanceToSet = appearance }

    final class Probe: NSView {
        var appearanceToSet: NSAppearance? {
            didSet {
                guard window?.appearance != appearanceToSet else { return }
                window?.appearance = appearanceToSet
            }
        }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window?.appearance != appearanceToSet else { return }
            window?.appearance = appearanceToSet
        }
    }
}

struct PanelCard<Content: View>: View {
    @ViewBuilder var content: Content
    @AppStorage(LiquidGlassStyle.key) private var glassStyleRaw = LiquidGlassStyle.clear.rawValue
    @AppStorage(PanelBackdropStyle.key) private var backdropRaw = PanelBackdropStyle.liquid.rawValue
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ink = PanelInk(scheme: scheme)
        let glassStyle = LiquidGlassStyle(rawValue: glassStyleRaw) ?? .clear
        let backdrop = PanelBackdropStyle(rawValue: backdropRaw) ?? .liquid
        let tinted = glassStyle == .tinted
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let bodyView = VStack(alignment: .leading, spacing: 11) { content }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)

        if #available(macOS 26.0, *), backdrop != .glass {
            // Native macOS 26 Liquid Glass: real refraction + specular rim.
            NativeLiquidGlass.applyGlass(glassStyle, in: shape, to: bodyView)
        } else {
            let fill = LinearGradient(
                colors: scheme == .dark
                    ? [ink(tinted ? 0.14 : 0.09), ink(tinted ? 0.09 : 0.055)]
                    : (tinted
                        ? [Color.white.opacity(0.82), Color(red: 0.88, green: 0.92, blue: 0.98).opacity(0.62)]
                        : [Color.white.opacity(0.70), Color.white.opacity(0.44)]),
                startPoint: .top, endPoint: .bottom
            )
            bodyView
                .background(shape.fill(fill))
                .overlay(shape.strokeBorder(ink(tinted ? 0.11 : 0.08), lineWidth: 0.5))
        }
    }
}

/// Small section heading used to group dense controls inside a card.
struct PanelSectionLabel: View {
    let title: LocalizedStringKey
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Rectangle()
                .fill(PanelInk(scheme: scheme)(0.08))
                .frame(height: 0.5)
        }
        .padding(.top, 2)
    }
}

/// Uniform field row: fixed-width label, flexible control, optional right-aligned readout.
struct PanelFieldRow<Control: View, Value: View>: View {
    let title: LocalizedStringKey
    var labelWidth: CGFloat = 72
    var valueWidth: CGFloat? = nil
    @ViewBuilder var control: () -> Control
    @ViewBuilder var value: () -> Value

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .frame(width: labelWidth, alignment: .leading)
            control()
                .frame(maxWidth: .infinity, alignment: .leading)
            if let valueWidth {
                value()
                    .frame(width: valueWidth, alignment: .trailing)
            } else {
                value()
            }
        }
    }
}

extension PanelFieldRow where Value == EmptyView {
    init(title: LocalizedStringKey, labelWidth: CGFloat = 72, @ViewBuilder control: @escaping () -> Control) {
        self.init(title: title, labelWidth: labelWidth, control: control, value: { EmptyView() })
    }
}

struct PanelDivider: View {
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Rectangle().fill(PanelInk(scheme: scheme)(0.08)).frame(height: 0.5)
    }
}

struct PanelRow<Trailing: View>: View {
    let title: LocalizedStringKey
    var subtitle: LocalizedStringKey? = nil
    let symbol: String
    let color: Color
    var bold = true
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 10) {
            IconBadge(symbol: symbol, color: color)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).fontWeight(bold ? .semibold : .regular)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
    }
}

extension PanelRow where Trailing == EmptyView {
    init(title: LocalizedStringKey, subtitle: LocalizedStringKey? = nil, symbol: String, color: Color, bold: Bool = true) {
        self.init(title: title, subtitle: subtitle, symbol: symbol, color: color, bold: bold) { EmptyView() }
    }
}

struct OptionButtonStyle: ButtonStyle {
    let selected: Bool
    var accentColor: Color? = nil
    @State private var hovered = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let ink = PanelInk(scheme: scheme)
        let dark = scheme == .dark
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let fill: Color = dark
            ? (selected && accentColor != nil
               ? accentColor!.opacity(0.24)
               : ink(selected ? 0.20 : (configuration.isPressed ? 0.14 : hovered ? 0.10 : 0.05)))
            : (selected ? Color.white.opacity(0.95) : ink(configuration.isPressed ? 0.10 : hovered ? 0.07 : 0.04))
        let strokeColor: Color = selected
            ? (accentColor?.opacity(dark ? 0.70 : 0.55) ?? ink(dark ? 0.55 : 0.35))
            : ink(0.12)

        configuration.label
            .padding(.horizontal, 6)
            .padding(.vertical, 8)
            .foregroundStyle(ink(selected ? 1 : 0.85))
            .background(shape.fill(fill))
            .overlay(shape.strokeBorder(strokeColor, lineWidth: selected ? 1 : 0.5))
            .shadow(color: (accentColor ?? .black).opacity(selected ? 0.12 : 0), radius: selected ? 5 : 0, y: 1)
            .overlay(alignment: .topTrailing) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(selected ? (accentColor ?? ink(0.95)) : ink(0.32))
                    .padding(5)
                    .accessibilityHidden(true)
            }
            .scaleEffect(x: configuration.isPressed && !reduceMotion ? 1.005 : 1,
                         y: configuration.isPressed && !reduceMotion ? 0.965 : 1)
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.4)
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : HarmonyMotionSpec.standard, value: selected)
            .animation(reduceMotion ? nil : HarmonyMotionSpec.standard, value: hovered)
            .animation(reduceMotion ? nil : HarmonyMotionSpec.press, value: configuration.isPressed)
    }
}

struct PanelCircleButtonStyle: ButtonStyle {
    @State private var hovered = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let ink = PanelInk(scheme: scheme)
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(ink(0.86))
            .frame(width: 28, height: 28)
            .background(Circle().fill(ink(configuration.isPressed ? 0.20 : hovered ? 0.14 : 0.08)))
            .overlay(Circle().strokeBorder(ink(0.10), lineWidth: 0.5))
            .scaleEffect(x: configuration.isPressed && !reduceMotion ? 1.04 : 1,
                         y: configuration.isPressed && !reduceMotion ? 0.90 : 1)
            .contentShape(Circle())
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : HarmonyMotionSpec.standard, value: hovered)
            .animation(reduceMotion ? nil : HarmonyMotionSpec.press, value: configuration.isPressed)
    }
}

struct PanelPillButtonStyle: ButtonStyle {
    var active: Bool = false
    var tint: Color = .accentColor
    var compact: Bool = false
    @State private var hovered = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let ink = PanelInk(scheme: scheme)
        configuration.label
            .font(.caption.weight(.medium))
            .foregroundStyle(active ? .white : ink(0.90))
            .padding(.horizontal, compact ? 5 : 10)
            .padding(.vertical, compact ? 4 : 5)
            .background(Capsule().fill(active ? tint.opacity(0.85) : ink(configuration.isPressed ? 0.20 : hovered ? 0.15 : 0.09)))
            .overlay(Capsule().strokeBorder(active ? tint : ink(0.12), lineWidth: 0.5))
            .shadow(color: active ? tint.opacity(0.20) : .clear, radius: active ? 4 : 0)
            .scaleEffect(x: configuration.isPressed && !reduceMotion ? 1.01 : 1,
                         y: configuration.isPressed && !reduceMotion ? 0.93 : 1)
            .contentShape(Capsule())
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : HarmonyMotionSpec.standard, value: active)
            .animation(reduceMotion ? nil : HarmonyMotionSpec.standard, value: hovered)
            .animation(reduceMotion ? nil : HarmonyMotionSpec.press, value: configuration.isPressed)
    }
}

struct PanelCapsuleButtonStyle: ButtonStyle {
    @State private var hovered = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let ink = PanelInk(scheme: scheme)
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(ink(0.88))
            .padding(.horizontal, 11)
            .frame(height: 28)
            .background(Capsule().fill(ink(configuration.isPressed ? 0.20 : hovered ? 0.14 : 0.08)))
            .overlay(Capsule().strokeBorder(ink(0.10), lineWidth: 0.5))
            .scaleEffect(x: configuration.isPressed && !reduceMotion ? 1.01 : 1,
                         y: configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .contentShape(Capsule())
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : HarmonyMotionSpec.standard, value: hovered)
            .animation(reduceMotion ? nil : HarmonyMotionSpec.press, value: configuration.isPressed)
    }
}
