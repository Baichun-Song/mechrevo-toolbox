import SwiftUI
import AppKit

/// HarmonyOS 7 inspired ambient-motion layer:
/// - 光随指动 (pointer-tracked point light)
/// - 光线勾勒 (edge light tracing around the glass surface)
/// - 波动场 (click ripples that displace ambient particles)
/// - 非线性形变 (non-uniform elastic press deformation)
/// All effects are additive, gated by Reduce Motion / Reduce Transparency, and
/// share one user-selectable intensity level.
enum HarmonyMotionLevel: String, CaseIterable, Identifiable {
    case off, subtle, standard, vivid
    static let key = "harmonyMotionLevel"
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .off:      return "Off"
        case .subtle:   return "Motion Gentle"
        case .standard: return "Motion Balanced"
        case .vivid:    return "Motion Vivid"
        }
    }

    var gain: Double {
        switch self {
        case .off:      return 0
        case .subtle:   return 0.48
        case .standard: return 1.0
        case .vivid:    return 1.65
        }
    }
}

/// HarmonyOS HDS motion timings & spring damping, expressed in SwiftUI.
enum HarmonyMotionSpec {
    static let colorChange: Double = 0.10   // 100 ms — color / opacity
    static let localChange: Double = 0.20   // 200 ms — local component state
    static let sceneChange: Double = 0.35   // 350 ms — full-surface transition
    /// Standard easing cubic-bezier(0.40, 0, 0.20, 1).
    static let standard = Animation.timingCurve(0.40, 0, 0.20, 1, duration: localChange)
    static let decelerate = Animation.timingCurve(0.00, 0, 0.40, 1, duration: sceneChange)
    /// Non-linear press deformation: slight overshoot on release.
    static let press = Animation.spring(response: 0.24, dampingFraction: 0.58)
    static let release = Animation.spring(response: 0.30, dampingFraction: 0.72)
}

struct HarmonyRipple: Equatable {
    let origin: CGPoint
    let time: Date
}

/// ProMotion-aware frame pacing controlled by MotionLab (default 60 Hz, up to 240 Hz).
enum DisplayRefresh {
    static var maxHz: Double { MotionLab.shared.renderHz }
    static var now: Double { MotionLab.shared.time() }
    static var date: Date { Date(timeIntervalSinceReferenceDate: now) }
}

/// Pointer-tracked light, edge tracing and ripple rings drawn inside the shared canvas.
enum HarmonyMotionRenderer {
    static func draw(ctx: GraphicsContext, size: CGSize, now: Date,
                     point: CGPoint, lastMove: Date, ripples: [HarmonyRipple],
                     gain: Double, dark: Bool) {
        guard gain > 0, MotionLab.shared.pointerEnabled,
              size.width > 4, size.height > 4 else { return }
        let tint = dark ? Color(red: 0.70, green: 0.86, blue: 1.0)
                        : Color(red: 0.36, green: 0.62, blue: 1.0)
        let warm = Color(red: 0.96, green: 0.28, blue: 0.36)
        let active = max(0, 1 - now.timeIntervalSince(lastMove) / 1.15) * gain

        if active > 0.005 {
            let px = min(max(point.x, 0), size.width)
            let py = min(max(point.y, 0), size.height)
            let radius = min(size.width, size.height) * 0.72 + 60
            ctx.fill(Path(ellipseIn: CGRect(x: px - radius, y: py - radius,
                                            width: radius * 2, height: radius * 2)),
                     with: .radialGradient(
                        Gradient(colors: [tint.opacity((dark ? 0.16 : 0.22) * active),
                                          tint.opacity((dark ? 0.05 : 0.08) * active),
                                          tint.opacity(0)]),
                        center: CGPoint(x: px, y: py), startRadius: 0, endRadius: radius))
            let core = 26 * (0.8 + gain * 0.2)
            ctx.fill(Path(ellipseIn: CGRect(x: px - core, y: py - core,
                                            width: core * 2, height: core * 2)),
                     with: .radialGradient(
                        Gradient(colors: [Color.white.opacity((dark ? 0.13 : 0.28) * active),
                                          Color.white.opacity(0)]),
                        center: CGPoint(x: px, y: py), startRadius: 0, endRadius: core))
            let edge = RoundedRectangle(cornerRadius: 24, style: .continuous)
                .path(in: CGRect(x: 0.75, y: 0.75, width: size.width - 1.5, height: size.height - 1.5))
            let edgeAlpha = (dark ? 0.42 : 0.62) * active
            ctx.stroke(edge,
                       with: .linearGradient(
                        Gradient(colors: [tint.opacity(0), tint.opacity(edgeAlpha * 0.35),
                                          Color.white.opacity(edgeAlpha),
                                          warm.opacity(edgeAlpha * 0.55), tint.opacity(0)]),
                        startPoint: CGPoint(x: max(0, px - size.width * 0.65), y: 0),
                        endPoint: CGPoint(x: min(size.width, px + size.width * 0.65), y: size.height)),
                       lineWidth: 1.15)
        }

        for r in ripples {
            let age = now.timeIntervalSince(r.time)
            guard age >= 0, age <= 0.78 else { continue }
            let p = age / 0.78
            let env = sin(p * .pi) * gain
            let radius = 12 + p * max(size.width, size.height) * 0.52
            ctx.stroke(Path(ellipseIn: CGRect(x: r.origin.x - radius, y: r.origin.y - radius,
                                              width: radius * 2, height: radius * 2)),
                       with: .color(tint.opacity((dark ? 0.24 : 0.32) * env)),
                       lineWidth: max(0.5, 1.6 * (1 - p)))
        }
    }
}

/// Ambient motion intensity (Off is unified with Particle Light "No Particles").
struct SettingsHarmonyMotionRow: View {
    @AppStorage(HarmonyMotionLevel.key) private var levelRaw = HarmonyMotionLevel.standard.rawValue
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 3)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(HarmonyMotionLevel.allCases.filter { $0 != .off }) { item in
                SettingsOptionTile(title: item.title, active: levelRaw == item.rawValue,
                                   action: { levelRaw = item.rawValue }) {
                    HarmonyMotionIcon(level: item)
                }
            }
        }
    }
}

private struct HarmonyMotionIcon: View {
    let level: HarmonyMotionLevel

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(0.05))
            if level != .off {
                let r = 4.0 + level.gain * 4.0
                Circle()
                    .fill(RadialGradient(
                        colors: [Color(red: 0.40, green: 0.76, blue: 1.0).opacity(0.75),
                                 Color(red: 0.40, green: 0.76, blue: 1.0).opacity(0)],
                        center: .center, startRadius: 0, endRadius: r
                    ))
                    .frame(width: r * 2, height: r * 2)
                    .offset(x: 4, y: -3)
                Circle()
                    .stroke(Color.white.opacity(0.85), lineWidth: 1.2)
                    .frame(width: 5, height: 5)
                    .offset(x: 4, y: -3)
            }
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color(red: 0.94, green: 0.22, blue: 0.30)
                    .opacity(level == .off ? 0.20 : 0.35 + level.gain * 0.30), lineWidth: 1)
        }
        .frame(height: 32)
    }
}
