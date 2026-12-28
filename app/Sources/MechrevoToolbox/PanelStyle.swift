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

struct PanelGlassBackground: View, Equatable {
    let cornerRadius: CGFloat
    let appearance: PanelAppearance
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    static func == (lhs: PanelGlassBackground, rhs: PanelGlassBackground) -> Bool {
        lhs.cornerRadius == rhs.cornerRadius && lhs.appearance == rhs.appearance
    }

    var body: some View {
        // Fill the full container rectangle and let macOS's native MenuBarExtra popover
        // mask clip all four corners to the exact system radius (avoids corner mismatch
        // between 24 pt inner shapes and 10–12 pt compatibility popovers on macOS 26).
        ZStack {
            if #available(macOS 26.0, *), !reduceTransparency {
                Rectangle().fill(Self.gradient(scheme))
            } else {
                Rectangle().fill(scheme == .dark ? Color(white: 0.08).opacity(0.97) : Color(white: 0.96).opacity(0.97))
            }
            PanelAmbientGlow(dark: scheme == .dark, reduced: reduceTransparency)
            MechrevoBrandBackdrop(dark: scheme == .dark)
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
        .ignoresSafeArea()
        .background(WindowAppearance(appearance: appearance.nsAppearance))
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
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let ink: Color = dark ? .white : .black
        let red = Color(red: 0.86, green: 0.10, blue: 0.19)
        let strength = reduceTransparency ? 0.5 : 1.0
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
