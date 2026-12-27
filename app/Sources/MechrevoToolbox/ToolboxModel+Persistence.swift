import Foundation
import SwiftUI
import AppKit
import MechrevoKit
import os

// MARK: - Preferences load / coalesced save.
extension ToolboxModel {
    // MARK: - Persistence

    func loadPreferences() {
        let d = UserDefaults.standard
        if d.object(forKey: Keys.manualCpu) != nil { manualCpuPercent = d.integer(forKey: Keys.manualCpu) }
        if d.object(forKey: Keys.manualGpu) != nil { manualGpuPercent = d.integer(forKey: Keys.manualGpu) }
        if d.object(forKey: Keys.linkManual) != nil { linkManualFans = d.bool(forKey: Keys.linkManual) }
        if d.object(forKey: Keys.linkCurve) != nil { linkCurveToCPU = d.bool(forKey: Keys.linkCurve) }
        if d.object(forKey: Keys.showHUD) != nil { showHUD = d.bool(forKey: Keys.showHUD) }
        if d.object(forKey: Keys.persistBatteryPulse) != nil { persistBatteryWithPulse = d.bool(forKey: Keys.persistBatteryPulse) }
        if d.object(forKey: Keys.restoreAfterWake) != nil { restoreAfterWake = d.bool(forKey: Keys.restoreAfterWake) }

        if let raw = d.string(forKey: Keys.gpuLowByteMode), let mode = GpuFanLowByteMode(rawValue: raw) {
            gpuLowByteMode = mode
        }
        if let raw = d.string(forKey: Keys.kbdEffect), let eff = KeyboardLightingEffect(rawValue: raw) {
            kbdEffect = eff
        }
        if d.object(forKey: Keys.kbdLevel) != nil { kbdLevel = d.integer(forKey: Keys.kbdLevel) }
        if let hex = d.string(forKey: Keys.kbdColor), let c = LEDColor(hex: hex) { kbdColor = c }
        if let raw = d.string(forKey: Keys.kbdIteEffect), let eff = Ite8291Effect(rawValue: UInt8(raw) ?? 0) {
            kbdIteEffect = eff
        }
        if let raw = d.string(forKey: Keys.kbdIteMode), let m = IteKeyboardMode(rawValue: raw) {
            kbdIteMode = m
        } else if d.object(forKey: Keys.kbdIteStatic) != nil, !d.bool(forKey: Keys.kbdIteStatic) {
            kbdIteMode = .effect
        }
        if d.object(forKey: Keys.kbdBrightness) != nil {
            kbdBrightness = min(50, max(0, d.integer(forKey: Keys.kbdBrightness)))
            kbdLevel = Ite8291KeyboardController.level(forBrightness: kbdBrightness)
        } else {
            kbdBrightness = Ite8291KeyboardController.brightness(forLevel: kbdLevel)
        }
        if d.object(forKey: Keys.kbdSpeed) != nil { kbdSpeed = min(11, max(0, d.integer(forKey: Keys.kbdSpeed))) }
        if let raw = d.string(forKey: Keys.kbdPalette), let p = Ite8291Palette(rawValue: UInt8(raw) ?? 255) {
            kbdPalette = p
        }
        if let raw = d.string(forKey: Keys.kbdDirection), let dir = Ite8291Direction(rawValue: UInt8(raw) ?? 255) {
            kbdDirection = dir
        }
        if d.object(forKey: Keys.kbdReactive) != nil { kbdReactive = d.bool(forKey: Keys.kbdReactive) }
        if d.object(forKey: Keys.kbdSaveToFlash) != nil { kbdSaveToFlash = d.bool(forKey: Keys.kbdSaveToFlash) }
        if d.object(forKey: Keys.kbdSleepMinutes) != nil {
            kbdSleepMinutes = min(60, max(0, d.integer(forKey: Keys.kbdSleepMinutes)))
        }
        if d.object(forKey: Keys.lbSleepMinutes) != nil {
            lbSleepMinutes = min(60, max(0, d.integer(forKey: Keys.lbSleepMinutes)))
        }
        if let hex = d.string(forKey: Keys.kbdBrush), let c = LEDColor(hex: hex) { kbdBrush = c }
        if let data = d.data(forKey: Keys.kbdPaletteColors),
           let decoded = try? JSONDecoder().decode([LEDColor].self, from: data), decoded.count == 7 {
            kbdPaletteColors = decoded
        }
        if let data = d.data(forKey: Keys.kbdKeys),
           let decoded = try? JSONDecoder().decode([[LEDColor]].self, from: data),
           decoded.count == KeyGrid.rows, decoded.allSatisfy({ $0.count == KeyGrid.cols }) {
            kbdKeys = decoded
        }
        if let data = d.data(forKey: Keys.kbdProfiles),
           let decoded = try? JSONDecoder().decode([KeyboardLightingProfile?].self, from: data) {
            var slots = decoded
            while slots.count < 5 { slots.append(nil) }
            kbdProfiles = Array(slots.prefix(5))
        }

        // Light bar
        if d.object(forKey: Keys.lbEnabled) != nil { lbEnabled = d.bool(forKey: Keys.lbEnabled) }
        if let raw = d.string(forKey: Keys.lbEffect), let e = Ite8291LightBarEffect(rawValue: UInt8(raw) ?? 0) {
            lbEffect = e
        }
        if d.object(forKey: Keys.lbBrightness) != nil { lbBrightness = min(100, max(0, d.integer(forKey: Keys.lbBrightness))) }
        if d.object(forKey: Keys.lbSpeed) != nil { lbSpeed = min(10, max(1, d.integer(forKey: Keys.lbSpeed))) }
        if let data = d.data(forKey: Keys.lbColors),
           let decoded = try? JSONDecoder().decode([LEDColor].self, from: data), !decoded.isEmpty {
            lbColors = Array(decoded.prefix(7))
        }
        if d.object(forKey: Keys.lbMultiColor) != nil { lbMultiColor = d.bool(forKey: Keys.lbMultiColor) }
        if let raw = d.string(forKey: Keys.lbDirection), let dir = Ite8291LightBarDirection(rawValue: UInt8(raw) ?? 255) {
            lbDirection = dir
        }
        if d.object(forKey: Keys.lbSaveToFlash) != nil { lbSaveToFlash = d.bool(forKey: Keys.lbSaveToFlash) }
        if d.object(forKey: Keys.lbShowOnSleepAC) != nil { lbShowOnSleepAC = d.bool(forKey: Keys.lbShowOnSleepAC) }

        // Water cooler
        if d.object(forKey: Keys.coolerAutoConnect) != nil { coolerAutoConnect = d.bool(forKey: Keys.coolerAutoConnect) }
        if let raw = d.string(forKey: Keys.coolerPumpProfile), let p = CoolerPumpProfile(rawValue: Int(raw) ?? 0) { coolerPumpProfile = p }
        if d.object(forKey: Keys.coolerFanProfile) != nil {
            coolerFanProfile = min(4, max(Self.coolerFanCustomTag, d.integer(forKey: Keys.coolerFanProfile)))
        }
        if d.object(forKey: Keys.coolerPumpCustomDuty) != nil {
            coolerPumpCustomDuty = min(100, max(0, d.integer(forKey: Keys.coolerPumpCustomDuty)))
        }
        if let raw = d.string(forKey: Keys.coolerPumpCustomVoltage), let v = CoolerPumpVoltage(rawValue: Int(raw) ?? -1) {
            coolerPumpCustomVoltage = v
        }
        if d.object(forKey: Keys.coolerFanCustomDuty) != nil {
            coolerFanCustomDuty = min(100, max(0, d.integer(forKey: Keys.coolerFanCustomDuty)))
        }
        if let raw = d.string(forKey: Keys.coolerLightProfile), let p = CoolerLightProfile(rawValue: raw) { coolerLightProfile = p }
        if let raw = d.string(forKey: Keys.coolerStrategy), let s = CoolerStrategy(rawValue: raw) { coolerStrategy = s }
        if d.object(forKey: Keys.coolerFollowsPerfMode) != nil {
            coolerFollowsPerfMode = d.bool(forKey: Keys.coolerFollowsPerfMode)
        }
        // Reconcile preferences saved before strategy followed pump/fan mode.
        if coolerPumpIsAuto && coolerFanIsAuto {
            coolerStrategy = .smart
        } else if coolerStrategy == .smart {
            coolerStrategy = .custom
        }
        if d.object(forKey: Keys.coolerTankBreath) != nil { coolerTankBreath = d.bool(forKey: Keys.coolerTankBreath) }
        if d.object(forKey: Keys.coolerTankColorful) != nil { coolerTankColorful = d.bool(forKey: Keys.coolerTankColorful) }
        if d.object(forKey: Keys.coolerTankRotate) != nil { coolerTankRotate = d.bool(forKey: Keys.coolerTankRotate) }
        if d.object(forKey: Keys.coolerTankRainbow) != nil { coolerTankRainbow = d.bool(forKey: Keys.coolerTankRainbow) }
        if let hex = d.string(forKey: Keys.coolerLightColor), let c = LEDColor(hex: hex) { coolerLightColor = c }
        if d.object(forKey: Keys.coolerPumpOn) != nil { coolerPumpOn = d.bool(forKey: Keys.coolerPumpOn) }
        if d.object(forKey: Keys.coolerPumpDuty) != nil { coolerPumpDuty = min(100, max(0, d.integer(forKey: Keys.coolerPumpDuty))) }
        if let raw = d.string(forKey: Keys.coolerPumpVoltage), let v = CoolerPumpVoltage(rawValue: Int(raw) ?? -1) { coolerPumpVoltage = v }
        if d.object(forKey: Keys.coolerFanOn) != nil { coolerFanOn = d.bool(forKey: Keys.coolerFanOn) }
        if d.object(forKey: Keys.coolerFanDuty) != nil { coolerFanDuty = min(100, max(0, d.integer(forKey: Keys.coolerFanDuty))) }
        if d.object(forKey: Keys.coolerHeadLEDOn) != nil { coolerHeadLEDOn = d.bool(forKey: Keys.coolerHeadLEDOn) }
        if let hex = d.string(forKey: Keys.coolerHeadColor), let c = LEDColor(hex: hex) { coolerHeadColor = c }
        if let raw = d.string(forKey: Keys.coolerHeadMode), let m = CoolerLEDMode(rawValue: UInt8(raw) ?? 255) { coolerHeadMode = m }
        if d.object(forKey: Keys.coolerFanLEDOn) != nil { coolerFanLEDOn = d.bool(forKey: Keys.coolerFanLEDOn) }
        if let hex = d.string(forKey: Keys.coolerFanColor), let c = LEDColor(hex: hex) { coolerFanColor = c }
        if d.object(forKey: Keys.coolerFanZone) != nil { coolerFanZone = min(6, max(1, d.integer(forKey: Keys.coolerFanZone))) }

        if let data = d.data(forKey: Keys.cpuCurve),
           let decoded = try? JSONDecoder().decode([FanCurvePoint].self, from: data), decoded.count == 8 {
            cpuCurve = decoded
        }
        if let data = d.data(forKey: Keys.gpuCurve),
           let decoded = try? JSONDecoder().decode([FanCurvePoint].self, from: data), decoded.count == 8 {
            gpuCurve = decoded
        }
        if let data = d.data(forKey: Keys.customProfile),
           let decoded = try? JSONDecoder().decode(CustomPowerProfile.self, from: data) {
            customProfile = decoded.validated()
        }
    }

    /// Coalesces preference writes: sliders and per-key painting call this many times per
    /// second, and each full write serializes the 6x21 key grid + profiles + curves JSON.
    func savePreferences() {
        preferencesDirty = true
        preferencesSaveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.flushPreferences() }
        preferencesSaveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }

    /// Writes pending preferences immediately (termination, wake restore).
    func flushPreferences() {
        preferencesSaveWork?.cancel()
        preferencesSaveWork = nil
        guard preferencesDirty else { return }
        preferencesDirty = false
        savePreferencesNow()
    }

    func savePreferencesNow() {
        let d = UserDefaults.standard
        d.set(manualCpuPercent, forKey: Keys.manualCpu)
        d.set(manualGpuPercent, forKey: Keys.manualGpu)
        d.set(linkManualFans, forKey: Keys.linkManual)
        d.set(linkCurveToCPU, forKey: Keys.linkCurve)
        d.set(kbdEffect.rawValue, forKey: Keys.kbdEffect)
        d.set(kbdLevel, forKey: Keys.kbdLevel)
        d.set(kbdColor.hexString, forKey: Keys.kbdColor)
        d.set(String(kbdIteEffect.rawValue), forKey: Keys.kbdIteEffect)
        d.set(kbdIteMode.rawValue, forKey: Keys.kbdIteMode)
        d.set(kbdBrightness, forKey: Keys.kbdBrightness)
        d.set(kbdSpeed, forKey: Keys.kbdSpeed)
        d.set(String(kbdPalette.rawValue), forKey: Keys.kbdPalette)
        d.set(String(kbdDirection.rawValue), forKey: Keys.kbdDirection)
        d.set(kbdReactive, forKey: Keys.kbdReactive)
        d.set(kbdSaveToFlash, forKey: Keys.kbdSaveToFlash)
        d.set(kbdSleepMinutes, forKey: Keys.kbdSleepMinutes)
        d.set(lbSleepMinutes, forKey: Keys.lbSleepMinutes)
        d.set(kbdBrush.hexString, forKey: Keys.kbdBrush)
        if let data = try? JSONEncoder().encode(kbdPaletteColors) { d.set(data, forKey: Keys.kbdPaletteColors) }
        if let data = try? JSONEncoder().encode(kbdKeys) { d.set(data, forKey: Keys.kbdKeys) }
        if let data = try? JSONEncoder().encode(kbdProfiles) { d.set(data, forKey: Keys.kbdProfiles) }
        d.set(lbEnabled, forKey: Keys.lbEnabled)
        d.set(String(lbEffect.rawValue), forKey: Keys.lbEffect)
        d.set(lbBrightness, forKey: Keys.lbBrightness)
        d.set(lbSpeed, forKey: Keys.lbSpeed)
        d.set(lbMultiColor, forKey: Keys.lbMultiColor)
        d.set(String(lbDirection.rawValue), forKey: Keys.lbDirection)
        d.set(lbSaveToFlash, forKey: Keys.lbSaveToFlash)
        d.set(lbShowOnSleepAC, forKey: Keys.lbShowOnSleepAC)
        if let data = try? JSONEncoder().encode(lbColors) { d.set(data, forKey: Keys.lbColors) }
        // Water cooler
        d.set(String(coolerPumpProfile.rawValue), forKey: Keys.coolerPumpProfile)
        d.set(coolerFanProfile, forKey: Keys.coolerFanProfile)
        d.set(coolerPumpCustomDuty, forKey: Keys.coolerPumpCustomDuty)
        d.set(String(coolerPumpCustomVoltage.rawValue), forKey: Keys.coolerPumpCustomVoltage)
        d.set(coolerFanCustomDuty, forKey: Keys.coolerFanCustomDuty)
        d.set(coolerLightProfile.rawValue, forKey: Keys.coolerLightProfile)
        d.set(coolerStrategy.rawValue, forKey: Keys.coolerStrategy)
        d.set(coolerFollowsPerfMode, forKey: Keys.coolerFollowsPerfMode)
        d.set(coolerTankBreath, forKey: Keys.coolerTankBreath)
        d.set(coolerTankColorful, forKey: Keys.coolerTankColorful)
        d.set(coolerTankRotate, forKey: Keys.coolerTankRotate)
        d.set(coolerTankRainbow, forKey: Keys.coolerTankRainbow)
        d.set(coolerLightColor.hexString, forKey: Keys.coolerLightColor)
        d.set(coolerPumpOn, forKey: Keys.coolerPumpOn)
        d.set(coolerPumpDuty, forKey: Keys.coolerPumpDuty)
        d.set(String(coolerPumpVoltage.rawValue), forKey: Keys.coolerPumpVoltage)
        d.set(coolerFanOn, forKey: Keys.coolerFanOn)
        d.set(coolerFanDuty, forKey: Keys.coolerFanDuty)
        d.set(coolerHeadLEDOn, forKey: Keys.coolerHeadLEDOn)
        d.set(coolerHeadColor.hexString, forKey: Keys.coolerHeadColor)
        d.set(String(coolerHeadMode.rawValue), forKey: Keys.coolerHeadMode)
        d.set(coolerFanLEDOn, forKey: Keys.coolerFanLEDOn)
        d.set(coolerFanColor.hexString, forKey: Keys.coolerFanColor)
        d.set(coolerFanZone, forKey: Keys.coolerFanZone)
        if let data = try? JSONEncoder().encode(cpuCurve) { d.set(data, forKey: Keys.cpuCurve) }
        if let data = try? JSONEncoder().encode(gpuCurve) { d.set(data, forKey: Keys.gpuCurve) }
        if let data = try? JSONEncoder().encode(customProfile) { d.set(data, forKey: Keys.customProfile) }
    }

}
