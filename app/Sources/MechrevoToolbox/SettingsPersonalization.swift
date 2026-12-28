import SwiftUI

/// macOS-style "Appearance" row (Auto / Light / Dark) and "Liquid Glass" row
/// (Clear / Tinted) used in Settings → Personalization.
struct SettingsAppearanceRow: View {
    @AppStorage(PanelAppearance.key) private var appearanceRaw = PanelAppearance.auto.rawValue

    private var appearance: Binding<PanelAppearance> {
        Binding(
            get: { PanelAppearance(rawValue: appearanceRaw) ?? .auto },
            set: { appearanceRaw = $0.rawValue }
        )
    }

    /// Match macOS Settings order: Auto / Light / Dark (enum case order is auto/dark/light).
    private let options: [PanelAppearance] = [.auto, .light, .dark]

    var body: some View {
        HStack(spacing: 10) {
            Text("Appearance")
                .font(.body)
            Spacer(minLength: 8)
            ForEach(options) { mode in
                appearanceOption(mode)
            }
        }
        .padding(.vertical, 4)
    }

    private func appearanceOption(_ mode: PanelAppearance) -> some View {
        let active = appearance.wrappedValue == mode
        return Button { appearance.wrappedValue = mode } label: {
            VStack(spacing: 3) {
                AppearanceIcon(mode: mode)
                    .padding(3)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(active ? Color.blue : Color.primary.opacity(0.12),
                                          lineWidth: active ? 2.4 : 0.6)
                    )
                Text(mode.title)
                    .font(.caption2.weight(active ? .semibold : .regular))
                    .foregroundStyle(active ? .primary : .secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct SettingsLiquidGlassRow: View {
    @AppStorage(LiquidGlassStyle.key) private var glassRaw = LiquidGlassStyle.clear.rawValue

    private var glassStyle: Binding<LiquidGlassStyle> {
        Binding(
            get: { LiquidGlassStyle(rawValue: glassRaw) ?? .clear },
            set: { glassRaw = $0.rawValue }
        )
    }

    var body: some View {
        HStack(spacing: 12) {
            Spacer(minLength: 0)
            ForEach(LiquidGlassStyle.allCases) { style in
                glassOption(style)
            }
        }
        .padding(.vertical, 4)
    }

    private func glassOption(_ style: LiquidGlassStyle) -> some View {
        let active = glassStyle.wrappedValue == style
        return Button { glassStyle.wrappedValue = style } label: {
            VStack(spacing: 3) {
                LiquidGlassIcon(style: style)
                    .padding(3)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(active ? Color.blue : Color.primary.opacity(0.12),
                                          lineWidth: active ? 2.4 : 0.6)
                    )
                Text(style.title)
                    .font(.caption2.weight(active ? .semibold : .regular))
                    .foregroundStyle(active ? .primary : .secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

// MARK: - Icon artwork

private struct macOSWaveBackdrop: View {
    let dark: Bool

    var body: some View {
        ZStack {
            LinearGradient(
                colors: dark
                    ? [Color(red: 0.03, green: 0.09, blue: 0.30),
                       Color(red: 0.06, green: 0.22, blue: 0.62),
                       Color(red: 0.03, green: 0.12, blue: 0.36)]
                    : [Color(red: 0.08, green: 0.38, blue: 0.92),
                       Color(red: 0.28, green: 0.66, blue: 0.98),
                       Color(red: 0.76, green: 0.91, blue: 1.0)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            Path { p in
                p.move(to: CGPoint(x: 0, y: 38))
                p.addCurve(to: CGPoint(x: 78, y: 8),
                           control1: CGPoint(x: 16, y: 4),
                           control2: CGPoint(x: 48, y: 48))
                p.addLine(to: CGPoint(x: 78, y: 48))
                p.addLine(to: CGPoint(x: 0, y: 48))
                p.closeSubpath()
            }
            .fill(dark
                  ? LinearGradient(colors: [Color.blue.opacity(0.48), Color.indigo.opacity(0.55)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                  : LinearGradient(colors: [Color.cyan.opacity(0.55), Color.blue.opacity(0.28)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        }
    }
}

private struct AppearanceIcon: View {
    let mode: PanelAppearance
    private let size = CGSize(width: 78, height: 48)

    var body: some View {
        ZStack {
            if mode == .auto {
                HStack(spacing: 0) {
                    macOSWaveBackdrop(dark: false)
                    macOSWaveBackdrop(dark: true)
                }
            } else {
                macOSWaveBackdrop(dark: mode == .dark)
            }
            // Title-bar pills
            titlePill(dark: mode == .dark || mode == .auto, x: 21)
            if mode == .auto {
                titlePill(dark: true, x: 57)
            }
            // Mini window cards with traffic lights
            if mode == .auto {
                miniCard(dark: false, dots: [.red, .yellow])
                    .frame(width: 34, height: 19)
                    .position(x: 22, y: 33.5)
                miniCard(dark: true, dots: [.red, .yellow, .green])
                    .frame(width: 39, height: 19)
                    .position(x: 58.5, y: 33.5)
            } else {
                miniCard(dark: mode == .dark, dots: [.red, .yellow, .green])
                    .frame(width: 48, height: 19)
                    .position(x: 49, y: 33.5)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5)
        )
    }

    private func titlePill(dark: Bool, x: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .fill(dark ? Color(red: 0.13, green: 0.42, blue: 0.98) : Color.white.opacity(0.95))
            HStack {
                Circle()
                    .fill(dark ? Color.white.opacity(0.75) : Color.gray.opacity(0.45))
                    .frame(width: 2.2, height: 2.2)
                Spacer()
            }
            .padding(.leading, 3)
        }
        .frame(width: 30, height: 7)
        .position(x: x, y: 11)
        .shadow(color: .black.opacity(0.12), radius: 1, y: 0.5)
    }

    private func miniCard(dark: Bool, dots: [Color]) -> some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(dark ? Color(red: 0.06, green: 0.08, blue: 0.12) : Color.white)
            HStack(spacing: 4) {
                ForEach(Array(dots.enumerated()), id: \.offset) { _, dot in
                    Circle().fill(dot).frame(width: 5, height: 5)
                }
            }
            .padding(.leading, 7)
        }
        .shadow(color: .black.opacity(0.16), radius: 2, y: 1)
    }
}

private struct LiquidGlassIcon: View {
    let style: LiquidGlassStyle

    var body: some View {
        ZStack {
            macOSWaveBackdrop(dark: false)
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: style == .clear
                            ? [Color.white.opacity(0.78), Color.white.opacity(0.24)]
                            : [Color.white.opacity(0.94), Color(red: 0.86, green: 0.91, blue: 0.98).opacity(0.84)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    LinearGradient(
                        colors: [Color(red: 1.0, green: 0.96, blue: 0.84).opacity(style == .clear ? 0.55 : 0.40),
                                 Color.clear],
                        startPoint: .leading, endPoint: .trailing
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.72), lineWidth: 0.8)
                )
                .frame(width: 56, height: 24)
                .position(x: 39, y: 27)
                .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
        }
        .frame(width: 78, height: 48)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5)
        )
    }
}
