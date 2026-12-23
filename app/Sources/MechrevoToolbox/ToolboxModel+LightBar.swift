import Foundation
import SwiftUI
import AppKit
import MechrevoKit
import os

// MARK: - ITE 8233 coastline light bar: config, effect/color/palette previews.
extension ToolboxModel {
    // MARK: - ITE 8233 Coastline Light Bar

    func currentLightBarConfig() -> Ite8291LightBarConfig {
        var colors = lbColors
        while colors.count < 7 { colors.append(.white) }
        return Ite8291LightBarConfig(
            isOn: lbEnabled,
            effect: lbEffect,
            brightness: lbBrightness,
            speed: lbSpeed,
            colors: Array(colors.prefix(7)),
            usePalette: lbMultiColor,
            direction: lbDirection,
            saveToFlash: lbSaveToFlash
        )
    }

    func applyIteLightBar(
        enabled: Bool? = nil,
        effect: Ite8291LightBarEffect? = nil,
        brightness: Int? = nil,
        speed: Int? = nil,
        colors: [LEDColor]? = nil,
        multiColor: Bool? = nil,
        direction: Ite8291LightBarDirection? = nil,
        saveToFlash: Bool? = nil,
        showOnSleepAC: Bool? = nil
    ) {
        if let enabled { lbEnabled = enabled }
        if let effect { lbEffect = effect }
        if let brightness { lbBrightness = min(100, max(0, brightness)) }
        if let speed { lbSpeed = min(10, max(1, speed)) }
        if let colors { lbColors = Array(colors.prefix(7)) }
        if let multiColor { lbMultiColor = multiColor }
        if let direction { lbDirection = direction }
        if let saveToFlash { lbSaveToFlash = saveToFlash }
        if let showOnSleepAC { lbShowOnSleepAC = showOnSleepAC }
        savePreferences()
        noteLightingActivity()

        guard device != nil, capabilities.supportsLightBar else { return }
        submitLightBar(currentLightBarConfig())
    }

    /// Light bar writes are ~8 feature reports at 20 ms each — keep them off the main actor.
    func submitLightBar(_ cfg: Ite8291LightBarConfig) {
        guard let dev = device else { return }
        lightingWriter.submit { [weak self] in
            let failure: String?
            do {
                try dev.setIte8291LightBar(cfg)
                failure = nil
            } catch {
                failure = error.localizedDescription
            }
            Task { @MainActor [weak self] in self?.lastError = failure }
        }
    }

    func setIteLightBarColor(_ color: LEDColor) {
        var arr = lbColors
        while arr.count < 7 { arr.append(.white) }
        arr[0] = color
        applyIteLightBar(colors: arr, multiColor: false)
    }

    func setIteLightBarPaletteColor(slot: Int, color: LEDColor) {
        guard (1...7).contains(slot) else { return }
        var arr = lbColors
        while arr.count < 7 { arr.append(.white) }
        arr[slot - 1] = color
        applyIteLightBar(colors: arr)
    }

    func scheduleLightBarApply() {
        lbApplyWorkItem?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.applyIteLightBar() }
        lbApplyWorkItem = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: w)
    }

    /// Live color-picker preview for the light bar single color.
    func previewIteLightBarColor(_ color: LEDColor) {
        var arr = lbColors
        while arr.count < 7 { arr.append(.white) }
        arr[0] = color
        lbColors = arr
        lbMultiColor = false
        savePreferences()
        scheduleLightBarApply()
    }

    /// Live color-picker preview for a light bar palette slot (1...7).
    func previewIteLightBarPaletteColor(slot: Int, color: LEDColor) {
        guard (1...7).contains(slot) else { return }
        var arr = lbColors
        while arr.count < 7 { arr.append(.white) }
        arr[slot - 1] = color
        lbColors = arr
        savePreferences()
        scheduleLightBarApply()
    }

    func reapplyKeyboardLighting() {
        guard device != nil else { return }
        if capabilities.keyboardBackend == .ite8291HID {
            writeLighting(currentLightingPlan())
        } else if kbdLevel > 0 {
            applyKeyboardLighting()
        }
    }

    func applyKeyboardLevelFromHotkey(_ lvl: Int, showFeedbackHUD: Bool) {
        if capabilities.keyboardBackend == .ite8291HID {
            applyIteLighting(level: lvl, showFeedbackHUD: showFeedbackHUD)
        } else {
            applyKeyboardLighting(
                effect: lvl == 0 ? .off : (kbdEffect == .off ? .staticColor : kbdEffect),
                level: lvl,
                showFeedbackHUD: showFeedbackHUD
            )
        }
    }

}
