import SwiftUI

/// Shared selectable tile for every personalization grid.
struct SettingsOptionTile<Artwork: View>: View {
    let title: LocalizedStringKey
    let active: Bool
    let checkmark: Bool
    let action: () -> Void
    @ViewBuilder var artwork: () -> Artwork

    init(title: LocalizedStringKey, active: Bool, checkmark: Bool = false,
         action: @escaping () -> Void, @ViewBuilder artwork: @escaping () -> Artwork) {
        self.title = title; self.active = active; self.checkmark = checkmark
        self.action = action; self.artwork = artwork
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                artwork()
                    .overlay(alignment: .topTrailing) {
                        if checkmark && active {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 10))
                                .foregroundStyle(.white)
                                .shadow(radius: 2)
                                .padding(3)
                        }
                    }
                Text(title)
                    .font(.caption2.weight(active ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .foregroundStyle(active ? .primary : .secondary)
            }
            .padding(5)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(active ? Color.red.opacity(0.10) : Color.primary.opacity(0.035)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(active ? Color.red.opacity(0.75) : Color.primary.opacity(0.10),
                              lineWidth: active ? 1.2 : 0.5))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

/// macOS-style Appearance row (Auto / Light / Dark).
struct SettingsAppearanceRow: View {
    @AppStorage(PanelAppearance.key) private var appearanceRaw = PanelAppearance.auto.rawValue
    /// Match macOS Settings order: Auto / Light / Dark.
    private let options: [PanelAppearance] = [.auto, .light, .dark]

    var body: some View {
        HStack(spacing: 10) {
            Text("Appearance").font(.body)
            Spacer(minLength: 8)
            ForEach(options) { mode in
                SettingsOptionTile(title: mode.title, active: appearanceRaw == mode.rawValue,
                                   action: { appearanceRaw = mode.rawValue }) {
                    AppearanceIcon(mode: mode).padding(3)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// Liquid Glass look (Clear / Tinted), macOS 26+.
struct SettingsLiquidGlassRow: View {
    @AppStorage(LiquidGlassStyle.key) private var glassRaw = LiquidGlassStyle.clear.rawValue

    var body: some View {
        HStack(spacing: 12) {
            Spacer(minLength: 0)
            ForEach(LiquidGlassStyle.allCases) { style in
                SettingsOptionTile(title: style.title, active: glassRaw == style.rawValue,
                                   action: { glassRaw = style.rawValue }) {
                    LiquidGlassIcon(style: style).padding(3)
                }
            }
        }
        .padding(.vertical, 4)
    }
}

/// Ambient particle light styles.
struct SettingsParticleGlowRow: View {
    @AppStorage(ParticleGlowStyle.key) private var glowRaw = ParticleGlowStyle.aurora.rawValue
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(ParticleGlowStyle.allCases) { item in
                SettingsOptionTile(title: item.title, active: glowRaw == item.rawValue,
                                   checkmark: true, action: { glowRaw = item.rawValue }) {
                    ParticleGlowIcon(style: item)
                }
            }
        }
    }
}

// MARK: - Icon artwork

private struct ParticleGlowIcon: View {
    let style: ParticleGlowStyle

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color(red: 0.07, green: 0.10, blue: 0.16))
            Canvas { ctx, size in
                let w = size.width, h = size.height
                switch style {
                case .aurora:
                    drawAurora(ctx: ctx, w: w, h: h)
                case .stardust:
                    for i in 0..<22 {
                        let x = ParticleGlowRenderer.fract(sin(Double(i) * 12.9898) * 43758.5) * w
                        let y = ParticleGlowRenderer.fract(sin(Double(i) * 78.233) * 24634.6) * h
                        let r = 0.5 + Double(i % 3) * 0.35
                        ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                                 with: .color(Color.white.opacity(0.45 + Double(i % 4) * 0.13)))
                    }
                case .ember:
                    for i in 0..<14 {
                        let x = ParticleGlowRenderer.fract(sin(Double(i) * 19.3) * 43758.5) * w
                        let y = ParticleGlowRenderer.fract(sin(Double(i) * 41.7) * 24634.6) * h
                        let col: Color = i % 3 == 0 ? Color(red: 1, green: 0.78, blue: 0.36)
                            : Color(red: 1, green: 0.36, blue: 0.16)
                        ctx.fill(Path(ellipseIn: CGRect(x: x - 1.2, y: y - 1.2, width: 2.4, height: 2.4)),
                                 with: .color(col.opacity(0.65)))
                    }
                    ctx.fill(Path(ellipseIn: CGRect(x: 0, y: h * 0.55, width: w, height: h * 0.45)),
                             with: .linearGradient(
                                Gradient(colors: [Color(red: 0.95, green: 0.2, blue: 0.1).opacity(0.45), .clear]),
                                startPoint: CGPoint(x: 0, y: h), endPoint: CGPoint(x: 0, y: h * 0.55)))
                case .frost:
                    for i in 0..<3 {
                        let r = 7 + Double(i) * 9
                        let cx = w * 0.52, cy = h * 0.5
                        ctx.stroke(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)),
                                   with: .color(Color(red: 0.4, green: 0.88, blue: 0.98).opacity(0.5 - Double(i) * 0.12)),
                                   lineWidth: 0.8)
                    }
                case .cyber:
                    for x in stride(from: 10.0, to: w, by: 16.0) {
                        ctx.stroke(Path { p in
                            p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: h))
                        }, with: .color(Color(red: 0.28, green: 0.9, blue: 1).opacity(0.18)), lineWidth: 0.5)
                    }
                    ctx.stroke(Path { p in
                        p.move(to: CGPoint(x: 0, y: h * 0.55)); p.addLine(to: CGPoint(x: w, y: h * 0.55))
                    }, with: .color(Color(red: 0.92, green: 0.26, blue: 0.88).opacity(0.9)), lineWidth: 1.1)
                case .off:
                    ctx.stroke(Path { p in
                        p.move(to: CGPoint(x: 10, y: 10)); p.addLine(to: CGPoint(x: w - 10, y: h - 10))
                    }, with: .color(Color.secondary.opacity(0.55)), lineWidth: 1)
                }
            }
        }
        .frame(height: 46)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5)
        )
    }

    private func drawAurora(ctx: GraphicsContext, w: CGFloat, h: CGFloat) {
        let spots: [(Double, Double, Color)] = [
            (0.20, 0.35, Color(red: 0.94, green: 0.20, blue: 0.30)),
            (0.50, 0.62, Color(red: 0.22, green: 0.62, blue: 1.0)),
            (0.78, 0.28, Color(red: 0.32, green: 0.86, blue: 0.94)),
            (0.36, 0.78, Color.white)
        ]
        for (fx, fy, col) in spots {
            let x = fx * w, y = fy * h
            ctx.fill(Path(ellipseIn: CGRect(x: x - 8, y: y - 8, width: 16, height: 16)),
                     with: .radialGradient(Gradient(colors: [col.opacity(0.7), col.opacity(0)]),
                                           center: CGPoint(x: x, y: y), startRadius: 0, endRadius: 8))
        }
        ctx.fill(Path { p in
            p.move(to: CGPoint(x: w * 0.35, y: 0))
            p.addLine(to: CGPoint(x: w * 0.48, y: 0))
            p.addLine(to: CGPoint(x: w * 0.68, y: h))
            p.addLine(to: CGPoint(x: w * 0.55, y: h))
            p.closeSubpath()
        }, with: .linearGradient(Gradient(colors: [.clear, Color.white.opacity(0.22), .clear]),
                                 startPoint: CGPoint(x: w * 0.35, y: 0),
                                 endPoint: CGPoint(x: w * 0.68, y: h)))
    }
}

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
