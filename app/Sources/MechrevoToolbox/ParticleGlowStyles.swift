import SwiftUI

/// Selectable ambient particle light styles (Settings → Personalization).
enum ParticleGlowStyle: String, CaseIterable, Identifiable {
    case aurora, stardust, ember, frost, cyber, off
    var id: String { rawValue }
    static let key = "particleGlowStyle"

    var title: LocalizedStringKey {
        switch self {
        case .aurora:   return "Aurora Drift"
        case .stardust: return "Stardust"
        case .ember:    return "Ember Rise"
        case .frost:    return "Frost Caustic"
        case .cyber:    return "Cyber Pulse"
        case .off:      return "No Particles"
        }
    }

    var accent: Color {
        switch self {
        case .aurora:   return Color(red: 0.58, green: 0.82, blue: 1.0)
        case .stardust: return Color.white
        case .ember:    return Color(red: 1.00, green: 0.52, blue: 0.22)
        case .frost:    return Color(red: 0.40, green: 0.88, blue: 0.96)
        case .cyber:    return Color(red: 0.88, green: 0.26, blue: 0.92)
        case .off:      return Color.secondary
        }
    }
}

/// Deterministic Canvas renderer shared by every panel surface and transition burst.
enum ParticleGlowRenderer {
    private struct Palette {
        let orbs: [(Color, Double)]
        let band: Color
        let bandAlpha: Double
        let crispAlpha: Double
        let rim: Color
        let motes: [Color]
        let moteCount: Int
        let moteAlpha: Double
        let radiusScale: Double
        let speedScale: Double
        let trailEvery: Int
        let burst: Color
    }

    static func draw(ctx: GraphicsContext, size: CGSize, t: Double, age: Double,
                     style: ParticleGlowStyle, dark: Bool, direction: CGFloat,
                     pointer: CGPoint? = nil, pointerActive: Double = 0,
                     ripples: [HarmonyRipple] = [], rippleGain: Double = 0,
                     now: Date = Date()) {
        guard style != .off else { return }
        let p = palette(for: style, dark: dark)
        drawOrbs(ctx: ctx, size: size, t: t, p: p)
        drawSweeps(ctx: ctx, size: size, t: t, p: p, dark: dark)
        if style == .frost { drawFrostRipples(ctx: ctx, size: size, t: t, dark: dark) }
        if style == .cyber { drawCyberGrid(ctx: ctx, size: size, t: t, dark: dark) }
        drawMotes(ctx: ctx, size: size, t: t, p: p, dark: dark, style: style,
                  pointer: pointer, pointerActive: pointerActive,
                  ripples: ripples, rippleGain: rippleGain, now: now)
        if age >= 0, age <= 0.9 {
            drawBurst(ctx: ctx, size: size, t: t, age: age,
                      p: p, dark: dark, direction: direction)
        }
    }

    // MARK: - Palettes

    private static func palette(for style: ParticleGlowStyle, dark: Bool) -> Palette {
        let white = dark ? Color.white.opacity(0.46) : Color.white.opacity(0.95)
        let red = Color(red: 0.94, green: 0.20, blue: 0.30)
        let blue = Color(red: 0.22, green: 0.62, blue: 1.00)
        let cyan = Color(red: 0.32, green: 0.86, blue: 0.94)
        let gold = Color(red: 1.00, green: 0.76, blue: 0.42)
        let orange = Color(red: 1.00, green: 0.46, blue: 0.16)
        let magenta = Color(red: 0.92, green: 0.24, blue: 0.86)
        let ice = Color(red: 0.58, green: 0.82, blue: 1.0)

        switch style {
        case .aurora:
            return Palette(
                orbs: [(red, dark ? 0.09 : 0.055), (blue, dark ? 0.10 : 0.065), (cyan, dark ? 0.05 : 0.035)],
                band: dark ? Color.white.opacity(0.34) : Color.white.opacity(0.78),
                bandAlpha: dark ? 0.055 : 0.10, crispAlpha: dark ? 0.11 : 0.20,
                rim: dark ? Color.white.opacity(0.42) : Color.white.opacity(0.85),
                motes: [white, red, blue, cyan, gold], moteCount: 30,
                moteAlpha: dark ? 0.24 : 0.15, radiusScale: 1.0, speedScale: 1.0,
                trailEvery: 4, burst: ice
            )
        case .stardust:
            return Palette(
                orbs: [(blue, dark ? 0.035 : 0.025)],
                band: white, bandAlpha: dark ? 0.02 : 0.04, crispAlpha: dark ? 0.04 : 0.07,
                rim: dark ? Color.white.opacity(0.32) : Color.white.opacity(0.65),
                motes: [white, white, white, ice, gold], moteCount: 56,
                moteAlpha: dark ? 0.34 : 0.22, radiusScale: 0.62, speedScale: 0.28,
                trailEvery: 0, burst: white
            )
        case .ember:
            return Palette(
                orbs: [(red, dark ? 0.13 : 0.08), (orange, dark ? 0.10 : 0.06)],
                band: orange, bandAlpha: dark ? 0.035 : 0.055, crispAlpha: dark ? 0.07 : 0.10,
                rim: dark ? orange.opacity(0.42) : orange.opacity(0.55),
                motes: [red, orange, gold, white], moteCount: 34,
                moteAlpha: dark ? 0.30 : 0.18, radiusScale: 1.05, speedScale: 1.65,
                trailEvery: 2, burst: orange
            )
        case .frost:
            return Palette(
                orbs: [(cyan, dark ? 0.10 : 0.07), (blue, dark ? 0.08 : 0.05)],
                band: ice, bandAlpha: dark ? 0.06 : 0.10, crispAlpha: dark ? 0.12 : 0.20,
                rim: dark ? cyan.opacity(0.48) : cyan.opacity(0.70),
                motes: [white, cyan, ice], moteCount: 28,
                moteAlpha: dark ? 0.26 : 0.16, radiusScale: 0.95, speedScale: 0.55,
                trailEvery: 4, burst: cyan
            )
        case .cyber:
            return Palette(
                orbs: [(magenta, dark ? 0.07 : 0.045), (cyan, dark ? 0.07 : 0.045)],
                band: cyan, bandAlpha: dark ? 0.035 : 0.055, crispAlpha: dark ? 0.10 : 0.16,
                rim: dark ? magenta.opacity(0.45) : cyan.opacity(0.65),
                motes: [cyan, magenta, white], moteCount: 26,
                moteAlpha: dark ? 0.30 : 0.18, radiusScale: 0.85, speedScale: 0.80,
                trailEvery: 2, burst: magenta
            )
        case .off:
            return Palette(
                orbs: [], band: .clear, bandAlpha: 0, crispAlpha: 0, rim: .clear,
                motes: [], moteCount: 0, moteAlpha: 0, radiusScale: 0, speedScale: 0,
                trailEvery: 0, burst: .clear
            )
        }
    }

    // MARK: - Shared layers

    private static func drawOrbs(ctx: GraphicsContext, size: CGSize, t: Double, p: Palette) {
        for (idx, orb) in p.orbs.enumerated() {
            let phase = Double(idx) * 2.1
            let fx = idx == 0 ? 0.80 : (idx == 1 ? 0.16 : 0.52)
            let fy = idx == 0 ? 0.16 : (idx == 1 ? 0.84 : 0.48)
            let cx = (fx + 0.09 * sin(t * 0.19 + phase)) * size.width
            let cy = (fy + 0.11 * cos(t * 0.15 + phase)) * size.height
            let r = max(size.width, size.height) * 0.56
            ctx.fill(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)),
                     with: .radialGradient(
                        Gradient(colors: [orb.0.opacity(orb.1), orb.0.opacity(0)]),
                        center: CGPoint(x: cx, y: cy), startRadius: 0, endRadius: r
                     ))
        }
    }

    private static func drawSweeps(ctx: GraphicsContext, size: CGSize, t: Double,
                                   p: Palette, dark: Bool) {
        let skew = size.height * 0.36
        let phase = fract(t / 12.0)
        let cx = -size.width * 0.65 + phase * size.width * 2.3
        drawBand(ctx: ctx, size: size, cx: cx, halfWidth: 62, skew: skew,
                 colors: [.clear, p.band.opacity(p.bandAlpha), .clear])

        let crisp = fract(t / 7.6 + 0.37)
        let kx = size.width * 1.3 - crisp * size.width * 2.4
        drawBand(ctx: ctx, size: size, cx: kx, halfWidth: 13, skew: skew * 0.8,
                 colors: [.clear, p.band.opacity(p.crispAlpha), .clear])

        let rim = fract(t / 6.4) * size.width
        ctx.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: 1.5)),
                 with: .linearGradient(
                    Gradient(colors: [.clear, p.rim, .clear]),
                    startPoint: CGPoint(x: rim - 88, y: 0),
                    endPoint: CGPoint(x: rim + 88, y: 0)
                 ))
    }

    private static func drawBand(ctx: GraphicsContext, size: CGSize, cx: Double,
                                 halfWidth: Double, skew: Double, colors: [Color]) {
        var band = Path()
        band.move(to: CGPoint(x: cx - halfWidth, y: -20))
        band.addLine(to: CGPoint(x: cx + halfWidth, y: -20))
        band.addLine(to: CGPoint(x: cx + halfWidth + skew, y: size.height + 20))
        band.addLine(to: CGPoint(x: cx - halfWidth + skew, y: size.height + 20))
        band.closeSubpath()
        ctx.fill(band, with: .linearGradient(
            Gradient(colors: colors),
            startPoint: CGPoint(x: cx - halfWidth, y: 0),
            endPoint: CGPoint(x: cx + halfWidth + skew, y: size.height)
        ))
    }

    private static func drawMotes(ctx: GraphicsContext, size: CGSize, t: Double,
                                  p: Palette, dark: Bool, style: ParticleGlowStyle,
                                  pointer: CGPoint?, pointerActive: Double,
                                  ripples: [HarmonyRipple], rippleGain: Double,
                                  now: Date) {
        let travel = size.height + 56
        for i in 0..<p.moteCount {
            let s = Double(i)
            let seedA = fract(sin(s * 12.9898 + 0.7) * 43758.5453)
            let seedB = fract(sin(s * 78.233 + 1.3) * 24634.6345)
            let seedC = fract(sin(s * 39.425 + 2.1) * 18432.1171)
            let depth = 0.55 + seedC * 0.85
            let speed = (0.55 + seedC * 0.65) * depth * p.speedScale
            var y = travel - ((t * speed * 9.0 + seedB * travel).truncatingRemainder(dividingBy: travel))
            var x = seedA * size.width
                + sin(t * (0.35 + seedC * 0.30) + s * 0.8) * (6 + depth * 7)

            // HarmonyOS 7 波动场 / 光随指动: pointer and click waves displace motes.
            if let pointer, pointerActive > 0.005 {
                let dx = x - pointer.x, dy = y - pointer.y
                let d = hypot(dx, dy)
                let reach = 132.0
                if d > 0.1, d < reach {
                    let push = (1 - d / reach) * (1 - d / reach) * 13.0 * pointerActive * depth
                    x += dx / d * push
                    y += dy / d * push
                }
            }
            if rippleGain > 0 {
                let maxDim = max(size.width, size.height)
                for r in ripples {
                    let age = now.timeIntervalSince(r.time)
                    guard age >= 0, age <= 0.78 else { continue }
                    let prog = age / 0.78
                    let waveR = 12 + prog * maxDim * 0.52
                    let dx = x - r.origin.x, dy = y - r.origin.y
                    let d = hypot(dx, dy)
                    let band = 34.0
                    if d > 0.1, abs(d - waveR) < band {
                        let env = sin(prog * .pi) * sin((1 - abs(d - waveR) / band) * .pi)
                        let push = 9.0 * env * rippleGain * depth
                        x += dx / d * push
                        y += dy / d * push
                    }
                }
            }

            let radius = (0.65 + seedC * 1.45) * depth * p.radiusScale
            let halo = radius * (4.5 + depth * 1.5)
            let twinkle = 0.50 + 0.50 * sin(t * (0.85 + seedC * 1.1) + s * 1.7)
            let base = p.motes[i % p.motes.count]
            let alpha = p.moteAlpha * depth * twinkle

            if p.trailEvery > 0, i % p.trailEvery == 0 {
                let trail = (5.0 + speed * 7.0) * (style == .ember ? 1.8 : 1.0)
                ctx.stroke(
                    Path { path in
                        path.move(to: CGPoint(x: x, y: y))
                        path.addLine(to: CGPoint(x: x - sin(t * 0.5 + s) * 2.0, y: y + trail))
                    },
                    with: .linearGradient(
                        Gradient(colors: [base.opacity(alpha * 0.85), base.opacity(0)]),
                        startPoint: CGPoint(x: x, y: y),
                        endPoint: CGPoint(x: x, y: y + trail)
                    ),
                    lineWidth: max(0.6, radius * 0.75)
                )
            }
            ctx.fill(Path(ellipseIn: CGRect(x: x - halo, y: y - halo,
                                            width: halo * 2, height: halo * 2)),
                     with: .radialGradient(
                        Gradient(colors: [base.opacity(alpha), base.opacity(0)]),
                        center: CGPoint(x: x, y: y), startRadius: 0, endRadius: halo
                     ))
            ctx.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius,
                                            width: radius * 2, height: radius * 2)),
                     with: .color(base.opacity(min(0.62, alpha * 2.1))))
        }
    }

    // MARK: - Style-specific extras

    /// Expanding translucent water-caustic rings.
    private static func drawFrostRipples(ctx: GraphicsContext, size: CGSize, t: Double, dark: Bool) {
        let ice = Color(red: 0.44, green: 0.88, blue: 0.98)
        for i in 0..<5 {
            let s = Double(i)
            let phase = fract(t / 5.6 + s * 0.21)
            let cx = (0.18 + fract(s * 0.37) * 0.64) * size.width
            let cy = (0.14 + fract(s * 0.61) * 0.72) * size.height
            let r = 10 + phase * min(size.width, size.height) * 0.48
            let alpha = sin(phase * .pi) * (dark ? 0.20 : 0.28)
            ctx.stroke(Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)),
                       with: .color(ice.opacity(alpha)), lineWidth: 0.8)
        }
    }

    /// Faint neon grid + travelling horizontal scan line.
    private static func drawCyberGrid(ctx: GraphicsContext, size: CGSize, t: Double, dark: Bool) {
        let cyan = Color(red: 0.28, green: 0.90, blue: 1.0)
        let magenta = Color(red: 0.94, green: 0.26, blue: 0.88)
        for x in stride(from: 28.0, to: size.width, by: 36.0) {
            ctx.stroke(Path { p in
                p.move(to: CGPoint(x: x, y: 0))
                p.addLine(to: CGPoint(x: x, y: size.height))
            }, with: .color(cyan.opacity(dark ? 0.035 : 0.05)), lineWidth: 0.5)
        }
        let y = fract(t / 4.6) * size.height
        ctx.stroke(Path { p in
            p.move(to: CGPoint(x: 0, y: y))
            p.addLine(to: CGPoint(x: size.width, y: y))
        }, with: .linearGradient(
            Gradient(colors: [.clear, magenta.opacity(dark ? 0.22 : 0.30),
                              cyan.opacity(dark ? 0.22 : 0.30), .clear]),
            startPoint: CGPoint(x: 0, y: y), endPoint: CGPoint(x: size.width, y: y)
        ), lineWidth: 1.0)
    }

    // MARK: - Transition burst

    private static func drawBurst(ctx: GraphicsContext, size: CGSize, t: Double, age: Double,
                                  p: Palette, dark: Bool, direction: CGFloat) {
        let progress = min(1.0, max(0.0, age / 0.9))
        let env = sin(progress * .pi)
        let white = dark ? Color.white.opacity(0.60) : Color.white.opacity(1.0)
        let cx = size.width * 0.5
        let cy = size.height * 0.42

        let waveX = (direction >= 0 ? (-0.25 + progress * 1.5) : (1.25 - progress * 1.5)) * size.width
        let halfW = size.width * 0.22
        let skew = size.height * 0.25
        drawBand(ctx: ctx, size: size, cx: waveX, halfWidth: halfW, skew: skew,
                 colors: [.clear, white.opacity((dark ? 0.09 : 0.16) * env),
                          p.burst.opacity(0.08 * env), .clear])

        let flashR = max(size.width, size.height) * 0.52
        ctx.fill(Path(ellipseIn: CGRect(x: waveX - flashR, y: cy - flashR,
                                        width: flashR * 2, height: flashR * 2)),
                 with: .radialGradient(
                    Gradient(colors: [p.burst.opacity(0.10 * env), .clear]),
                    center: CGPoint(x: waveX, y: cy), startRadius: 0, endRadius: flashR
                 ))

        for i in 0..<18 {
            let s = Double(i)
            let seedA = fract(sin(s * 27.13 + 0.4) * 43758.5453)
            let seedB = fract(sin(s * 61.77 + 1.9) * 24634.6345)
            let seedC = fract(sin(s * 13.91 + 3.2) * 18432.1171)
            let angle = (s / 18.0) * 2.0 * Double.pi + (seedA - 0.5) * 0.35
                + (direction < 0 ? .pi : 0)
            let maxR = hypot(size.width, size.height) * (0.26 + seedB * 0.34)
            let r = pow(progress, 0.62) * maxR
            let x = cx + cos(angle) * r
            let y = cy + sin(angle) * r * 0.72
            let alpha = (1.0 - progress) * (1.0 - progress) * (0.22 + seedC * 0.22)
            let base: Color = i % 5 == 0 ? p.burst : (i % 3 == 0 ? p.burst : white)
            let radius = 0.8 + seedC * 1.3
            let tail = 5.0 + (1.0 - progress) * 9.0
            ctx.stroke(
                Path { path in
                    path.move(to: CGPoint(x: x, y: y))
                    path.addLine(to: CGPoint(x: x - cos(angle) * tail,
                                             y: y - sin(angle) * tail * 0.72))
                },
                with: .linearGradient(
                    Gradient(colors: [base.opacity(alpha), base.opacity(0)]),
                    startPoint: CGPoint(x: x, y: y),
                    endPoint: CGPoint(x: x - cos(angle) * tail, y: y - sin(angle) * tail * 0.72)
                ),
                lineWidth: radius * 0.9
            )
            ctx.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius,
                                            width: radius * 2, height: radius * 2)),
                     with: .color(base.opacity(min(0.75, alpha * 1.6))))
        }
    }

    static func fract(_ v: Double) -> Double { v - floor(v) }
}
