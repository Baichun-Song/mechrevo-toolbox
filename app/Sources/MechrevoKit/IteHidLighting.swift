import Foundation
import IOKit
import IOKit.hid

/// RGB color triple (0..255 per channel) for Mechrevo keyboard lighting.
public struct LEDColor: Codable, Equatable, Hashable, Sendable {
    public var r: UInt8
    public var g: UInt8
    public var b: UInt8

    public init(r: UInt8, g: UInt8, b: UInt8) {
        self.r = r
        self.g = g
        self.b = b
    }

    public init?(hex: String) {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else { return nil }
        self.r = UInt8((value >> 16) & 0xFF)
        self.g = UInt8((value >> 8) & 0xFF)
        self.b = UInt8(value & 0xFF)
    }

    public var hexString: String {
        String(format: "#%02X%02X%02X", r, g, b)
    }

    public static let white  = LEDColor(r: 255, g: 255, b: 255)
    public static let cyan   = LEDColor(r: 0, g: 210, b: 255)
    public static let blue   = LEDColor(r: 40, g: 120, b: 255)
    public static let green  = LEDColor(r: 30, g: 220, b: 120)
    public static let orange = LEDColor(r: 255, g: 120, b: 20)
    public static let purple = LEDColor(r: 170, g: 70, b: 255)
    public static let red    = LEDColor(r: 255, g: 45, b: 45)
}

/// Lighting effects supported by the ITE 8291 (048D:600B) keyboard controller.
public enum Ite8291Effect: UInt8, CaseIterable, Identifiable, Codable, Sendable {
    case breathing = 0x02
    case wave = 0x03
    case random = 0x04
    case rainbow = 0x05
    case ripple = 0x06
    case marquee = 0x09
    case raindrop = 0x0A
    case aurora = 0x0E
    case fireworks = 0x11
    /// Software per-key effects matching the Windows control center. Reserved raw values
    /// are never sent to the 8291 hardware effect opcode; they are rendered via 0x16 frames.
    case game = 0x20
    case sine = 0x21

    public var id: UInt8 { rawValue }

    public var title: String {
        switch self {
        case .breathing: return L("Breathing")
        case .wave: return L("Wave")
        case .random: return L("Single Key")
        case .rainbow: return L("Rainbow")
        case .ripple: return L("Ripple")
        case .marquee: return L("Colorful Marquee")
        case .raindrop: return L("Raindrop")
        case .aurora: return L("Aurora")
        case .fireworks: return L("Fireworks")
        case .game: return L("Game")
        case .sine: return L("Sine")
        }
    }

    /// Windows control-center chip order (excluding Solid / Custom which are separate modes).
    public static let windowsOrder: [Ite8291Effect] = [
        .breathing, .wave, .random, .rainbow, .ripple, .raindrop,
        .marquee, .fireworks, .aurora, .game, .sine
    ]

    public var isSoftware: Bool { self == .game || self == .sine }
    public var usesSpeed: Bool { self != .rainbow }
    public var usesColor: Bool { [.breathing, .random, .ripple, .raindrop, .aurora, .fireworks].contains(self) }
    public var usesDirection: Bool { self == .wave || self == .sine }
    public var usesReactive: Bool { [.random, .ripple, .aurora, .fireworks].contains(self) }
}

/// Built-in color palette indices used by ITE 8291 effects.
public enum Ite8291Palette: UInt8, CaseIterable, Identifiable, Codable, Sendable {
    case none = 0
    case red
    case orange
    case yellow
    case green
    case blue
    case teal
    case purple
    case random

    public var id: UInt8 { rawValue }

    public var title: String {
        switch self {
        case .none: return L("None")
        case .red: return L("Red")
        case .orange: return L("Orange")
        case .yellow: return L("Yellow")
        case .green: return L("Green")
        case .blue: return L("Blue")
        case .teal: return L("Teal")
        case .purple: return L("Purple")
        case .random: return L("Random")
        }
    }

    /// Selectable palette colors for effects (excludes `.none`).
    public static let selectable: [Ite8291Palette] = [.red, .orange, .yellow, .green, .blue, .teal, .purple, .random]
}

/// Wave direction for the ITE 8291 `wave` effect.
public enum Ite8291Direction: UInt8, CaseIterable, Identifiable, Codable, Sendable {
    case none = 0
    case right
    case left
    case up
    case down

    public var id: UInt8 { rawValue }

    public var title: String {
        switch self {
        case .none: return L("None")
        case .right: return L("Right")
        case .left: return L("Left")
        case .up: return L("Up")
        case .down: return L("Down")
        }
    }

    public static let selectable: [Ite8291Direction] = [.right, .left, .up, .down]
}

/// Lighting effects supported by the ITE 8233 (048D:7001) coastline light bar.
public enum Ite8291LightBarEffect: UInt8, CaseIterable, Identifiable, Codable, Sendable {
    case solid = 1
    case breathing = 2
    case wave = 3
    case conflict = 4
    case neon = 5
    case meteor = 6

    public var id: UInt8 { rawValue }

    public var title: String {
        switch self {
        case .solid: return L("Solid")
        case .breathing: return L("Breathing")
        case .wave: return L("Wave")
        case .conflict: return L("Conflict")
        case .neon: return L("Neon")
        case .meteor: return L("Meteor")
        }
    }

    public var usesSpeed: Bool { self != .solid }
    public var usesDirection: Bool { self == .wave }
    public var supportsPalette: Bool { self != .solid }
}

/// Flow direction for the light bar `wave` effect (0 = none, 1 = right, 2 = left).
public enum Ite8291LightBarDirection: UInt8, CaseIterable, Identifiable, Codable, Sendable {
    case none = 0
    case right = 1
    case left = 2

    public var id: UInt8 { rawValue }

    public var title: String {
        switch self {
        case .none: return L("None")
        case .right: return L("Right")
        case .left: return L("Left")
        }
    }

    public static let selectable: [Ite8291LightBarDirection] = [.right, .left]
}

/// Full host-side configuration for the coastline light bar.
/// The light bar cannot report its state back (0x88 always returns zeros), so the host keeps it.
public struct Ite8291LightBarConfig: Codable, Equatable, Sendable {
    public var isOn: Bool
    public var effect: Ite8291LightBarEffect
    public var brightness: Int              // 0...100
    public var speed: Int                   // 1 (fastest) ... 10 (slowest)
    public var colors: [LEDColor]           // 7 palette slots
    public var usePalette: Bool             // true = cycle all slots (color index 8), false = slot 1
    public var direction: Ite8291LightBarDirection
    public var saveToFlash: Bool

    public init(
        isOn: Bool = true,
        effect: Ite8291LightBarEffect = .solid,
        brightness: Int = 80,
        speed: Int = 5,
        colors: [LEDColor] = Ite8291LightBarConfig.defaultPalette,
        usePalette: Bool = false,
        direction: Ite8291LightBarDirection = .none,
        saveToFlash: Bool = false
    ) {
        self.isOn = isOn
        self.effect = effect
        self.brightness = brightness
        self.speed = speed
        self.colors = colors
        self.usePalette = usePalette
        self.direction = direction
        self.saveToFlash = saveToFlash
    }

    public static let defaultPalette: [LEDColor] = [
        .red, .orange, LEDColor(r: 255, g: 220, b: 40), .green, .blue,
        LEDColor(r: 0, g: 210, b: 255), .purple,
    ]

    /// Effective color index byte: 1 = palette slot 1 (single color), 8 = cycle the whole palette.
    public var colorIndex: UInt8 { (usePalette && effect.supportsPalette) ? 8 : 1 }
}

/// Native macOS IOHIDManager driver for the ITE 8233 (048D:7001, UsagePage 0xFF03, Usage 2)
/// "coastline" RGB light bar on Tongfang / Uniwill / Mechrevo laptops.
///
/// Protocol (verified against tuxedo-drivers `ite_8291_lb` / iteglow / qwen-barlight-mc):
/// - 8-byte feature payload, Report ID 0. Device selector byte is `0x22` for PID 0x7001.
/// - Set effect: `[0x08, 0x22, effect(1..6), speed(1..10), brightness(0..100), colorIndex(1|8), direction(0..2), save]`.
/// - Set palette color: `[0x14, 0x00, slot(1..7), r, g, b, 0, 0]`.
/// - Firmware query: `[0x80]` -> response bytes 1...4 are major.minor.patch.build.
/// - No "off" command: turn off = solid + brightness 0.
public final class Ite8291LightBarController: @unchecked Sendable {
    public static let vendorID: Int  = 0x048D
    public static let productID: Int = 0x7001
    public static let usagePage: Int = 0xFF03
    public static let usage: Int     = 0x02
    public static let selector: UInt8 = 0x22

    private let lock = NSLock()

    public init() {}

    public func isAvailable() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return withMatchedDevice { _ in true } ?? false
    }

    public func firmwareVersion() -> String? {
        lock.lock(); defer { lock.unlock() }
        return withMatchedDevice { dev -> String? in
            guard let b = self.query(dev, 0x80), b.count >= 5 else { return nil }
            return "\(b[1]).\(b[2]).\(b[3]).\(b[4])"
        } ?? nil
    }

    @discardableResult
    public func apply(_ config: Ite8291LightBarConfig) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return withMatchedDevice { dev -> Bool in
            let on = config.isOn && config.brightness > 0
            if on {
                let palette = Array(config.colors.prefix(7))
                for (i, c) in palette.enumerated() {
                    let slot = UInt8(i + 1)
                    guard self.control(dev, [0x14, 0x00, slot, c.r, c.g, c.b, 0x00, 0x00]) else { return false }
                }
            }
            let effect: UInt8 = on ? config.effect.rawValue : Ite8291LightBarEffect.solid.rawValue
            let speed: UInt8 = on && config.effect.usesSpeed ? UInt8(min(10, max(1, config.speed))) : 1
            let brightness: UInt8 = on ? UInt8(min(100, max(0, config.brightness))) : 0
            let colorIndex: UInt8 = on ? config.colorIndex : 1
            let direction: UInt8 = (on && config.effect.usesDirection) ? config.direction.rawValue : 0
            let save: UInt8 = (on && config.saveToFlash) ? 1 : 0
            return self.control(dev, [0x08, Self.selector, effect, speed, brightness, colorIndex, direction, save])
        } ?? false
    }

    @discardableResult
    public func setPaletteColor(slot: Int, color: LEDColor) -> Bool {
        guard (1...7).contains(slot) else { return false }
        lock.lock(); defer { lock.unlock() }
        return withMatchedDevice { dev in
            self.control(dev, [0x14, 0x00, UInt8(slot), color.r, color.g, color.b, 0x00, 0x00])
        } ?? false
    }

    // MARK: - Private IOHID helpers

    /// Cached IOHIDManager: opening it once avoids rebuilding the whole matching session
    /// on every palette/effect write (each call previously created + closed a manager).
    private var cachedManager: IOHIDManager?

    deinit {
        if let m = cachedManager {
            IOHIDManagerClose(m, IOOptionBits(kIOHIDOptionsTypeNone))
        }
    }

    private func openManager() -> IOHIDManager? {
        if let m = cachedManager { return m }
        guard let m = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone)) as IOHIDManager? else { return nil }
        let matching: [String: Any] = [
            kIOHIDVendorIDKey as String: Self.vendorID,
            kIOHIDProductIDKey as String: Self.productID,
            kIOHIDPrimaryUsagePageKey as String: Self.usagePage,
        ]
        IOHIDManagerSetDeviceMatching(m, matching as CFDictionary)
        guard IOHIDManagerOpen(m, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            IOHIDManagerClose(m, IOOptionBits(kIOHIDOptionsTypeNone))
            return nil
        }
        cachedManager = m
        return m
    }

    private func withMatchedDevice<T>(_ body: (IOHIDDevice) -> T) -> T? {
        guard let manager = openManager() else { return nil }
        guard let cfSet = IOHIDManagerCopyDevices(manager) else { return nil }
        let devices = (cfSet as NSSet).allObjects.compactMap { obj -> IOHIDDevice? in
            let ref = obj as AnyObject
            return CFGetTypeID(ref) == IOHIDDeviceGetTypeID() ? (ref as! IOHIDDevice) : nil
        }
        // Distinguish the light bar from the keyboard on the same usage page by Usage = 0x02.
        let matched = devices.first { dev in
            (IOHIDDeviceGetProperty(dev, kIOHIDPrimaryUsageKey as CFString) as? Int) == Self.usage
        } ?? devices.first
        guard let dev = matched else { return nil }
        guard IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else { return nil }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

        return body(dev)
    }

    @discardableResult
    private func control(_ dev: IOHIDDevice, _ cmd: [UInt8]) -> Bool {
        let payload = Array((cmd + [UInt8](repeating: 0, count: 8)).prefix(8))
        let kr = payload.withUnsafeBufferPointer { buf -> IOReturn in
            guard let base = buf.baseAddress else { return kIOReturnBadArgument }
            return IOHIDDeviceSetReport(dev, kIOHIDReportTypeFeature, 0, base, 8)
        }
        usleep(20_000)
        return kr == kIOReturnSuccess
    }

    private func query(_ dev: IOHIDDevice, _ cmd: UInt8) -> [UInt8]? {
        guard control(dev, [cmd]) else { return nil }
        var buf = [UInt8](repeating: 0, count: 8)
        var len = 8
        let kr = IOHIDDeviceGetReport(dev, kIOHIDReportTypeFeature, 0, &buf, &len)
        usleep(20_000)
        guard kr == kIOReturnSuccess else { return nil }
        return Array(buf.prefix(len))
    }
}

/// Native macOS IOHIDManager driver for Tongfang / Mechrevo ITE 4-Zone USB RGB keyboards
/// (VID `0x048D`, PID `0xCE00`, UsagePage `0xFF12`).
///
/// Protocol notes (cross-verified with OpenRevo & L-Mechrevo):
/// - Feature reports are 8 payload bytes with Report ID 0 (Windows HidD_SetFeature prepends
///   a 0x00 report ID byte for 9 bytes total; macOS IOHIDDeviceSetReport passes `reportID: 0`
///   separately with the 8-byte payload).
/// - Always sets `save = 0` (RAM only) to avoid eFlash wear/corruption on sleep transitions.
/// - Paces writes by 20 ms to prevent ITE MCU USB FIFO overrun.
public final class IteHidKeyboardController: @unchecked Sendable {
    public static let vendorID: Int  = 0x048D
    public static let productID: Int = 0xCE00
    public static let usagePage: Int = 0xFF12

    private static let cmdControl: UInt8      = 0x08
    private static let cmdZoneColor: UInt8    = 0x14
    private static let controlKeyboard: UInt8 = 0x02
    private static let blankKeyboard: UInt8   = 0x00

    private static let brightnessMap: [UInt8] = [0, 8, 22, 36, 50]
    private static let speedMap: [UInt8]      = [10, 7, 5, 3, 1]
    private static let rainbowPalette: [(UInt8, UInt8, UInt8)] = [
        (255, 0, 0),
        (0, 180, 0),
        (0, 0, 255),
        (255, 0, 255),
    ]

    private let lock = NSLock()

    public init() {}

    /// Returns true if a physical ITE 048D:CE00 (UsagePage 0xFF12) keyboard HID interface is attached.
    public func isAvailable() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return withMatchedDevice { _ in true } ?? false
    }

    public func setOff() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return withMatchedDevice { dev in
            _ = self.sendFeature(dev, [Self.cmdControl, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00])
            return self.sendFeature(dev, [Self.cmdControl, Self.controlKeyboard, 0xFF, 0x01, 0x32, 0x00, 0x00, 0x00])
        } ?? false
    }

    /// Sets all 4 zones to the given color (or 4 distinct zone colors) in static mode.
    /// `brightnessLevel`: 0 (off) .. 4 (max).
    public func setStatic(color: LEDColor, brightnessLevel: Int) -> Bool {
        setStatic(zones: [color, color, color, color], brightnessLevel: brightnessLevel)
    }

    public func setStatic(zones: [LEDColor], brightnessLevel: Int) -> Bool {
        let lvl = min(4, max(0, brightnessLevel))
        if lvl == 0 { return setOff() }
        let light = Self.brightnessMap[lvl]

        lock.lock(); defer { lock.unlock() }
        return withMatchedDevice { dev in
            for idx in 0..<4 {
                let c = idx < zones.count ? zones[idx] : (zones.first ?? .white)
                _ = self.sendFeature(dev, [Self.cmdZoneColor, Self.blankKeyboard, UInt8(idx + 1), c.r, c.g, c.b, 0x00, 0x00])
            }
            return self.sendFeature(dev, [Self.cmdControl, Self.controlKeyboard, 0x01, 0x05, light, 0x08, 0x00, 0x00])
        } ?? false
    }

    public func setBreathing(color: LEDColor, brightnessLevel: Int, speedIndex: Int = 2) -> Bool {
        let lvl = min(4, max(0, brightnessLevel))
        if lvl == 0 { return setOff() }
        let light = Self.brightnessMap[lvl]
        let speed = Self.speedMap[min(4, max(0, speedIndex))]

        lock.lock(); defer { lock.unlock() }
        return withMatchedDevice { dev in
            for zone in UInt8(1)...UInt8(4) {
                _ = self.sendFeature(dev, [Self.cmdZoneColor, Self.blankKeyboard, zone, color.r, color.g, color.b, 0x00, 0x00])
            }
            return self.sendFeature(dev, [Self.cmdControl, Self.controlKeyboard, 0x02, speed, light, 0x08, 0x00, 0x00])
        } ?? false
    }

    public func setRainbow(brightnessLevel: Int, speedIndex: Int = 2) -> Bool {
        let lvl = min(4, max(0, brightnessLevel))
        if lvl == 0 { return setOff() }
        let light = Self.brightnessMap[lvl]
        let speed = Self.speedMap[min(4, max(0, speedIndex))]

        lock.lock(); defer { lock.unlock() }
        return withMatchedDevice { dev in
            for (idx, rgb) in Self.rainbowPalette.enumerated() {
                _ = self.sendFeature(dev, [Self.cmdZoneColor, Self.blankKeyboard, UInt8(idx + 1), rgb.0, rgb.1, rgb.2, 0x00, 0x00])
            }
            // Effect 0x03 = smooth RGB wave across all 4 zones
            return self.sendFeature(dev, [Self.cmdControl, Self.controlKeyboard, 0x03, speed, light, 0x08, 0x01, 0x00])
        } ?? false
    }

    // MARK: - Private IOHID helpers

    /// Cached IOHIDManager for the 4-zone keyboard (048D:CE00); reused across writes.
    private var cachedManager: IOHIDManager?

    deinit {
        if let m = cachedManager {
            IOHIDManagerClose(m, IOOptionBits(kIOHIDOptionsTypeNone))
        }
    }

    private func openManager() -> IOHIDManager? {
        if let m = cachedManager { return m }
        guard let m = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone)) as IOHIDManager? else { return nil }
        let matching: [String: Any] = [
            kIOHIDVendorIDKey as String: Self.vendorID,
            kIOHIDProductIDKey as String: Self.productID,
            kIOHIDPrimaryUsagePageKey as String: Self.usagePage,
        ]
        IOHIDManagerSetDeviceMatching(m, matching as CFDictionary)
        guard IOHIDManagerOpen(m, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            IOHIDManagerClose(m, IOOptionBits(kIOHIDOptionsTypeNone))
            return nil
        }
        cachedManager = m
        return m
    }

    private func withMatchedDevice<T>(_ body: (IOHIDDevice) -> T) -> T? {
        guard let manager = openManager() else { return nil }
        guard let cfSet = IOHIDManagerCopyDevices(manager) else { return nil }
        let devices = (cfSet as NSSet).allObjects.compactMap { obj -> IOHIDDevice? in
            let ref = obj as AnyObject
            return CFGetTypeID(ref) == IOHIDDeviceGetTypeID() ? (ref as! IOHIDDevice) : nil
        }
        guard let dev = devices.first else { return nil }

        let devOpen = IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone))
        guard devOpen == kIOReturnSuccess else { return nil }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

        return body(dev)
    }

    private func sendFeature(_ dev: IOHIDDevice, _ payload: [UInt8]) -> Bool {
        let kr = payload.withUnsafeBufferPointer { buf -> IOReturn in
            guard let base = buf.baseAddress else { return kIOReturnBadArgument }
            return IOHIDDeviceSetReport(dev, kIOHIDReportTypeFeature, 0, base, buf.count)
        }
        // Safe pacing interval to prevent ITE MCU USB FIFO overrun.
        usleep(20_000)
        return kr == kIOReturnSuccess
    }
}

/// Native macOS IOHIDManager driver for ITE 8291 USB RGB keyboards
/// (VID `0x048D`, PID `0x600B`, UsagePage `0xFF03`), used on newer Mechrevo / Tongfang models.
///
/// Protocol (cross-checked with YYavic Control Center / pobrn ite8291r3-ctl layout):
/// - 8-byte feature reports with Report ID 0.
/// - Effect command: `[0x08, 0x02, effect, speed(0..11), brightness(0..50), color, direction, save]`.
/// - User mode (per-key static color): effect `0x33`, then 6 rows x (feature `[0x16, 0x00, row]`
///   followed by a 64-byte output report holding planar B/G/R for 21 columns).
public final class Ite8291KeyboardController: @unchecked Sendable {
    public static let vendorID: Int  = 0x048D
    public static let productID: Int = 0x600B
    public static let usagePage: Int = 0xFF03

    private static let cmdOff: UInt8      = 0x08
    private static let cmdEffect: UInt8   = 0x08
    private static let cmdUserMode: UInt8 = 0x08
    private static let cmdUserRow: UInt8  = 0x16
    private static let cmdPalette: UInt8  = 0x14
    private static let cmdQueryState: UInt8 = 0x88

    private static let effectBreathing: UInt8  = 0x02
    private static let effectRainbow: UInt8    = 0x05
    private static let effectUserMode: UInt8   = 0x33

    private static let rows = 6
    private static let cols = 21

    private static let brightnessMap: [UInt8] = [0, 12, 25, 38, 50]
    private static let speedMap: [UInt8]      = [11, 8, 5, 3, 1]

    /// Default contents of the 7 hardware palette slots (matches the built-in palette order).
    public static let defaultPaletteColors: [LEDColor] = [
        .red, .orange, LEDColor(r: 255, g: 220, b: 40), .green, .blue,
        LEDColor(r: 0, g: 210, b: 255), .purple,
    ]

    /// Maps a raw 0...50 device brightness to the legacy 0...4 level used by Fn hotkeys and HUD.
    public static func level(forBrightness value: Int) -> Int {
        let raw = min(50, max(0, value))
        switch raw {
        case 0: return 0
        case 1...12: return 1
        case 13...25: return 2
        case 26...38: return 3
        default: return 4
        }
    }

    /// Legacy 0...4 level to raw 0...50 device brightness.
    public static func brightness(forLevel level: Int) -> Int {
        let lvl = min(4, max(0, level))
        return Int(brightnessMap[lvl])
    }

    public struct State: Sendable {
        public let isOff: Bool
        public let effect: UInt8
        public let speed: UInt8
        public let brightness: UInt8
        public let color: UInt8
        public let direction: UInt8

        public var brightnessLevel: Int {
            guard !isOff else { return 0 }
            switch brightness {
            case 0: return 0
            case 1...12: return 1
            case 13...25: return 2
            case 26...38: return 3
            default: return 4
            }
        }

        public var isRainbow: Bool { !isOff && effect == 0x05 }
        public var effectKind: Ite8291Effect? { Ite8291Effect(rawValue: effect) }
        public var palette: Ite8291Palette { Ite8291Palette(rawValue: color) ?? .none }
        public var directionKind: Ite8291Direction { Ite8291Direction(rawValue: direction) ?? .none }
        public var isReactive: Bool { (effectKind?.usesReactive ?? false) && direction != 0 }
    }

    private let lock = NSLock()

    public init() {}

    public func isAvailable() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return withMatchedDevice { _ in true } ?? false
    }

    public func firmwareVersion() -> String? {
        lock.lock(); defer { lock.unlock() }
        return withMatchedDevice { dev -> String? in
            guard let b = self.query(dev, 0x80), b.count >= 5 else { return nil }
            return "\(b[1]).\(b[2]).\(b[3]).\(b[4])"
        } ?? nil
    }

    public func readState() -> State? {
        lock.lock(); defer { lock.unlock() }
        return withMatchedDevice { dev -> State? in
            guard let b = self.query(dev, Self.cmdQueryState), b.count >= 8 else { return nil }
            return State(
                isOff: b[1] == 1,
                effect: b[2],
                speed: b[3],
                brightness: b[4],
                color: b[5],
                direction: b[6]
            )
        } ?? nil
    }

    public func setOff() -> Bool {
        lock.lock(); defer { lock.unlock() }
        return withMatchedDevice { dev in
            self.control(dev, [Self.cmdOff, 0x01])
        } ?? false
    }

    /// Sets all keys to one static color using the keyboard's per-key user mode.
    public func setStatic(color: LEDColor, brightnessLevel: Int, save: Bool = false) -> Bool {
        let lvl = min(4, max(0, brightnessLevel))
        if lvl == 0 { return setOff() }
        return setStatic(color: color, brightness: Int(Self.brightnessMap[lvl]), save: save)
    }

    /// Sets all keys to one static color with a raw device brightness value (0...50).
    public func setStatic(color: LEDColor, brightness: Int, save: Bool = false) -> Bool {
        let raw = min(50, max(0, brightness))
        if raw == 0 { return setOff() }
        let row = [LEDColor](repeating: color, count: Self.cols)
        return setKeys([row], brightness: raw, save: save)
    }

    /// Writes a 6x21 per-key color map using the keyboard's user mode (0x33).
    /// `colors` may be shorter than 6 rows / 21 columns; missing cells are filled with the first color.
    public func setKeys(_ colors: [[LEDColor]], brightness: Int, save: Bool = false) -> Bool {
        let raw = min(50, max(0, brightness))
        if raw == 0 { return setOff() }
        let fallback = colors.first?.first ?? LEDColor(r: 255, g: 255, b: 255)

        lock.lock(); defer { lock.unlock() }
        return withMatchedDevice { dev in
            guard self.control(dev, [Self.cmdUserMode, 0x02, Self.effectUserMode, 0x00, UInt8(raw), 0x00, 0x00, save ? 1 : 0]) else {
                return false
            }
            var payload = [UInt8](repeating: 0, count: 64)
            for row in 0..<Self.rows {
                let cells = row < colors.count ? colors[row] : []
                payload = [UInt8](repeating: 0, count: 64)
                for col in 0..<Self.cols {
                    let c = col < cells.count ? cells[col] : fallback
                    payload[col] = c.b
                    payload[21 + col] = c.g
                    payload[42 + col] = c.r
                }
                guard self.control(dev, [Self.cmdUserRow, 0x00, UInt8(row)]) else { return false }
                guard self.sendOutput(dev, payload) else { return false }
            }
            return true
        } ?? false
    }

    public func setRainbow(brightnessLevel: Int, speedIndex: Int = 2) -> Bool {
        setEffect(.rainbow, brightnessLevel: brightnessLevel)
    }

    public func setBreathing(color: LEDColor, brightnessLevel: Int, speed: Int = 5, save: Bool = false) -> Bool {
        let lvl = min(4, max(0, brightnessLevel))
        if lvl == 0 { return setOff() }
        return setBreathing(color: color, brightness: Int(Self.brightnessMap[lvl]), speed: speed, save: save)
    }

    /// Breathing effect with a raw device brightness value (0...50) and a custom color in palette slot 1.
    public func setBreathing(color: LEDColor, brightness: Int, speed: Int = 5, save: Bool = false) -> Bool {
        let raw = min(50, max(0, brightness))
        if raw == 0 { return setOff() }
        let speedByte = UInt8(min(11, max(0, speed)))

        lock.lock(); defer { lock.unlock() }
        return withMatchedDevice { dev in
            // Put the requested color into palette slot 1, then run breathing with color index 1.
            guard self.control(dev, [Self.cmdPalette, 0x00, 0x01, color.r, color.g, color.b]) else { return false }
            return self.control(dev, [Self.cmdEffect, 0x02, Self.effectBreathing, speedByte, UInt8(raw), 0x01, 0x00, save ? 1 : 0])
        } ?? false
    }

    /// Full-control effect command for the ITE 8291 keyboard.
    /// `speed` is 0...11 (device units, lower = slower); `brightnessLevel` is 0...4.
    public func setEffect(
        _ effect: Ite8291Effect,
        speed: Int = 5,
        brightnessLevel: Int = 2,
        palette: Ite8291Palette = .random,
        direction: Ite8291Direction = .right,
        reactive: Bool = false,
        save: Bool = false
    ) -> Bool {
        let lvl = min(4, max(0, brightnessLevel))
        if lvl == 0 { return setOff() }
        return setEffect(
            effect,
            speed: speed,
            brightness: Int(Self.brightnessMap[lvl]),
            palette: palette,
            direction: direction,
            reactive: reactive,
            save: save
        )
    }

    /// Full-control effect command with a raw device brightness value (0...50).
    public func setEffect(
        _ effect: Ite8291Effect,
        speed: Int = 5,
        brightness: Int,
        palette: Ite8291Palette = .random,
        direction: Ite8291Direction = .right,
        reactive: Bool = false,
        save: Bool = false
    ) -> Bool {
        let raw = min(50, max(0, brightness))
        if raw == 0 { return setOff() }
        let speedByte: UInt8 = effect.usesSpeed ? UInt8(min(11, max(0, speed))) : 0
        let colorByte: UInt8 = effect.usesColor ? palette.rawValue : 0
        let dirByte: UInt8
        if effect.usesDirection {
            dirByte = direction.rawValue
        } else if effect.usesReactive {
            dirByte = reactive ? 1 : 0
        } else {
            dirByte = 0
        }

        lock.lock(); defer { lock.unlock() }
        return withMatchedDevice { dev in
            self.control(dev, [Self.cmdEffect, 0x02, effect.rawValue, speedByte, UInt8(raw), colorByte, dirByte, save ? 1 : 0])
        } ?? false
    }

    /// Adjusts brightness only (uses the dedicated 0x09 brightness command).
    public func setBrightnessLevel(_ level: Int) -> Bool {
        let lvl = min(4, max(0, level))
        if lvl == 0 { return setOff() }
        return setBrightness(Int(Self.brightnessMap[lvl]))
    }

    /// Adjusts brightness with a raw device value (0...50), preserving the active effect.
    public func setBrightness(_ value: Int) -> Bool {
        let raw = min(50, max(0, value))
        if raw == 0 { return setOff() }
        lock.lock(); defer { lock.unlock() }
        return withMatchedDevice { dev in
            self.control(dev, [0x09, 0x02, UInt8(raw)])
        } ?? false
    }

    /// Overrides one of the 7 built-in palette slots (1...7) with an arbitrary RGB color.
    public func setPaletteColor(slot: Int, color: LEDColor) -> Bool {
        guard (1...7).contains(slot) else { return false }
        lock.lock(); defer { lock.unlock() }
        return withMatchedDevice { dev in
            self.control(dev, [Self.cmdPalette, 0x00, UInt8(slot), color.r, color.g, color.b])
        } ?? false
    }

    // MARK: - Private IOHID helpers

    /// Cached IOHIDManager for the ITE 8291 keyboard (048D:600B, UsagePage 0xFF03).
    /// Each operation still opens/closes the device (so unplug/replug is picked up), but the
    /// expensive manager create + matching + open happens once.
    private var cachedManager: IOHIDManager?

    deinit {
        if let m = cachedManager {
            IOHIDManagerClose(m, IOOptionBits(kIOHIDOptionsTypeNone))
        }
    }

    private func openManager() -> IOHIDManager? {
        if let m = cachedManager { return m }
        guard let m = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone)) as IOHIDManager? else { return nil }
        let matching: [String: Any] = [
            kIOHIDVendorIDKey as String: Self.vendorID,
            kIOHIDProductIDKey as String: Self.productID,
            kIOHIDPrimaryUsagePageKey as String: Self.usagePage,
        ]
        IOHIDManagerSetDeviceMatching(m, matching as CFDictionary)
        guard IOHIDManagerOpen(m, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            IOHIDManagerClose(m, IOOptionBits(kIOHIDOptionsTypeNone))
            return nil
        }
        cachedManager = m
        return m
    }

    private func withMatchedDevice<T>(_ body: (IOHIDDevice) -> T) -> T? {
        guard let manager = openManager() else { return nil }
        guard let cfSet = IOHIDManagerCopyDevices(manager) else { return nil }
        let devices = (cfSet as NSSet).allObjects.compactMap { obj -> IOHIDDevice? in
            let ref = obj as AnyObject
            return CFGetTypeID(ref) == IOHIDDeviceGetTypeID() ? (ref as! IOHIDDevice) : nil
        }
        guard let dev = devices.first else { return nil }

        let devOpen = IOHIDDeviceOpen(dev, IOOptionBits(kIOHIDOptionsTypeNone))
        guard devOpen == kIOReturnSuccess else { return nil }
        defer { IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone)) }

        return body(dev)
    }

    @discardableResult
    private func control(_ dev: IOHIDDevice, _ cmd: [UInt8]) -> Bool {
        let payload = Array((cmd + [UInt8](repeating: 0, count: 8)).prefix(8))
        let kr = payload.withUnsafeBufferPointer { buf -> IOReturn in
            guard let base = buf.baseAddress else { return kIOReturnBadArgument }
            return IOHIDDeviceSetReport(dev, kIOHIDReportTypeFeature, 0, base, 8)
        }
        usleep(15_000)
        return kr == kIOReturnSuccess
    }

    private func query(_ dev: IOHIDDevice, _ cmd: UInt8) -> [UInt8]? {
        guard control(dev, [cmd]) else { return nil }
        var buf = [UInt8](repeating: 0, count: 8)
        var len = 8
        let kr = IOHIDDeviceGetReport(dev, kIOHIDReportTypeFeature, 0, &buf, &len)
        usleep(15_000)
        guard kr == kIOReturnSuccess else { return nil }
        return Array(buf.prefix(len))
    }

    private func sendOutput(_ dev: IOHIDDevice, _ payload: [UInt8]) -> Bool {
        var data = payload
        let kr = data.withUnsafeMutableBufferPointer { buf -> IOReturn in
            guard let base = buf.baseAddress else { return kIOReturnBadArgument }
            return IOHIDDeviceSetReport(dev, kIOHIDReportTypeOutput, 0, base, buf.count)
        }
        usleep(15_000)
        return kr == kIOReturnSuccess
    }
}


/// Quick per-key patterns offered by the key editor.
public enum KeyPattern: String, CaseIterable, Identifiable {
    case rainbow, fire, ocean, night, white

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .rainbow: return L("Rainbow")
        case .fire:    return L("Fire")
        case .ocean:   return L("Ocean")
        case .night:   return L("Night")
        case .white:   return L("White")
        }
    }

    /// Resolved 6x21 color grid for this pattern.
    public var grid: [[LEDColor]] { KeyGrid.pattern(self) }
}

/// 6 x 21 key matrix helpers for the ITE 8291 per-key mode.
public enum KeyGrid {
    public static let rows = 6
    public static let cols = 21

    public static func uniform(_ color: LEDColor) -> [[LEDColor]] {
        Array(repeating: Array(repeating: color, count: cols), count: rows)
    }

    public static func pattern(_ kind: KeyPattern) -> [[LEDColor]] {
        switch kind {
        case .rainbow:
            return (0..<rows).map { _ in
                (0..<cols).map { c in hsv(Double(c) / Double(cols), 1, 1) }
            }
        case .fire:
            return (0..<rows).map { r in
                (0..<cols).map { _ in hsv(Double(rows - 1 - r) * 0.025, 1, 1) }
            }
        case .ocean:
            return (0..<rows).map { r in
                (0..<cols).map { c in hsv(0.5 + Double(c) / Double(cols) * 0.15, 1, 0.5 + Double(r) * 0.1) }
            }
        case .night:
            return (0..<rows).map { _ in
                (0..<cols).map { c in hsv(0.72 - Double(c) / Double(cols) * 0.1, 0.9, 0.8) }
            }
        case .white:
            return uniform(.white)
        }
    }

    /// HSV (h 0...1, s 0...1, v 0...1) to LEDColor.
    public static func hsv(_ h: Double, _ s: Double, _ v: Double) -> LEDColor {
        let hh = (h.truncatingRemainder(dividingBy: 1) + 1).truncatingRemainder(dividingBy: 1) * 6
        let i = Int(hh) % 6
        let f = hh - Double(Int(hh))
        let p = v * (1 - s)
        let q = v * (1 - f * s)
        let t = v * (1 - (1 - f) * s)
        let (r, g, b): (Double, Double, Double)
        switch i {
        case 0: (r, g, b) = (v, t, p)
        case 1: (r, g, b) = (q, v, p)
        case 2: (r, g, b) = (p, v, t)
        case 3: (r, g, b) = (p, q, v)
        case 4: (r, g, b) = (t, p, v)
        default: (r, g, b) = (v, p, q)
        }
        return LEDColor(r: UInt8(max(0, min(255, r * 255))),
                        g: UInt8(max(0, min(255, g * 255))),
                        b: UInt8(max(0, min(255, b * 255))))
    }
}

