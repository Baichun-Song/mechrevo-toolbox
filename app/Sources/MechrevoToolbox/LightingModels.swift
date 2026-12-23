import Foundation
import AppKit
import SwiftUI
import MechrevoKit

/// Operating mode for the ITE 8291 keyboard lighting panel.
enum IteKeyboardMode: String, Codable, CaseIterable, Identifiable {
    case effect
    case solid
    case perKey

    var id: String { rawValue }

    var title: String {
        switch self {
        case .effect: return L("Effect")
        case .solid:  return L("Solid Color")
        case .perKey: return L("Per-Key")
        }
    }
}

/// Snapshot of the keyboard lighting setup, stored in one of 5 profile slots.
struct KeyboardLightingProfile: Codable, Equatable {
    var mode: IteKeyboardMode
    var effect: Ite8291Effect
    var speed: Int
    var brightness: Int
    var palette: Ite8291Palette
    var direction: Ite8291Direction
    var reactive: Bool
    var color: LEDColor
    var keys: [[LEDColor]]
    var paletteColors: [LEDColor]
    var saveToFlash: Bool
}

extension Color {
    init(led: LEDColor) {
        self.init(.sRGB,
                  red: Double(led.r) / 255.0,
                  green: Double(led.g) / 255.0,
                  blue: Double(led.b) / 255.0,
                  opacity: 1.0)
    }

    /// Converts a SwiftUI Color back to an 8-bit RGB triple (sRGB).
    func toLED() -> LEDColor? {
        guard let ns = NSColor(self).usingColorSpace(.sRGB) else { return nil }
        func byte(_ v: CGFloat) -> UInt8 { UInt8(max(0, min(255, Int((v * 255).rounded())))) }
        return LEDColor(r: byte(ns.redComponent), g: byte(ns.greenComponent), b: byte(ns.blueComponent))
    }
}
