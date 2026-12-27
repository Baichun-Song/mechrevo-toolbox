import Foundation
import MechrevoKit

// mrctl — command-line controller for Mechrevo / Tongfang laptops on macOS.
// Talks to MechrevoEC.kext via MechrevoKit (requires admin privileges).

func usage() -> Never {
    print("""
    mrctl — Mechrevo Toolbox CLI for macOS (Tongfang / Uniwill EC)

    Usage:
      mrctl status                                  Show full hardware status & live sensors
      mrctl perf <office|balanced|turbo|custom>     Switch performance mode
      mrctl fan auto                                Restore automatic EC fan control
      mrctl fan boost <on|off>                      Toggle maximum Fan Boost (Fn+1)
      mrctl fan manual <cpu%> [gpu%]                Set fixed manual fan speed (0..100, 96°C fail-safe)
      mrctl fan curve <quiet|balanced|aggressive> [--independent]
                                                    Write 16-step RamFan1p5 curve to EC
      mrctl tdp <pl1> <pl2> <pl4> [tcc_target_c]    Apply Custom CPU power limits (W) & Intel TCC (°C)
      mrctl battery <40..100|off> [--pulse]         Set hardware battery charge cap (--pulse persists 2.5s)
      mrctl fnlock <on|off>                         Toggle Fn Lock
      mrctl winkey <on|off>                         Lock/unlock Windows/Command key
      mrctl usb <on|off>                            Toggle Always-on USB charging while off
      mrctl acboot <on|off>                         Toggle automatic power-on on AC attach
      mrctl camera <on|off>                         Enable/cut hardware power to built-in camera
      mrctl kbd off                                 Turn off keyboard backlight
      mrctl kbd on                                  Restore keyboard backlight
      mrctl kbd level <0..4>                        Set keyboard backlight brightness level
      mrctl kbd color <RRGGBB> [level 1..4]         Set static RGB color (e.g. mrctl kbd color 00D2FF 3)
      mrctl kbd rainbow [level 1..4]                Set RGB rainbow effect
      mrctl kbd breathing [level 1..4]              Set breathing effect (generic backends)
      mrctl kbd effect <name> [options]             ITE 8291 effects: breathing, wave, random, rainbow,
                                                    ripple, marquee, raindrop, aurora, fireworks
                                                    [--level 1..4] [--speed 0..11]
                                                    [--palette red|orange|yellow|green|blue|teal|purple|random]
                                                    [--direction right|left|up|down] [--reactive]
      mrctl kbd speed <0..11>                       Change current ITE 8291 effect speed
      mrctl kbd palette <slot 1..7> <RRGGBB>        Override a built-in palette slot color
      mrctl kbd brightness <0..50>                  Set raw brightness (0...50) keeping the active mode
      mrctl kbd keys <pattern|RRGGBB>               Per-key mode: rainbow, fire, ocean, night, white, or solid color
      mrctl kbd firmware                            Show ITE 8291 keyboard firmware version
      mrctl kbd state                               Show ITE 8291 raw lighting state
      (add --save to effect/color/keys to persist into keyboard flash)
      mrctl lightbar effect <solid|breathing|wave|convergence|neon|running>
                [--brightness 0..100] [--speed 1..10] [--color RRGGBB[,RRGGBB...]]
                [--multi] [--direction none|right|left] [--save]
                                                    Control the coastline RGB light bar (048D:7001)
      mrctl lightbar solid <RRGGBB> [--brightness 0..100] [--save]
      mrctl lightbar off                            Turn off the coastline light bar
      mrctl lightbar palette <slot 1..7> <RRGGBB>   Override a light bar palette slot color
      mrctl lightbar firmware                       Show ITE 8233 light bar firmware version
      mrctl cooler [status]                         Connect to external water cooler (BLE) & show firmware / flow state
      mrctl cooler scan [seconds]                   Scan BLE for CoolingSystem LCT21xxx / LCT22xxx coolers
      mrctl cooler fan <auto|30|40|60|90|100|0..100|off>
                                                    Set cooler fan gear (Windows) or raw duty / off
      mrctl cooler pump <auto|45|60|max|off|custom|0..100> [--volt 7|8|11|12]
                                                    Set pump gear (Windows) or raw duty & voltage
      mrctl cooler pump custom <0..100> [--volt 7|8|11|12]
                                                    Stepless pump duty + voltage rail (same as 0..100)
      mrctl cooler light <profile> [RRGGBB]          Apply Windows liquid light preset:
                                                    cyan-static|cyan-breath|colorful|colorful-breath|
                                                    custom-static|custom-breath|rotate|fan-spin|fan-rainbow|off
      mrctl cooler led head <RRGGBB|off> [--mode static|breathe|colorful|breathecolor]
                                                    Set pump-head LED color & effect
      mrctl cooler led fan <RRGGBB|off> [--zone 1..6] [--mode 0..3]
                                                    Set fan LED color & zone (LCT22002) / mode (LCT21001)
      mrctl cooler prime <start|stop>               Start/stop water-fill (priming) cycle
      mrctl cooler meter                            Query flow meter state (OK / FAULT)
      mrctl cooler sleep                            Put cooler into standby (sleep)
      mrctl cooler lineoff                          Send line-off (keeps cooler running, drops BLE link)
      mrctl cooler system <on|off>                  System enable / disable outputs
      mrctl cooler reset                            Reset all cooler outputs to defaults
      mrctl cooler telemetry                        Request 25-byte telemetry packet (diagnostic)
      mrctl sensors [watch [seconds]] [--gpu-low auto|0x046B|0x046D]
                                                    Print or stream live temperatures & fan RPMs
      mrctl keys                                    Watch live Uniwill WMI hotkey events (Ctrl+C to stop)
      mrctl ec-dump                                 Dump safe diagnostic EC registers
      mrctl diag                                    Print complete machine + kext + EC diagnostic report
    """)
    exit(0)
}

func die(_ msg: String) -> Never {
    fputs("error: \(msg)\n", stderr)
    exit(1)
}

func parseOnOff(_ s: String) -> Bool {
    switch s.lowercased() {
    case "on", "1", "true", "yes":   return true
    case "off", "0", "false", "no":  return false
    default: die("expected 'on' or 'off', got '\(s)'")
    }
}

func parseGpuLowMode(_ args: [String]) -> GpuFanLowByteMode {
    if let i = args.firstIndex(of: "--gpu-low"), i + 1 < args.count {
        switch args[i + 1].lowercased() {
        case "0x046b", "046b", "a": return .reg046B
        case "0x046d", "046d", "b": return .reg046D
        default:                    return .auto
        }
    }
    return .auto
}

func formatRPM(_ rpm: Int?, duty: Int?) -> String {
    let base: String
    if let r = rpm {
        base = r == 0 ? "Off" : "\(r) RPM"
    } else {
        base = "—"
    }
    if let d = duty { return "\(base) (\(d)%)" }
    return base
}

func printStatus(_ dev: MechrevoDevice, gpuLow: GpuFanLowByteMode) throws {
    let st = try dev.readState(gpuLowByteMode: gpuLow)
    let bat = BatteryInfo.read()
    let m = MachineInfo.read()

    print("Machine:         \(m.model)" + (m.cpuBrand.map { " (\($0))" } ?? ""))
    print("Driver:          \(dev.capabilities.serviceClass) v\(dev.capabilities.driverVersion) [\(dev.capabilities.driverCaps.summary)]")
    print(String(format: "Project ID:      0x%02X (%d) · Universal Fan Ctrl: %@",
                 dev.capabilities.projectID, dev.capabilities.projectID,
                 dev.capabilities.supportsUniversalFanCtrl ? "Yes" : "No"))
    print("Keyboard:        \(dev.capabilities.keyboardBackend.rawValue)")
    print("")
    print("Performance:     \(st.performanceMode.rawValue)")
    print("Fan Mode:        \(st.fanControlMode.rawValue) (Boost: \(st.fanBoost ? "ON" : "off"), TableLatch: \(st.fanTableLatched ? "ON" : "off"), Isolated: \(st.fanIsolated ? "yes" : "linked"))")
    print("CPU Temp:        \(st.sensors.cpuTempC.map { "\($0) °C" } ?? "—")")
    print("GPU Temp:        \((st.sensors.gpuTempC ?? 0) > 0 ? "\(st.sensors.gpuTempC!) °C" : "Idle / Off (0 °C)")")
    print("CPU Fan:         \(formatRPM(st.sensors.cpuFanRPM, duty: st.sensors.cpuFanDutyPercent))")
    let lowTag = st.sensors.resolvedGpuLowByte.map { String(format: " [low: 0x%04X]", $0) } ?? ""
    print("GPU Fan:         \(formatRPM(st.sensors.gpuFanRPM, duty: st.sensors.gpuFanDutyPercent))\(lowTag)")
    print("AC Adapter:      \(st.sensors.acAdapterPlugged == true ? "Plugged in" : "Battery")")
    print("Charge Limit:    \(st.chargeLimitPercent >= 100 ? "Off (100%)" : "\(st.chargeLimitPercent)%") (Gate: \(st.batteryGateActive ? "active" : "idle"))")
    if let b = bat {
        let pct = b.percent.map { "\($0)%" } ?? "—"
        let hlth = b.healthPercent.map { " · health \($0)%" } ?? ""
        let cyc = b.cycleCount.map { " · \($0) cycles" } ?? ""
        let pwr = b.watts.map { String(format: " · %.1f W", $0) } ?? ""
        print("Battery (OS):    \(pct)\(hlth)\(cyc)\(pwr)")
    }
    print("")
    let active = st.activePowerLimits
    print("Active Limits:   PL1=\(active.pl1)W · PL2=\(active.pl2)W · PL4=\(active.pl4)W (\(st.performanceMode.rawValue))")
    print("Preset Limits:   office=\(st.officePL1)/\(st.officePL2)/\(st.officePL4)W · balanced=\(st.balancePL1)/\(st.balancePL2)/\(st.balancePL4)W · turbo=\(st.turboPL1)/\(st.turboPL2)/\(st.turboPL4)W")
    print("Custom Limits:   PL1=\(st.customPL1)W · PL2=\(st.customPL2)W · PL4=\(st.customPL4)W · TCC=0x\(String(format: "%02X", st.customTCCRaw))")
    print("Fn Lock:         \(st.fnLock ? "on" : "off")")
    print("Win Key Lock:    \(st.winKeyLocked ? "locked" : "unlocked")")
    print("USB Always-On:   \(st.usbAlwaysOn ? "on" : "off")")
    print("AC Auto-Boot:    \(st.acAutoBoot ? "on" : "off")")
    print("Camera Power:    \(st.cameraEnabled ? "on" : "cutoff")")
    print("Kbd Backlight:   level \(st.kbdLevel)/4\(st.kbdRainbow ? " (rainbow)" : "")")
}

// MARK: - Water Cooler (BLE)

/// Connects to the external water cooler, runs `body` once the `sw` handshake completes,
/// then waits 1 s for writes to flush and exits.
func withCooler(timeout: TimeInterval = 18, _ body: @escaping (WaterCoolerController) throws -> Void) -> Never {
    let c = WaterCoolerController()
    var started = false
    c.onUpdate = {
        guard !started else { return }
        switch c.state {
        case .ready:
            started = true
            var code: Int32 = 0
            do { try body(c) } catch {
                fputs("error: \(error.localizedDescription)\n", stderr); code = 1
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                c.disconnect()
                exit(code)
            }
        case .notFound:
            started = true
            fputs("error: water cooler not found — make sure it is powered on with the blue LED blinking\n", stderr)
            exit(1)
        case .bluetoothOff:
            started = true; fputs("error: Bluetooth is off\n", stderr); exit(1)
        case .unauthorized:
            started = true; fputs("error: Bluetooth permission denied for mrctl\n", stderr); exit(1)
        case .failed(let msg):
            started = true; fputs("error: \(msg)\n", stderr); exit(1)
        default:
            break
        }
    }
    c.start()
    RunLoop.main.run(until: Date().addingTimeInterval(timeout))
    if !started { fputs("error: timed out waiting for water cooler\n", stderr); exit(1) }
    exit(0)
}

func runCoolerCLI(_ a: [String]) -> Never {
    func opt(_ flag: String) -> String? {
        if let i = a.firstIndex(of: flag), i + 1 < a.count { return a[i + 1] }
        return nil
    }
    let sub = a.count >= 2 ? a[1].lowercased() : "status"
    switch sub {
    case "scan":
        let secs = (a.count >= 3 ? Double(a[2]) : nil) ?? 6.0
        let s = CoolerScanner()
        var hits = 0
        s.onDevice = { name, rssi, conn in
            guard name.contains("CoolingSystem") || name.contains("LCT2") else { return }
            hits += 1
            print("found \(name)  rssi=\(rssi) dBm  connectable=\(conn)")
            fflush(stdout)
        }
        s.start()
        RunLoop.main.run(until: Date().addingTimeInterval(secs))
        s.stop()
        if s.bluetoothOff { die("Bluetooth is off") }
        if hits == 0 { print("No CoolingSystem device advertising. Put the cooler into pairing mode (blue LED blinking).") }
        exit(0)

    case "status", "info":
        withCooler { c in
            c.queryMeter()
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            print("Water Cooler:    \(c.deviceName ?? "CoolingSystem")")
            print("Firmware:        \(c.firmware ?? "—")")
            let meter = c.meterOK.map { $0 ? "OK (flow normal)" : "FAULT (check pump / water level)" } ?? "unknown"
            let raw = c.meterRaw.map { String(format: "0x%02X", $0) } ?? "—"
            print("Flow Meter:      \(meter) [raw \(raw)]")
        }

    case "fan":
        guard a.count >= 3 else { die("usage: mrctl cooler fan <auto|30|40|60|90|100|0..100|off>") }
        let token = a[2].lowercased()
        if token == "off" {
            withCooler { c in c.setFan(on: false, duty: 0); print("Cooler fan: OFF") }
        }
        // Strategy tiers 30 / 40 / 60 / 90 %; gear 4 (100 %) is for Smart Control >= 85 °C.
        // `auto` is host-side (menu bar app), so the CLI applies the 30% baseline gear.
        let gears: [String: (gear: Int, label: String)] = [
            "auto": (0, "auto baseline (30%)"),
            "30": (0, "30%"), "40": (1, "40%"), "60": (2, "60%"), "90": (3, "90%"), "100": (4, "100%")
        ]
        if let entry = gears[token] {
            withCooler { c in
                c.setFanProfile(entry.gear)
                print("Cooler fan gear: \(entry.label)")
            }
        }
        if let d = Int(token), (0...100).contains(d) {
            withCooler { c in c.setFan(on: true, duty: d); print("Cooler fan: ON at \(d)%") }
        }
        die("fan duty must be auto, 30/40/60/90/100, 0..100 or 'off'")

    case "pump":
        guard a.count >= 3 else { die("usage: mrctl cooler pump <auto|45|60|max|off|custom|0..100> [--volt 7|8|11|12]") }
        let token = a[2].lowercased()
        var volt = CoolerPumpVoltage.v7
        if let vs = opt("--volt") {
            guard let v = Int(vs), let pv = CoolerPumpVoltage(volts: v) else { die("--volt must be 7, 8, 11 or 12") }
            volt = pv
        }
        if token == "off" {
            withCooler { c in c.setPumpProfile(.off); print("Cooler pump: OFF") }
        }
        // Note: `.auto` is host-side (menu bar app); the CLI baseline applies the 45% cruise gear.
        let gears: [String: CoolerPumpProfile] = [
            "auto": .auto, "45": .cruise, "60": .balanced, "max": .turbo, "turbo": .turbo
        ]
        if token == "custom" {
            guard let ds = opt("--duty") ?? (a.count >= 4 && Int(a[3]) != nil ? a[3] : nil),
                  let d = Int(ds), (0...100).contains(d) else {
                die("usage: mrctl cooler pump custom <0..100> [--volt 7|8|11|12]")
            }
            withCooler { c in
                c.setPump(on: true, duty: d, voltage: volt)
                print("Cooler pump custom: ON at \(d)%, \(volt.title)")
            }
        }
        if let gear = gears[token] {
            withCooler { c in
                c.setPumpProfile(gear)
                if gear == .auto {
                    print("Cooler pump gear: auto baseline (45%); full auto runs in the menu bar app")
                } else {
                    print("Cooler pump gear: \(gear.title)")
                }
            }
        }
        guard let d = Int(token), (0...100).contains(d) else { die("pump must be auto/45/60/max/off or 0..100") }
        withCooler { c in c.setPump(on: true, duty: d, voltage: volt); print("Cooler pump: ON at \(d)%, \(volt.title)") }

    case "light":
        guard a.count >= 3 else { die("usage: mrctl cooler light <profile> [RRGGBB]") }
        let key = a[2].lowercased()
        let profiles: [String: CoolerLightProfile] = [
            "cyan-static": .cyanStatic, "cyanstatic": .cyanStatic,
            "cyan-breath": .cyanBreath, "cyanbreath": .cyanBreath,
            "colorful": .colorful,
            "colorful-breath": .colorfulBreath, "colorfulbreath": .colorfulBreath,
            "custom-static": .customStatic, "customstatic": .customStatic,
            "custom-breath": .customBreath, "custombreath": .customBreath,
            "rotate": .rotateSpot, "rotate-spot": .rotateSpot, "rotating-spot": .rotateSpot,
            "fan-spin": .fanRotate, "fanrotate": .fanRotate,
            "fan-rainbow": .fanRainbow, "fanrainbow": .fanRainbow,
            "off": .off
        ]
        guard let profile = profiles[key] else { die("unknown light profile '\(a[2])'") }
        var rgb = LEDColor(r: 0, g: 255, b: 255)
        if a.count >= 4, let parsed = LEDColor(hex: a[3]) { rgb = parsed }
        withCooler { c in
            c.applyLightProfile(profile, color: rgb)
            print("Cooler light: \(profile.title)\(profile.usesColor ? " [\(rgb.hexString)]" : "")")
        }

    case "led":
        guard a.count >= 4 else {
            die("usage: mrctl cooler led <head|fan> <RRGGBB|off> [--mode static|breathe|colorful|breathecolor] [--zone 1..6]")
        }
        let which = a[2].lowercased()
        let val = a[3]
        let off = val.lowercased() == "off"
        var rgb = LEDColor(r: 0, g: 0, b: 0)
        if !off {
            guard let parsed = LEDColor(hex: val) else { die("invalid color '\(val)' (expected RRGGBB or off)") }
            rgb = parsed
        }
        if which == "head" {
            var mode: CoolerLEDMode = .staticColor
            if let ms = opt("--mode")?.lowercased() {
                switch ms {
                case "static", "staticcolor": mode = .staticColor
                case "breathe", "breathing":  mode = .breathe
                case "colorful":              mode = .colorful
                case "breathecolor":          mode = .breatheColor
                default: die("--mode must be static, breathe, colorful or breathecolor")
                }
            }
            withCooler { c in
                c.setHeadLED(on: !off, color: rgb, mode: mode)
                print(off ? "Head LED: OFF" : "Head LED: \(rgb.hexString) mode=\(mode.title)")
            }
        } else if which == "fan" {
            var raw: UInt8 = 1
            if let zs = opt("--zone"), let z = Int(zs), (1...6).contains(z) {
                raw = UInt8(z)
            } else if let ms = opt("--mode")?.lowercased() {
                switch ms {
                case "static": raw = 0
                case "breathe", "breathing": raw = 1
                case "colorful": raw = 2
                case "breathecolor": raw = 3
                default:
                    if let n = UInt8(ms), n <= 6 { raw = n } else { die("--mode expects 0..6 or static/breathe/colorful/breathecolor") }
                }
            }
            withCooler { c in
                c.setFanLED(on: !off, color: rgb, mode: raw)
                print(off ? "Fan LED: OFF" : "Fan LED: \(rgb.hexString) byte6=\(raw)")
            }
        } else {
            die("led target must be 'head' or 'fan'")
        }

    case "prime", "fill":
        guard a.count >= 3 else { die("usage: mrctl cooler prime <start|stop>") }
        switch a[2].lowercased() {
        case "start", "on":
            withCooler { c in c.startPriming(); print("Water fill (priming) started — pump pulses for ~68 s, fan 50%.") }
        case "stop", "off":
            withCooler { c in c.stopPriming(); print("Water fill (priming) stopped.") }
        default:
            die("usage: mrctl cooler prime <start|stop>")
        }

    case "meter", "flow":
        withCooler { c in
            c.queryMeter()
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            print("Flow meter: \(c.meterOK.map { $0 ? "OK" : "FAULT" } ?? "unknown")")
        }

    case "sleep", "standby":
        withCooler { c in c.sleep(); print("Cooler put into sleep (standby).") }

    case "lineoff":
        withCooler { c in c.lineOff(); print("Line-off sent.") }

    case "system":
        guard a.count >= 3 else { die("usage: mrctl cooler system <on|off>") }
        let on = parseOnOff(a[2])
        withCooler { c in c.setSystem(on: on); print("Cooler system: \(on ? "ON" : "OFF")") }

    case "reset":
        withCooler { c in c.resetAll(); print("Cooler outputs reset to defaults.") }

    case "telemetry":
        withCooler { c in
            c.onTelemetry = { d in
                print("telemetry: " + d.map { String(format: "%02X", $0) }.joined(separator: " "))
            }
            c.requestTelemetry()
            RunLoop.main.run(until: Date().addingTimeInterval(1.0))
            print("Firmware: \(c.firmware ?? "—")")
        }

    default:
        die("unknown cooler subcommand '\(a[1])' (run 'mrctl --help')")
    }
}

// MARK: - Main Entry

let args = Array(CommandLine.arguments.dropFirst())
if args.isEmpty || args[0] == "-h" || args[0] == "--help" || args[0] == "help" {
    usage()
}

let cmd = args[0].lowercased()
let gpuLowMode = parseGpuLowMode(args)

if cmd == "cooler" || cmd == "watercooler" {
    runCoolerCLI(args)
}

do {
    if cmd == "keys" {
        print("Listening for Uniwill WMI hotkey events from local_mechrevo_WMI (Ctrl+C to stop)...")
        fflush(stdout)
        guard let listener = WMIEventListener(handler: { code in
            let name: String
            if UniwillWMIEvent.modeSwitchCodes.contains(code) { name = "Q-Key / Performance Mode" }
            else if code == 168 { name = "Mode State Echo" }
            else if code == 50 { name = "Mode Indicator Echo" }
            else if UniwillWMIEvent.fanBoostCodes.contains(code) { name = "Fn+1 / Fan Boost" }
            else if code == UniwillWMIEvent.kbdBrightUp { name = "Fn+F7 / Backlight Up" }
            else if code == UniwillWMIEvent.kbdBrightDown { name = "Fn+F6 / Backlight Down" }
            else if code == UniwillWMIEvent.kbdBrightCycle { name = "Backlight Cycle" }
            else if code == UniwillWMIEvent.cameraShutter { name = "Camera E-Shutter" }
            else if UniwillWMIEvent.airplaneCodes.contains(code) { name = "Airplane / Wi-Fi Toggle" }
            else { name = "Unknown" }
            print(String(format: "WMI event: %u (0x%04X) — %@", code, code, name))
            fflush(stdout)
        }) else {
            die("local_mechrevo_WMI is not loaded or no Uniwill WMI event GUID was found.")
        }
        withExtendedLifetime(listener) {
            RunLoop.main.run()
        }
        exit(0)
    }

    let dev = try MechrevoDevice()

    switch cmd {
    case "status":
        try printStatus(dev, gpuLow: gpuLowMode)

    case "perf", "mode":
        guard args.count >= 2 else { die("usage: mrctl perf <office|balanced|turbo|custom>") }
        guard let mode = PerformanceMode(rawValue: args[1].lowercased()) else {
            die("unknown mode '\(args[1])' (expected office, balanced, turbo, or custom)")
        }
        try dev.setPerformanceMode(mode, customProfile: mode == .custom ? CustomPowerProfile() : nil)
        print("Performance mode set to: \(mode.rawValue)")

    case "fan":
        guard args.count >= 2 else { die("usage: mrctl fan <auto|boost|manual|curve> ...") }
        switch args[1].lowercased() {
        case "auto":
            try dev.setFanAuto()
            print("Fan control restored to Auto.")
        case "boost":
            guard args.count >= 3 else { die("usage: mrctl fan boost <on|off>") }
            let on = parseOnOff(args[2])
            try dev.setFanBoost(on)
            print("Fan Boost: \(on ? "ON" : "off")")
        case "manual":
            guard args.count >= 3, let cpu = Int(args[2]) else { die("usage: mrctl fan manual <cpu%> [gpu%]") }
            let gpu = (args.count >= 4 ? Int(args[3]) : nil) ?? cpu
            try dev.setManualFanSpeed(cpuPercent: cpu, gpuPercent: gpu)
            print("Manual fan speed applied: CPU=\(min(100, max(0, cpu)))% GPU=\(min(100, max(0, gpu)))% (96°C hardware fail-safe armed)")
        case "curve":
            let preset = args.count >= 3 ? args[2].lowercased() : "balanced"
            let independent = args.contains("--independent")
            let pts: [FanCurvePoint]
            switch preset {
            case "quiet":      pts = FanTableData.defaultQuietCurve
            case "aggressive": pts = FanTableData.defaultAggressiveCurve
            case "balanced":   pts = FanTableData.defaultBalancedCurve
            default: die("unknown curve preset '\(preset)' (expected quiet, balanced, or aggressive)")
            }
            try dev.setFanCurve(cpuPoints: pts, gpuPoints: pts, linkGpuToCpu: !independent)
            print("16-step RamFan1p5 curve '\(preset)' written to EC (GPU fan \(independent ? "independent" : "linked to CPU temp")).")
        default:
            die("unknown fan subcommand '\(args[1])'")
        }

    case "tdp", "power":
        guard args.count >= 4,
              let pl1 = Int(args[1]),
              let pl2 = Int(args[2]),
              let pl4 = Int(args[3]) else {
            die("usage: mrctl tdp <pl1> <pl2> <pl4> [tcc_target_c]")
        }
        let tcc = args.count >= 5 ? Int(args[4]) : nil
        let profile = CustomPowerProfile(
            pl1Watts: pl1,
            pl2Watts: pl2,
            pl4Watts: pl4,
            tccEnabled: tcc != nil,
            tccTargetC: tcc ?? 92
        ).validated()
        try dev.applyCustomPowerProfile(profile)
        print("Custom power profile applied: PL1=\(profile.pl1Watts)W PL2=\(profile.pl2Watts)W PL4=\(profile.pl4Watts)W"
              + (profile.tccEnabled ? " TCC=\(profile.tccTargetC)°C" : " TCC=factory"))

    case "battery", "charge":
        guard args.count >= 2 else { die("usage: mrctl battery <40..100|off> [--pulse]") }
        let pulse = args.contains("--pulse")
        let pct: Int
        if args[1].lowercased() == "off" {
            pct = 100
        } else if let n = Int(args[1]), (40...100).contains(n) {
            pct = n
        } else {
            die("expected percentage 40..100 or 'off'")
        }
        if pulse {
            print("Writing charge limit \(pct)% and pulsing 0x07C3 for 2.5 s to persist into EC...")
            fflush(stdout)
        }
        try dev.setBatteryChargeLimit(pct, persistWithPulse: pulse)
        print("Battery charge limit set to: \(pct >= 100 ? "Off (100%)" : "\(pct)%")")

    case "fnlock":
        guard args.count >= 2 else { die("usage: mrctl fnlock <on|off>") }
        let on = parseOnOff(args[1])
        try dev.setFnLock(on)
        print("Fn Lock: \(on ? "on" : "off")")

    case "winkey":
        guard args.count >= 2 else { die("usage: mrctl winkey <on|off>") }
        let on = parseOnOff(args[1])
        try dev.setWinKeyLock(on)
        print("Win Key Lock: \(on ? "locked" : "unlocked")")

    case "usb":
        guard args.count >= 2 else { die("usage: mrctl usb <on|off>") }
        let on = parseOnOff(args[1])
        try dev.setUsbAlwaysOn(on)
        print("Always-on USB: \(on ? "on" : "off")")

    case "acboot":
        guard args.count >= 2 else { die("usage: mrctl acboot <on|off>") }
        let on = parseOnOff(args[1])
        try dev.setAcAutoBoot(on)
        print("AC Auto-Boot: \(on ? "on" : "off")")

    case "camera":
        guard args.count >= 2 else { die("usage: mrctl camera <on|off>") }
        let on = parseOnOff(args[1])
        try dev.setCameraEnabled(on)
        print("Camera hardware power: \(on ? "enabled" : "cut off")")

    case "kbd":
        guard args.count >= 2 else { die("usage: mrctl kbd <off|on|level|color|rainbow|breathing|effect|speed|palette|state> ...") }
        let isITE8291 = dev.capabilities.keyboardBackend == .ite8291HID
        func opt(_ flag: String) -> String? {
            if let i = args.firstIndex(of: flag), i + 1 < args.count { return args[i + 1] }
            return nil
        }
        switch args[1].lowercased() {
        case "off":
            if isITE8291 { try dev.setIte8291Off() }
            else { try dev.setKeyboardLighting(effect: .off, brightnessLevel: 0) }
            print("Keyboard backlight turned off.")
        case "on":
            if isITE8291 { try dev.setIte8291BrightnessLevel(2) }
            else { try dev.setKeyboardLighting(effect: .staticColor, brightnessLevel: 2) }
            print("Keyboard backlight turned on.")
        case "level":
            guard args.count >= 3, let lvl = Int(args[2]), (0...4).contains(lvl) else {
                die("usage: mrctl kbd level <0..4>")
            }
            if isITE8291 {
                try lvl == 0 ? dev.setIte8291Off() : dev.setIte8291BrightnessLevel(lvl)
            } else {
                try dev.setKeyboardLighting(effect: lvl == 0 ? .off : .staticColor, brightnessLevel: lvl, color: .white)
            }
            print("Keyboard backlight level set to \(lvl)/4.")
        case "color", "static":
            guard args.count >= 3, let rgb = LEDColor(hex: args[2]) else {
                die("usage: mrctl kbd color <RRGGBB> [level 1..4] [--save]")
            }
            let lvl = args.count >= 4 && Int(args[3]) != nil ? (Int(args[3]) ?? 3) : 3
            guard (0...4).contains(lvl) else { die("level must be 0..4") }
            let save = args.contains("--save")
            if isITE8291 {
                try dev.setIte8291Static(color: rgb, brightnessLevel: lvl, save: save)
            } else {
                try dev.setKeyboardLighting(effect: lvl == 0 ? .off : .staticColor, brightnessLevel: lvl, color: rgb)
            }
            print("Keyboard backlight set to \(rgb.hexString) (level \(lvl)/4\(save ? ", saved" : "")).")
        case "rainbow":
            let lvl = args.count >= 3 ? (Int(args[2]) ?? 3) : 3
            try dev.setKeyboardLighting(effect: .rainbow, brightnessLevel: lvl)
            print("Keyboard backlight set to rainbow (level \(lvl)/4).")
        case "breathing":
            let lvl = args.count >= 3 ? (Int(args[2]) ?? 3) : 3
            try dev.setKeyboardLighting(effect: .breathing, brightnessLevel: lvl)
            print("Keyboard backlight set to breathing (level \(lvl)/4).")
        case "effect":
            guard args.count >= 3 else {
                die("usage: mrctl kbd effect <name> [--level 1..4] [--speed 0..11] [--palette <name>] [--direction <name>] [--reactive]")
            }
            let name = args[2].lowercased()
            guard let eff = Ite8291Effect.allCases.first(where: { "\($0)" == name }) else {
                die("unknown effect '\(name)'. Available: " + Ite8291Effect.allCases.map { "\($0)" }.joined(separator: ", "))
            }
            let lvl = opt("--level").flatMap { Int($0) } ?? 3
            guard (1...4).contains(lvl) else { die("--level must be 1..4") }
            let speed = opt("--speed").flatMap { Int($0) } ?? 5
            guard (0...11).contains(speed) else { die("--speed must be 0..11") }
            let palette: Ite8291Palette
            if let ps = opt("--palette")?.lowercased() {
                guard let p = Ite8291Palette.allCases.first(where: { "\($0)" == ps }) else {
                    die("unknown palette '\(ps)'. Available: " + Ite8291Palette.selectable.map { "\($0)" }.joined(separator: ", "))
                }
                palette = p
            } else {
                palette = .random
            }
            let direction: Ite8291Direction
            if let ds = opt("--direction")?.lowercased() {
                guard let d = Ite8291Direction.allCases.first(where: { "\($0)" == ds }) else {
                    die("unknown direction '\(ds)'. Available: right, left, up, down")
                }
                direction = d
            } else {
                direction = .right
            }
            let reactive = args.contains("--reactive")
            let save = args.contains("--save")
            if isITE8291 {
                try dev.setIte8291Lighting(effect: eff, brightnessLevel: lvl, speed: speed, palette: palette, direction: direction, reactive: reactive, save: save)
                print("Keyboard effect set to \(name) (level \(lvl)/4, speed \(speed), palette \(palette), direction \(direction)\(reactive ? ", reactive" : "")\(save ? ", saved" : "")).")
            } else {
                switch eff {
                case .rainbow:   try dev.setKeyboardLighting(effect: .rainbow, brightnessLevel: lvl)
                case .breathing: try dev.setKeyboardLighting(effect: .breathing, brightnessLevel: lvl)
                default: die("effect '\(name)' requires ITE 8291 (048D:600B) keyboard")
                }
                print("Keyboard effect set to \(name) (level \(lvl)/4).")
            }
        case "speed":
            guard args.count >= 3, let sp = Int(args[2]), (0...11).contains(sp) else {
                die("usage: mrctl kbd speed <0..11>")
            }
            guard isITE8291, let st = dev.readIte8291State(), let eff = st.effectKind else {
                die("current effect state unavailable (requires ITE 8291 and an active effect)")
            }
            let dir = st.directionKind == .none ? .right : st.directionKind
            try dev.setIte8291Lighting(effect: eff, brightnessLevel: max(1, st.brightnessLevel), speed: sp, palette: st.palette, direction: dir, reactive: st.isReactive)
            print("Keyboard effect speed set to \(sp).")
        case "palette":
            guard args.count >= 4, let slot = Int(args[2]), (1...7).contains(slot), let rgb = LEDColor(hex: args[3]) else {
                die("usage: mrctl kbd palette <slot 1..7> <RRGGBB>")
            }
            try dev.setIte8291PaletteColor(slot: slot, color: rgb)
            print("Palette slot \(slot) set to \(rgb.hexString).")
        case "state":
            guard let s = dev.readIte8291State() else { die("not an ITE 8291 (048D:600B) keyboard") }
            let eff = s.effectKind.map { "\($0)" } ?? (s.effect == 0x33 ? "user mode" : "0x\(String(s.effect, radix: 16))")
            print("off: \(s.isOff)  effect: \(eff)  speed: \(s.speed)  brightness: \(s.brightness)/50 (level \(s.brightnessLevel)/4)  palette: \(s.palette)  direction: \(s.directionKind)  reactive: \(s.isReactive)")
        case "brightness":
            guard args.count >= 3, let val = Int(args[2]), (0...50).contains(val) else {
                die("usage: mrctl kbd brightness <0..50>")
            }
            guard isITE8291 else { die("kbd brightness requires ITE 8291 (048D:600B) keyboard") }
            if val == 0 { try dev.setIte8291Off() } else { try dev.setIte8291Brightness(val) }
            print("Keyboard brightness set to \(val)/50.")
        case "firmware":
            guard let fw = dev.readIte8291Firmware() else { die("not an ITE 8291 (048D:600B) keyboard") }
            print("Keyboard firmware: \(fw)")
        case "keys":
            guard args.count >= 3 else {
                die("usage: mrctl kbd keys <rainbow|fire|ocean|night|white|RRGGBB> [--brightness 0..50] [--save]")
            }
            guard isITE8291 else { die("kbd keys requires ITE 8291 (048D:600B) keyboard") }
            let arg = args[2].lowercased()
            let grid: [[LEDColor]]
            if let pattern = KeyPattern(rawValue: arg) {
                grid = pattern.grid
            } else if let rgb = LEDColor(hex: args[2]) {
                grid = KeyGrid.uniform(rgb)
            } else {
                die("unknown pattern or color '\(args[2])'")
            }
            let brightness = opt("--brightness").flatMap { Int($0) } ?? 25
            guard (0...50).contains(brightness) else { die("--brightness must be 0..50") }
            try dev.setIte8291Keys(grid, brightness: brightness, save: args.contains("--save"))
            print("Keyboard per-key pattern applied (brightness \(brightness)/50\(args.contains("--save") ? ", saved" : "")).")
        default:
            die("unknown kbd subcommand '\(args[1])'")
        }

    case "lightbar", "lb":
        guard args.count >= 2 else {
            die("usage: mrctl lightbar <effect|solid|off|palette|firmware> ...")
        }
        guard dev.capabilities.supportsLightBar else {
            die("no ITE 8233 light bar (048D:7001) detected")
        }
        func opt(_ flag: String) -> String? {
            if let i = args.firstIndex(of: flag), i + 1 < args.count { return args[i + 1] }
            return nil
        }
        switch args[1].lowercased() {
        case "off":
            try dev.setIte8291LightBar(Ite8291LightBarConfig(isOn: false, brightness: 0))
            print("Light bar turned off.")
        case "solid":
            guard args.count >= 3, let rgb = LEDColor(hex: args[2]) else {
                die("usage: mrctl lightbar solid <RRGGBB> [--brightness 0..100] [--save]")
            }
            let brightness = opt("--brightness").flatMap { Int($0) } ?? 80
            guard (0...100).contains(brightness) else { die("--brightness must be 0..100") }
            var colors = Ite8291LightBarConfig.defaultPalette
            colors[0] = rgb
            let cfg = Ite8291LightBarConfig(isOn: true, effect: .solid, brightness: brightness, speed: 5,
                                            colors: colors, usePalette: false, direction: .none,
                                            saveToFlash: args.contains("--save"))
            try dev.setIte8291LightBar(cfg)
            print("Light bar solid \(rgb.hexString) (brightness \(brightness)/100\(args.contains("--save") ? ", saved" : "")).")
        case "effect":
            guard args.count >= 3 else {
                die("usage: mrctl lightbar effect <solid|breathing|wave|convergence|neon|running> [--brightness 0..100] [--speed 1..10] [--color RRGGBB[,RRGGBB...]] [--multi] [--direction none|right|left] [--save]")
            }
            let name = args[2].lowercased()
            guard let eff = Ite8291LightBarEffect.allCases.first(where: { "\($0)" == name }) else {
                die("unknown light bar effect '\(name)'. Available: solid, breathing, wave, convergence, neon, running")
            }
            let brightness = opt("--brightness").flatMap { Int($0) } ?? 80
            guard (0...100).contains(brightness) else { die("--brightness must be 0..100") }
            let speed = opt("--speed").flatMap { Int($0) } ?? 5
            guard (1...10).contains(speed) else { die("--speed must be 1..10") }
            var colors = Ite8291LightBarConfig.defaultPalette
            if let cs = opt("--color") {
                let parsed = cs.split(separator: ",").compactMap { LEDColor(hex: String($0)) }
                guard !parsed.isEmpty else { die("--color expects RRGGBB or RRGGBB,RRGGBB,...") }
                for (i, c) in parsed.prefix(7).enumerated() { colors[i] = c }
            }
            var direction: Ite8291LightBarDirection = .none
            if let ds = opt("--direction")?.lowercased() {
                guard let d = Ite8291LightBarDirection.allCases.first(where: { "\($0)" == ds }) else {
                    die("unknown direction '\(ds)' (none, right, left)")
                }
                direction = d
            }
            let cfg = Ite8291LightBarConfig(
                isOn: true, effect: eff, brightness: brightness, speed: speed,
                colors: colors, usePalette: args.contains("--multi"),
                direction: direction, saveToFlash: args.contains("--save")
            )
            try dev.setIte8291LightBar(cfg)
            print("Light bar effect set to \(name) (brightness \(brightness)/100, speed \(speed)\(args.contains("--multi") ? ", multi-color" : "")\(args.contains("--save") ? ", saved" : "")).")
        case "palette":
            guard args.count >= 4, let slot = Int(args[2]), (1...7).contains(slot), let rgb = LEDColor(hex: args[3]) else {
                die("usage: mrctl lightbar palette <slot 1..7> <RRGGBB>")
            }
            try dev.setIte8291LightBarPaletteColor(slot: slot, color: rgb)
            print("Light bar palette slot \(slot) set to \(rgb.hexString).")
        case "firmware":
            guard let fw = dev.readIte8291LightBarFirmware() else { die("light bar firmware unavailable") }
            print("Light bar firmware: \(fw)")
        default:
            die("unknown lightbar subcommand '\(args[1])'")
        }

    case "sensors":
        let watch = args.contains("watch")
        var interval = 1.0
        if let wi = args.firstIndex(of: "watch"), wi + 1 < args.count, let secs = Double(args[wi + 1]), secs > 0.2 {
            interval = secs
        }
        repeat {
            let s = Sensors.read(from: dev.connection, caps: dev.capabilities.driverCaps, gpuLowByteMode: gpuLowMode)
            let cpuT = s.cpuTempC.map { "\($0)°C" } ?? "—"
            let gpuT = (s.gpuTempC ?? 0) > 0 ? "\(s.gpuTempC!)°C" : "Off"
            let f1 = formatRPM(s.cpuFanRPM, duty: s.cpuFanDutyPercent)
            let f2 = formatRPM(s.gpuFanRPM, duty: s.gpuFanDutyPercent)
            print("CPU: \(cpuT)  |  GPU: \(gpuT)  |  Fan1: \(f1)  |  Fan2: \(f2)")
            fflush(stdout)
            if watch { Thread.sleep(forTimeInterval: interval) }
        } while watch

    case "ec-dump":
        for item in dev.readDiagnosticSnapshot() {
            let padded = item.name.padding(toLength: 24, withPad: " ", startingAt: 0)
            let valStr = item.value.map { String(format: "0x%02X (%3d)", $0, $0) } ?? "ERR"
            print(String(format: "0x%04X  %@  %@", item.addr, padded, valStr))
        }

    case "diag":
        try printStatus(dev, gpuLow: gpuLowMode)
        print("\n--- EC Register Snapshot ---")
        for item in dev.readDiagnosticSnapshot() {
            let padded = item.name.padding(toLength: 24, withPad: " ", startingAt: 0)
            let valStr = item.value.map { String(format: "0x%02X (%3d)", $0, $0) } ?? "ERR"
            print(String(format: "0x%04X  %@  %@", item.addr, padded, valStr))
        }

    default:
        die("unknown command '\(cmd)' (run 'mrctl --help')")
    }
} catch {
    die(error.localizedDescription)
}
