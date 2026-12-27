import Foundation
import SwiftUI
import AppKit
import MechrevoKit
import os

// MARK: - External water cooler (BLE, CoolingSystem LCT22002): connection state, auto gears, lights, priming.
extension ToolboxModel {
    // MARK: - External Water Cooler (BLE, CoolingSystem LCT22002)

    func setupCoolerIfNeeded() -> WaterCoolerController {
        if let c = cooler { return c }
        let c = WaterCoolerController()
        c.autoReconnect = true
        c.onUpdate = { [weak self] in
            DispatchQueue.main.async { self?.syncCoolerState() }
        }
        cooler = c
        return c
    }

    func syncCoolerState() {
        guard let c = cooler else { return }
        let prev = coolerState
        func setIfChanged<T: Equatable>(_ published: inout T, _ value: T) {
            if published != value { published = value }
        }
        setIfChanged(&coolerState, c.state)
        setIfChanged(&coolerName, c.deviceName)
        setIfChanged(&coolerFirmware, c.firmware)
        setIfChanged(&coolerMeterOK, c.meterOK)
        if c.state == .ready {
            if prev != .ready {
                coolerConnectedAt = Date()
                lastCoolerMeterSample = nil
                lastCoolerMeterCount = c.meterSampleCount
                coolerFlowOKCount = 0
                coolerFlowFaultCount = 0
                coolerFlowFaultConfirmed = false
                coolerLastAutoPump = nil
                coolerLastAutoFan = nil
                applyCoolerAll()
                startCoolerMeterTimer()
            }
            // Windows control center confirms FAULT only after two consecutive bad
            // samples and at least 8 s of connected time. Count every fresh meter reply
            // (not only value changes), so two identical bad samples both register.
            if c.meterSampleCount != lastCoolerMeterCount, let ok = c.meterOK {
                lastCoolerMeterCount = c.meterSampleCount
                lastCoolerMeterSample = ok
                if ok {
                    coolerFlowOKCount += 1
                    coolerFlowFaultCount = 0
                } else if coolerPumpProfile != .off {
                    coolerFlowFaultCount += 1
                    coolerFlowOKCount = 0
                } else {
                    // Pump is off: flow errors are expected and ignored.
                    coolerFlowFaultCount = 0
                    coolerFlowOKCount = 0
                }
            }
            updateCoolerFlowFaultConfirmed()
        } else {
            stopCoolerMeterTimer()
            coolerFlowConfirmWork?.cancel()
            coolerFlowConfirmWork = nil
            if prev == .ready {
                coolerPriming = false
                coolerPrimingWork?.cancel()
                coolerPrimingWork = nil
                coolerConnectedAt = nil
                coolerFlowFaultConfirmed = false
                lastCoolerMeterSample = nil
                lastCoolerMeterCount = 0
                coolerFlowOKCount = 0
                coolerFlowFaultCount = 0
            }
        }
    }

    /// Recompute the confirmed flow fault from the latest sample, the pump state and the
    /// connected duration; schedule a one-shot recheck when the 8 s window is still pending.
    func updateCoolerFlowFaultConfirmed() {
        guard let c = cooler, c.state == .ready else {
            coolerFlowConfirmWork?.cancel(); coolerFlowConfirmWork = nil
            if coolerFlowFaultConfirmed { coolerFlowFaultConfirmed = false }
            return
        }
        let elapsed = coolerConnectedAt.map { Date().timeIntervalSince($0) } ?? 0
        let pumpRunning = coolerPumpProfile != .off
        let badSample = (c.meterOK == false)
        let confirmed = badSample && pumpRunning && coolerFlowFaultCount >= 2 && elapsed >= 8
        if coolerFlowFaultConfirmed != confirmed { coolerFlowFaultConfirmed = confirmed }
        if confirmed || !badSample || !pumpRunning || coolerFlowFaultCount < 2 {
            coolerFlowConfirmWork?.cancel()
            coolerFlowConfirmWork = nil
            return
        }
        if elapsed < 8, coolerFlowConfirmWork == nil {
            let w = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.coolerFlowConfirmWork = nil
                self.updateCoolerFlowFaultConfirmed()
            }
            coolerFlowConfirmWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + (8 - elapsed), execute: w)
        }
    }

    func coolerConnect() {
        let c = setupCoolerIfNeeded()
        coolerAutoConnect = true
        c.start()
    }

    func coolerDisconnect() {
        coolerAutoConnect = false
        coolerPrimingWork?.cancel(); coolerPrimingWork = nil
        coolerPriming = false
        stopCoolerMeterTimer()
        cooler?.disconnect()
        coolerState = .idle
        coolerName = nil
        coolerFirmware = nil
        coolerMeterOK = nil
        coolerFlowFaultConfirmed = false
        coolerConnectedAt = nil
        lastCoolerMeterSample = nil
        lastCoolerMeterCount = 0
        coolerFlowOKCount = 0
        coolerFlowFaultCount = 0
        coolerAppliedPumpProfile = nil
        coolerAppliedFanProfile = nil
        coolerAppliedPumpCustom = nil
        coolerAppliedFanCustom = nil
        coolerPumpApplyWork?.cancel(); coolerPumpApplyWork = nil
        coolerFanApplyWork?.cancel(); coolerFanApplyWork = nil
        coolerFlowConfirmWork?.cancel(); coolerFlowConfirmWork = nil
    }

    func startCoolerMeterTimer() {
        coolerMeterTimer?.invalidate()
        // 3 s heartbeat also drives host-side auto gears, same as the Windows controller.
        // Added to `.common` so the heartbeat keeps ticking while a menu / picker tracks.
        let t = Timer(timeInterval: 3.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let c = self.cooler, c.state == .ready else { return }
                c.queryMeter()
                self.applyCoolerAutoProfilesIfNeeded()
                self.updateCoolerFlowFaultConfirmed()
            }
        }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common)
        coolerMeterTimer = t
    }

    func stopCoolerMeterTimer() {
        coolerMeterTimer?.invalidate()
        coolerMeterTimer = nil
    }

    /// Cooler auto logic uses the hottest of CPU / GPU temperature (same source as Windows).
    var coolerTemperature: Int {
        max(0, max(state.sensors.cpuTempC ?? 0, state.sensors.gpuTempC ?? 0))
    }

    /// Window thresholds used by the Windows control center (kept here so the UI can show them).
    static let coolerPumpAutoThresholdC = 76
    static let coolerFanAutoThresholdsC = [43, 56, 69, 81]

    /// Auto gear follows the Windows thresholds: pump > 76 °C -> Max, with 2–3 °C hysteresis.
    /// A missing temperature reading (0 °C) keeps the last known auto gear, like Windows
    /// (`SelectAutomaticPumpProfileIfUsable` returns null for unusable temperatures).
    func resolvedPumpProfile() -> CoolerPumpProfile {
        if coolerPumpProfile != .auto {
            let duty = coolerPumpEffectiveDuty
            if coolerAutoPumpDuty != duty { coolerAutoPumpDuty = duty }
            return coolerPumpProfile
        }
        let t = coolerTemperature
        if t <= 0, let last = coolerLastAutoPump {
            return last
        }
        var target: CoolerPumpProfile = t >= Self.coolerPumpAutoThresholdC ? .turbo : .cruise
        if t > 0, let last = coolerLastAutoPump, target != last {
            if target == .turbo && t < 78 { target = last }
            if target == .cruise && t > 73 { target = last }
        }
        coolerLastAutoPump = target
        let duty = target == .turbo ? 100 : 45
        if coolerAutoPumpDuty != duty { coolerAutoPumpDuty = duty }
        return target
    }

    /// Auto fan steps at 43 / 56 / 69 / 81 °C -> 40 / 50 / 60 / 90 / 100%.
    func resolvedFanProfile() -> Int {
        if coolerFanProfile != -1 {
            let duty = coolerFanEffectiveDuty
            if coolerAutoFanDuty != duty { coolerAutoFanDuty = duty }
            return coolerFanProfile
        }
        let t = coolerTemperature
        if t <= 0, let last = coolerLastAutoFan {
            return last
        }
        let bounds = Self.coolerFanAutoThresholdsC
        var target = 0
        for b in bounds where t >= b { target += 1 }
        if t > 0, let last = coolerLastAutoFan, target != last {
            if target > last {
                if t < bounds[target - 1] + 2 { target = last }
            } else if target < last {
                if t > bounds[last - 1] - 3 { target = last }
            }
        }
        coolerLastAutoFan = target
        let duty = Self.coolerFanGears[max(0, min(target, Self.coolerFanGears.count - 1))]
        if coolerAutoFanDuty != duty { coolerAutoFanDuty = duty }
        return target
    }

    /// Next fan threshold above the current temperature, and the gear it selects.
    /// Returns nil when the fan is not in Auto or already at the top gear.
    var coolerNextAutoFanStep: (thresholdC: Int, duty: Int)? {
        guard coolerFanIsAuto else { return nil }
        let t = coolerTemperature
        let bounds = Self.coolerFanAutoThresholdsC
        let gears = Self.coolerFanGears
        for (i, b) in bounds.enumerated() where t < b {
            return (b, gears[min(i + 1, gears.count - 1)])
        }
        return nil
    }

    /// Next pump threshold (76 °C -> Max) when pump Auto is not yet at Max.
    /// Uses the effective duty so the 73–77 °C hysteresis band is not reported as "top gear".
    var coolerNextAutoPumpStep: (thresholdC: Int, duty: Int)? {
        guard coolerPumpIsAuto, coolerPumpEffectiveDuty < 100 else { return nil }
        return (Self.coolerPumpAutoThresholdC, 100)
    }

    var coolerPumpCustomKey: Int {
        min(100, max(0, coolerPumpCustomDuty)) * 100 + coolerPumpCustomVoltage.rawValue
    }
    var coolerFanCustomKey: Int { min(100, max(0, coolerFanCustomDuty)) }

    // MARK: Cooler slider state (stepless duty, 0–100)

    var coolerPumpIsAuto: Bool { coolerPumpProfile == .auto }
    var coolerFanIsAuto: Bool { coolerFanProfile == -1 }

    /// Voltage rail shown next to a manual pump gear. Custom shows its selected rail;
    /// fixed 45% / 60% gears run on the 7 V rail; Max uses the device's native gear (no rail shown).
    var coolerPumpGearVoltage: String? {
        switch coolerPumpProfile {
        case .custom: return coolerPumpCustomVoltage.title
        case .cruise, .balanced: return CoolerPumpVoltage.v7.title
        case .turbo, .off, .auto: return nil
        }
    }

    /// Duty shown on the pump slider: the live auto gear, or the current manual / custom duty.
    var coolerPumpEffectiveDuty: Int {
        switch coolerPumpProfile {
        case .auto:
            let p = coolerLastAutoPump ?? (coolerTemperature >= 76 ? .turbo : .cruise)
            return p == .turbo ? 100 : 45
        case .custom:   return min(100, max(0, coolerPumpCustomDuty))
        case .cruise:   return 45
        case .balanced: return 60
        case .turbo:    return 100
        case .off:      return 0
        }
    }

    /// Duty shown on the fan slider: the live auto gear, or the current manual / custom duty.
    var coolerFanEffectiveDuty: Int {
        let gears = Self.coolerFanGears
        if coolerFanProfile == -1 {
            let idx = min(max(coolerLastAutoFan ?? 0, 0), gears.count - 1)
            return gears[idx]
        }
        if coolerFanProfile == Self.coolerFanCustomTag { return min(100, max(0, coolerFanCustomDuty)) }
        guard coolerFanProfile >= 0, coolerFanProfile < gears.count else { return gears[0] }
        return gears[coolerFanProfile]
    }

    /// Auto pill: turning Auto off seeds the manual slider from the current effective duty.
    func setCoolerPumpAuto(_ on: Bool) {
        if on {
            applyCoolerPumpProfile(.auto)
        } else {
            let seed = coolerPumpEffectiveDuty
            coolerPumpCustomDuty = seed
            applyCoolerPumpCustom(duty: seed)
        }
        syncCoolerStrategyWithProfiles()
    }

    func setCoolerFanAuto(_ on: Bool) {
        if on {
            applyCoolerFanProfile(-1)
        } else {
            let seed = coolerFanEffectiveDuty
            coolerFanCustomDuty = seed
            applyCoolerFanCustom(duty: seed)
        }
        syncCoolerStrategyWithProfiles()
    }

    /// Keep the strategy dropdown in sync with the actual pump / fan mode.
    /// Both Auto = Smart Control; any manual control = Custom.
    private func syncCoolerStrategyWithProfiles() {
        let target: CoolerStrategy = (coolerPumpIsAuto && coolerFanIsAuto) ? .smart : .custom
        if coolerStrategy != target { coolerStrategy = target }
        if target == .custom && coolerFollowsPerfMode { coolerFollowsPerfMode = false }
    }

    /// Writes one pump gear frame. `.custom` sends the stepless duty/voltage frame.
    func writeCoolerPump(_ profile: CoolerPumpProfile) {
        guard let c = cooler, c.state == .ready else { return }
        if profile == .custom {
            let duty = min(100, max(0, coolerPumpCustomDuty))
            c.setPump(on: true, duty: duty, voltage: coolerPumpCustomVoltage)
            coolerAppliedPumpCustom = coolerPumpCustomKey
            coolerAppliedPumpProfile = .custom
            coolerLog.notice("pump custom -> duty \(duty, privacy: .public)% volt \(self.coolerPumpCustomVoltage.volts, privacy: .public)V")
        } else {
            if profile != .auto {
                c.setPumpProfile(profile)
                coolerAppliedPumpProfile = profile
                coolerLog.notice("pump gear -> \(profile.title, privacy: .public)")
            }
        }
    }

    /// Writes one fan gear frame. `-2` sends the stepless custom duty; `-1` is host-only auto.
    func writeCoolerFan(_ profile: Int) {
        guard let c = cooler, c.state == .ready else { return }
        if profile == Self.coolerFanCustomTag {
            let duty = min(100, max(0, coolerFanCustomDuty))
            c.setFan(on: true, duty: duty)
            coolerAppliedFanCustom = coolerFanCustomKey
            coolerAppliedFanProfile = Self.coolerFanCustomTag
            coolerLog.notice("fan custom -> duty \(duty, privacy: .public)%")
        } else if profile >= 0 {
            c.setFanProfile(profile)
            coolerAppliedFanProfile = profile
            coolerLog.notice("fan gear -> \(profile, privacy: .public)")
        }
    }

    func applyCoolerAutoProfilesIfNeeded() {
        guard let c = cooler, c.state == .ready else { return }
        guard coolerPumpProfile == .auto || coolerFanProfile == -1 else { return }
        let pump = resolvedPumpProfile()
        let fan = resolvedFanProfile()
        if pump != coolerAppliedPumpProfile {
            if pump == .custom {
                writeCoolerPump(.custom)
            } else {
                c.setPumpProfile(pump)
                coolerAppliedPumpProfile = pump
                coolerLog.notice("pump auto -> \(pump.title, privacy: .public)")
            }
        }
        if fan != coolerAppliedFanProfile {
            if fan == Self.coolerFanCustomTag {
                writeCoolerFan(fan)
            } else {
                c.setFanProfile(fan)
                coolerAppliedFanProfile = fan
                coolerLog.notice("fan auto -> gear \(fan, privacy: .public)")
            }
        }
    }

    /// Restore host-side pump / fan / LED settings after the handshake (device has no readback).
    func applyCoolerAll() {
        guard let c = cooler, c.state == .ready else { return }
        if coolerFollowsPerfMode, let target = coolerTargetStrategy(for: state.performanceMode) {
            setCoolerStrategy(target, fromUser: false)
        } else {
            let pump = resolvedPumpProfile()
            if pump == .custom { writeCoolerPump(.custom) } else { c.setPumpProfile(pump); coolerAppliedPumpProfile = pump }
            let fan = resolvedFanProfile()
            if fan == Self.coolerFanCustomTag { writeCoolerFan(fan) } else { c.setFanProfile(fan); coolerAppliedFanProfile = fan }
            coolerLog.notice("restored pump=\(pump.title, privacy: .public) fan=\(fan, privacy: .public)")
        }
        applyCoolerLightProfile(persist: false)
        c.queryMeter()
        savePreferences()
    }

    func applyCoolerPumpProfile(_ profile: CoolerPumpProfile) {
        coolerPumpApplyWork?.cancel(); coolerPumpApplyWork = nil
        coolerPumpProfile = profile
        coolerLastAutoPump = nil
        coolerAppliedPumpCustom = nil
        if profile != .auto {
            writeCoolerPump(profile)
        } else {
            // Auto re-resolves on the next 3 s tick; reset the applied marker so it re-sends.
            coolerAppliedPumpProfile = nil
        }
        if profile == .off { coolerFlowFaultCount = 0 }
        updateCoolerFlowFaultConfirmed()
        savePreferences()
    }

    func applyCoolerFanProfile(_ profile: Int) {
        coolerFanApplyWork?.cancel(); coolerFanApplyWork = nil
        coolerFanProfile = profile
        coolerLastAutoFan = nil
        coolerAppliedFanCustom = nil
        if profile != -1 {
            writeCoolerFan(profile)
        } else {
            coolerAppliedFanProfile = nil
        }
        savePreferences()
    }

    /// Stepless pump duty (0...100%) + voltage rail. Switches the pump selector to Custom and
    /// coalesces writes while dragging.
    func applyCoolerPumpCustom(duty: Int? = nil, voltage: CoolerPumpVoltage? = nil) {
        if let duty { coolerPumpCustomDuty = min(100, max(0, duty)) }
        if let voltage { coolerPumpCustomVoltage = voltage }
        coolerPumpProfile = .custom
        coolerLastAutoPump = nil
        if coolerStrategy != .custom { coolerStrategy = .custom }
        if coolerFollowsPerfMode { coolerFollowsPerfMode = false }
        updateCoolerFlowFaultConfirmed()
        savePreferences()
        coolerPumpApplyWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.coolerPumpApplyWork = nil
            guard self.coolerPumpProfile == .custom else { return }
            self.writeCoolerPump(.custom)
        }
        coolerPumpApplyWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.coolerCustomApplyDelay, execute: w)
    }

    /// Stepless fan duty (0...100%). Switches the fan selector to Custom and coalesces writes.
    func applyCoolerFanCustom(duty: Int) {
        coolerFanCustomDuty = min(100, max(0, duty))
        coolerFanProfile = Self.coolerFanCustomTag
        coolerLastAutoFan = nil
        if coolerStrategy != .custom { coolerStrategy = .custom }
        savePreferences()
        coolerFanApplyWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.coolerFanApplyWork = nil
            guard self.coolerFanProfile == Self.coolerFanCustomTag else { return }
            self.writeCoolerFan(Self.coolerFanCustomTag)
        }
        coolerFanApplyWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.coolerCustomApplyDelay, execute: w)
    }

    func applyCoolerLightProfile(persist: Bool = true) {
        guard let c = cooler, c.state == .ready else { return }
        c.applyLightProfile(coolerLightProfile, color: coolerLightColor)
        if persist { savePreferences() }
    }

    func setCoolerLightProfile(_ profile: CoolerLightProfile) {
        coolerLightProfile = profile
        applyCoolerLightProfile()
    }

    func previewCoolerLightColor(_ color: LEDColor) {
        coolerLightColor = color
        savePreferences()
        scheduleCoolerApply { [weak self] in self?.applyCoolerLightProfile(persist: false) }
    }

    /// Windows "散热策略": maps one dropdown choice to pump + fan controls.
    /// Lower tiers step the rail (7V -> 8V); `.max` sends the native Max frame
    /// `FE 1C 01 02 00` instead of stacking 11V with 100% duty.
    /// User selection disables automatic performance-mode coupling; mode-driven
    /// calls pass `fromUser: false` so the coupling stays enabled.
    func setCoolerStrategy(_ strategy: CoolerStrategy, fromUser: Bool = true) {
        if fromUser && coolerFollowsPerfMode {
            coolerFollowsPerfMode = false
        }
        switch strategy {
        case .quieter:
            applyCoolerStrategyPump(duty: strategy.strategyPumpDuty, voltage: strategy.strategyPumpVoltage)
            applyCoolerFanProfile(0)
        case .quiet:
            applyCoolerStrategyPump(duty: strategy.strategyPumpDuty, voltage: strategy.strategyPumpVoltage)
            applyCoolerFanProfile(1)
        case .balanced:
            applyCoolerStrategyPump(duty: strategy.strategyPumpDuty, voltage: strategy.strategyPumpVoltage)
            applyCoolerFanProfile(2)
        case .max:
            coolerPumpCustomDuty = 100
            coolerPumpCustomVoltage = .v7
            applyCoolerPumpProfile(.turbo)
            applyCoolerFanProfile(4)
        case .smart:
            applyCoolerPumpProfile(.auto)
            applyCoolerFanProfile(-1)
        case .custom:
            // Freeze current auto gears into manual sliders; leave manual gears untouched.
            if coolerPumpIsAuto { setCoolerPumpAuto(false) }
            if coolerFanIsAuto { setCoolerFanAuto(false) }
        }
        coolerStrategy = strategy
        savePreferences()
    }

    /// Write a strategy-owned pump duty + voltage frame without flipping the
    /// strategy dropdown to Custom (unlike `applyCoolerPumpCustom`).
    func applyCoolerStrategyPump(duty: Int, voltage: CoolerPumpVoltage) {
        coolerPumpCustomDuty = min(100, max(0, duty))
        coolerPumpCustomVoltage = voltage
        coolerPumpProfile = .custom
        coolerLastAutoPump = nil
        coolerAppliedPumpCustom = nil
        writeCoolerPump(.custom)
        updateCoolerFlowFaultConfirmed()
    }

    /// Performance tier -> cooling strategy -> pump voltage:
    /// office 7V/45%, balanced 8V/60%, turbo native Max; custom keeps manual control.
    func coolerTargetStrategy(for mode: PerformanceMode) -> CoolerStrategy? {
        switch mode {
        case .office:   return .quieter
        case .balanced: return .balanced
        case .turbo:    return .max
        case .custom:   return nil
        }
    }

    func applyCoolerStrategyForPerformanceMode(_ mode: PerformanceMode) {
        guard coolerFollowsPerfMode, cooler?.state == .ready else { return }
        guard let target = coolerTargetStrategy(for: mode), coolerStrategy != target else { return }
        setCoolerStrategy(target, fromUser: false)
    }

    func setCoolerFollowsPerfMode(_ on: Bool) {
        coolerFollowsPerfMode = on
        if on {
            applyCoolerStrategyForPerformanceMode(state.performanceMode)
        }
        savePreferences()
    }

    /// Windows "重设" button (0x1F frame).
    func coolerReset() {
        guard let ok = cooler?.resetAll(), ok else {
            lastStatusMessage = L("Cooler reset failed")
            return
        }
        coolerLastAutoPump = nil
        coolerLastAutoFan = nil
        coolerAppliedPumpProfile = nil
        coolerAppliedFanProfile = nil
        coolerAppliedPumpCustom = nil
        coolerAppliedFanCustom = nil
        coolerFollowsPerfMode = true
        setCoolerStrategy(.smart, fromUser: false)
        applyCoolerStrategyForPerformanceMode(state.performanceMode)
        lastStatusMessage = L("Cooler reset")
    }

    /// Windows "水箱灯" four checkboxes; firmware exposes one head mode at a time,
    /// so priority is Rainbow > Rotate > Colorful > Breath > Off.
    func setCoolerTankFlags(breath: Bool, colorful: Bool, rotate: Bool, rainbow: Bool) {
        coolerTankBreath = breath
        coolerTankColorful = colorful
        coolerTankRotate = rotate
        coolerTankRainbow = rainbow
        let profile: CoolerLightProfile
        if rainbow { profile = .fanRainbow }
        else if rotate { profile = .rotateSpot }
        else if colorful { profile = .colorful }
        else if breath { profile = coolerLightColor == .cyan ? .cyanBreath : .customBreath }
        else { profile = .off }
        setCoolerLightProfile(profile)
        savePreferences()
    }

    // MARK: Legacy raw controls (mrctl / older preferences)

    func applyCoolerPump() {
        coolerPumpDuty = min(100, max(0, coolerPumpDuty))
        cooler?.setPump(on: coolerPumpOn, duty: coolerPumpDuty, voltage: coolerPumpVoltage)
        savePreferences()
    }

    func applyCoolerFan() {
        coolerFanDuty = min(100, max(0, coolerFanDuty))
        cooler?.setFan(on: coolerFanOn, duty: coolerFanDuty)
        savePreferences()
    }

    func applyCoolerHeadLED() {
        cooler?.setHeadLED(on: coolerHeadLEDOn, color: coolerHeadColor, mode: coolerHeadMode)
        savePreferences()
    }

    func applyCoolerFanLED() {
        cooler?.setFanLED(on: coolerFanLEDOn, color: coolerFanColor, mode: UInt8(min(6, max(1, coolerFanZone))))
        savePreferences()
    }

    func setCoolerHeadColor(_ color: LEDColor) {
        coolerHeadColor = color
        coolerHeadLEDOn = true
        applyCoolerHeadLED()
    }

    func setCoolerFanColor(_ color: LEDColor) {
        coolerFanColor = color
        coolerFanLEDOn = true
        applyCoolerFanLED()
    }

    func scheduleCoolerApply(_ work: @escaping () -> Void) {
        coolerApplyWorkItem?.cancel()
        let w = DispatchWorkItem(block: work)
        coolerApplyWorkItem = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: w)
    }

    /// Live color-picker preview for the pump-head LED.
    func previewCoolerHeadColor(_ color: LEDColor) {
        coolerHeadColor = color
        coolerHeadLEDOn = true
        savePreferences()
        scheduleCoolerApply { [weak self] in self?.applyCoolerHeadLED() }
    }

    /// Live color-picker preview for the fan LED.
    func previewCoolerFanColor(_ color: LEDColor) {
        coolerFanColor = color
        coolerFanLEDOn = true
        savePreferences()
        scheduleCoolerApply { [weak self] in self?.applyCoolerFanLED() }
    }

    func coolerStartPriming() {
        guard let c = cooler, c.state == .ready else { return }
        c.startPriming()
        coolerPriming = true
        coolerPrimingWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.coolerPriming = false
            self.coolerPrimingWork = nil
            self.cooler?.stopPriming()
        }
        coolerPrimingWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 68, execute: w)
    }

    func coolerStopPriming() {
        coolerPrimingWork?.cancel(); coolerPrimingWork = nil
        coolerPriming = false
        cooler?.stopPriming()
    }

    func coolerSleep() {
        cooler?.sleep()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.coolerDisconnect()
        }
    }

    func coolerLineOff() {
        cooler?.lineOff()
    }

}
