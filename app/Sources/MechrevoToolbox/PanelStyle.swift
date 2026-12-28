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
    case glass, carbon, aurora, blade, cyber, titanium
    var id: String { rawValue }
    static let key = "panelBackdropStyle"
    var title: LocalizedStringKey {
        switch self {
        case .glass:    return "Frosted Glass"
        case .carbon:   return "Carbon Track"
        case .aurora:   return "Aurora Prism"
        case .blade:    return "Crimson Blade"
        case .cyber:    return "Cyber Neon"
        case .titanium: return "Titanium Armor"
        }
    }
    var forcesDark: Bool { self == .carbon || self == .blade || self == .cyber }
    /// Miniature swatch shown in Settings > Personalization.
    var swatch: LinearGradient {
        let red = Color(red: 0.90, green: 0.11, blue: 0.19)
        switch self {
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
        }
    }
}

struct PanelGlassBackground: View, Equatable {
    let cornerRadius: CGFloat
    let appearance: PanelAppearance
    var style: PanelBackdropStyle = .glass
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    static func == (lhs: PanelGlassBackground, rhs: PanelGlassBackground) -> Bool {
        lhs.cornerRadius == rhs.cornerRadius && lhs.appearance == rhs.appearance && lhs.style == rhs.style
    }

    var body: some View {
        // Fill the full container rectangle and let macOS's native MenuBarExtra popover
        // mask clip all four corners to the exact system radius (avoids corner mismatch
        // between 24 pt inner shapes and 10–12 pt compatibility popovers on macOS 26).
        ZStack {
            switch style {
            case .glass:
                GlassBackdropLayer(scheme: scheme, reduced: reduceTransparency)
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
            }
        }
        .ignoresSafeArea()
        .background(WindowAppearance(
            appearance: style.forcesDark ? NSAppearance(named: .darkAqua) : appearance.nsAppearance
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
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ink = PanelInk(scheme: scheme)
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let fill = LinearGradient(
            colors: scheme == .dark
                ? [ink(0.09), ink(0.055)]
                : [Color.white.opacity(0.70), Color.white.opacity(0.44)],
            startPoint: .top, endPoint: .bottom
        )
        VStack(alignment: .leading, spacing: 11) { content }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(fill))
            .overlay(shape.strokeBorder(ink(0.08), lineWidth: 0.5))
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
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.4)
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: selected)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: hovered)
            .animation(reduceMotion ? nil : .spring(response: 0.14, dampingFraction: 0.72), value: configuration.isPressed)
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
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.92 : 1)
            .contentShape(Circle())
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.14), value: hovered)
            .animation(reduceMotion ? nil : .spring(response: 0.14, dampingFraction: 0.72), value: configuration.isPressed)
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
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.95 : 1)
            .contentShape(Capsule())
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: active)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.14), value: hovered)
            .animation(reduceMotion ? nil : .spring(response: 0.14, dampingFraction: 0.72), value: configuration.isPressed)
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
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .contentShape(Capsule())
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.14), value: hovered)
            .animation(reduceMotion ? nil : .spring(response: 0.14, dampingFraction: 0.72), value: configuration.isPressed)
    }
}
