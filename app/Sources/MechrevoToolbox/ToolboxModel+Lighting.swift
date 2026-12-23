import Foundation
import SwiftUI
import AppKit
import MechrevoKit
import os

// MARK: - Keyboard lighting (ITE 8291 HID): per-key editor, profiles, software effects, calibration.
extension ToolboxModel {
    // MARK: - ITE 8291 Per-Key Editor & Profiles

    func paintIteKey(row: Int, col: Int, color: LEDColor? = nil) {
        guard (0..<KeyGrid.rows).contains(row), (0..<KeyGrid.cols).contains(col) else { return }
        var grid = kbdKeys
        while grid.count < KeyGrid.rows { grid.append([LEDColor](repeating: .white, count: KeyGrid.cols)) }
        for r in 0..<KeyGrid.rows where grid[r].count < KeyGrid.cols {
            grid[r].append(contentsOf: [LEDColor](repeating: .white, count: KeyGrid.cols - grid[r].count))
        }
        grid[row][col] = color ?? kbdBrush
        kbdKeys = grid
        kbdIteMode = .perKey
        scheduleIteKeysApply()
    }

    func fillIteKeys(_ color: LEDColor) {
        kbdKeys = KeyGrid.uniform(color)
        kbdIteMode = .perKey
        applyIteLighting()
    }

    func applyIteKeyPattern(_ kind: KeyPattern) {
        kbdKeys = KeyGrid.pattern(kind)
        kbdIteMode = .perKey
        applyIteLighting()
    }

    func scheduleIteKeysApply() {
        keysApplyWorkItem?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.applyIteLighting() }
        keysApplyWorkItem = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: w)
    }

    func saveKbdProfile(slot: Int) {
        guard (1...5).contains(slot) else { return }
        let p = KeyboardLightingProfile(
            mode: kbdIteMode,
            effect: kbdIteEffect,
            speed: kbdSpeed,
            brightness: kbdBrightness,
            palette: kbdPalette,
            direction: kbdDirection,
            reactive: kbdReactive,
            color: kbdColor,
            keys: kbdKeys,
            paletteColors: kbdPaletteColors,
            saveToFlash: kbdSaveToFlash
        )
        if kbdProfiles.count < 5 {
            kbdProfiles.append(contentsOf: Array(repeating: nil, count: 5 - kbdProfiles.count))
        }
        kbdProfiles[slot - 1] = p
        savePreferences()
    }

    func loadKbdProfile(slot: Int) {
        guard (1...5).contains(slot), kbdProfiles.indices.contains(slot - 1), let p = kbdProfiles[slot - 1] else { return }
        kbdIteMode = p.mode
        kbdIteEffect = p.effect
        kbdSpeed = min(11, max(0, p.speed))
        kbdBrightness = min(50, max(0, p.brightness))
        kbdLevel = Ite8291KeyboardController.level(forBrightness: kbdBrightness)
        kbdPalette = p.palette
        kbdDirection = p.direction
        kbdReactive = p.reactive
        kbdColor = p.color
        kbdKeys = p.keys
        kbdPaletteColors = p.paletteColors
        kbdSaveToFlash = p.saveToFlash
        applyIteLighting()
    }

    func deleteKbdProfile(slot: Int) {
        guard (1...5).contains(slot), kbdProfiles.indices.contains(slot - 1) else { return }
        kbdProfiles[slot - 1] = nil
        savePreferences()
    }

}
