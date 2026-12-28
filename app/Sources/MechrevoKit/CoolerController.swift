import Foundation
import CoreBluetooth
import os

private let coolerLog = Logger(subsystem: "local.mechrevo.Toolbox", category: "WaterCooler")

private let coolerTxLogLock = NSLock()
private func logCoolerTx(_ data: Data, tag: String) {
    let hex = data.map { String(format: "%02X", $0) }.joined(separator: " ")
    let dir = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/MechrevoToolbox", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let url = dir.appendingPathComponent("cooler-tx.log")
    let line = String(format: "%.3f %@ %@\n", Date().timeIntervalSince1970, tag, hex)
    coolerTxLogLock.lock()
    defer { coolerTxLogLock.unlock() }
    if let fh = try? FileHandle(forWritingTo: url) {
        defer { try? fh.close() }
        fh.seekToEndOfFile()
        fh.write(Data(line.utf8))
    } else {
        try? line.write(to: url, atomically: true, encoding: .utf8)
    }
}

// MARK: - Protocol Types (CoolingSystem LCT21001 / LCT22002, Nordic UART Service)

public enum CoolerPumpVoltage: Int, CaseIterable, Codable, Sendable, Identifiable {
    case v11 = 0
    case v12 = 1
    case v7  = 2
    case v8  = 3

    public var id: Int { rawValue }
    public var volts: Int {
        switch self {
        case .v7:  return 7
        case .v8:  return 8
        case .v11: return 11
        case .v12: return 12
        }
    }
    public init?(volts: Int) {
        switch volts {
        case 7:  self = .v7
        case 8:  self = .v8
        case 11: self = .v11
        case 12: self = .v12
        default: return nil
        }
    }
    public var title: String { "\(volts)V" }
}

public enum CoolerLEDMode: UInt8, CaseIterable, Codable, Sendable, Identifiable {
    case staticColor  = 0
    case breathe      = 1
    case colorful     = 2
    case breatheColor = 3
    case rotateSpot   = 4
    case fanRainbow   = 5

    public var id: UInt8 { rawValue }
    public var title: String {
        switch self {
        case .staticColor:  return L("Static")
        case .breathe:      return L("Breathing")
        case .colorful:     return L("Colorful")
        case .breatheColor: return L("Breathing Color")
        case .rotateSpot:   return L("Rotating Spot")
        case .fanRainbow:   return L("Fan Rainbow")
        }
    }
}

/// Pump gears used by Mechrevo's Windows control center (Auto / 45% / 60% / Max).
/// Auto is resolved on the host from CPU temperature; the other gears map to BLE frames.
public enum CoolerPumpProfile: Int, CaseIterable, Codable, Sendable, Identifiable {
    case auto     = -1
    case custom   = -2  // host-defined stepless duty (0...100) + voltage rail (7/8/11/12 V)
    case off      = 0
    case cruise   = 1   // 45%: 7 V / duty 45
    case balanced = 2   // 60%: 7 V / duty 60
    case turbo    = 3   // Max: 2 V / duty 0 (device's native turbo gear)

    public var id: Int { rawValue }
    public var title: String {
        switch self {
        case .auto:     return L("Auto")
        case .custom:   return L("Custom")
        case .off:      return L("Off")
        case .cruise:   return "45%"
        case .balanced: return "60%"
        case .turbo:    return L("Max")
        }
    }
    public var isOn: Bool { self != .off }
}

/// Windows control-center "散热策略" dropdown.
public enum CoolerStrategy: String, CaseIterable, Codable, Sendable, Identifiable {
    case quieter, quiet, balanced, max, smart, custom

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .quieter:  return L("CoolerStrategy.Quieter")
        case .quiet:    return L("CoolerStrategy.Quiet")
        case .balanced: return L("CoolerStrategy.Balanced")
        case .max:      return L("CoolerStrategy.Max")
        case .smart:    return L("CoolerStrategy.Smart")
        case .custom:   return L("CoolerStrategy.Custom")
        }
    }

    /// Pump voltage rail used internally by each non-custom strategy.
    /// `.max` uses the device's native Max gear (0x1C frame `FE 1C 01 02 00`),
    /// not an 11 V + 100% duty combination.
    /// Voltage codes on the 0x1C frame: 0=11V, 1=12V, 2=7V, 3=8V.
    /// Cooling strategies are independent of performance modes.
    public var strategyPumpVoltage: CoolerPumpVoltage {
        switch self {
        case .quieter:  return .v7
        case .quiet:    return .v8
        case .balanced: return .v8
        case .max, .smart, .custom: return .v7
        }
    }

    /// Fixed fan duty for the four non-auto tiers (low → high: 30 / 40 / 60 / 90 %).
    /// `.smart` resolves fan duty from temperature and only reaches 100 % at >= 85 °C.
    /// `.custom` is exempt from both rules and sends the stepless slider duty as-is.
    public var strategyFanDuty: Int? {
        switch self {
        case .quieter:  return 30
        case .quiet:    return 40
        case .balanced: return 60
        case .max:      return 90
        case .smart, .custom: return nil
        }
    }
}

/// One-entry liquid-cooling light menu, matching the Windows control center.
public enum CoolerLightProfile: String, CaseIterable, Codable, Sendable, Identifiable {
    case cyanStatic, cyanBreath, colorful, colorfulBreath
    case customStatic, customBreath
    case rotateSpot, fanRotate, fanRainbow
    case off

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .cyanStatic:    return L("Cyan Solid")
        case .cyanBreath:    return L("Cyan Breathing")
        case .colorful:      return L("Colorful")
        case .colorfulBreath:return L("Colorful Breathing")
        case .customStatic:  return L("Custom Solid")
        case .customBreath:  return L("Custom Breathing")
        case .rotateSpot:    return L("Rotating Spot")
        case .fanRotate:     return L("Fan Spin")
        case .fanRainbow:    return L("Fan Rainbow")
        case .off:           return L("Off")
        }
    }
    public var usesColor: Bool {
        self == .customStatic || self == .customBreath
    }
    public var isFanOnly: Bool {
        self == .fanRotate || self == .fanRainbow
    }
}

public enum CoolerConnectionState: Equatable, Sendable {
    case idle
    case scanning
    case connecting
    case handshaking
    case ready
    case notFound
    case disconnected
    case bluetoothOff
    case unauthorized
    case failed(String)

    public var isBusy: Bool {
        switch self {
        case .scanning, .connecting, .handshaking: return true
        default: return false
        }
    }
    public var isReady: Bool { self == .ready }

    public var summary: String {
        switch self {
        case .idle:            return L("Not connected")
        case .scanning:        return L("Scanning for water cooler…")
        case .connecting:      return L("Connecting…")
        case .handshaking:     return L("Handshaking…")
        case .ready:           return L("Connected")
        case .notFound:        return L("Cooler not found — power it on with the blue LED blinking, then retry.")
        case .disconnected:    return L("Disconnected")
        case .bluetoothOff:    return L("Bluetooth is off")
        case .unauthorized:    return L("Bluetooth permission denied")
        case .failed(let msg): return msg
        }
    }
}

// MARK: - Controller

/// CoreBluetooth driver for Mechrevo's external water cooling unit.
/// Speaks the CoolingSystem BLE protocol: Nordic UART service, `"sw"` firmware handshake,
/// 8-byte `FE cmd on/off p1 p2 p3 p4 EF` commands, `FE 31/32 .. SS .. EF` meter notifications.
public final class WaterCoolerController: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    public static let serviceUUID = CBUUID(string: "6E400001-B5A3-F393-E0A9-E50E24DCCA9E")
    public static let txUUID      = CBUUID(string: "6E400002-B5A3-F393-E0A9-E50E24DCCA9E")
    public static let rxUUID      = CBUUID(string: "6E400003-B5A3-F393-E0A9-E50E24DCCA9E")

    public private(set) var state: CoolerConnectionState = .idle {
        didSet {
            if oldValue != state {
                coolerLog.notice("cooler state \(oldValue.summary, privacy: .public) -> \(self.state.summary, privacy: .public)")
                onUpdate?()
            }
        }
    }
    public private(set) var deviceName: String?
    public private(set) var firmware: String?
    public private(set) var meterOK: Bool? {
        didSet { if oldValue != meterOK { onUpdate?() } }
    }
    /// Raw meter state byte (2 = flow OK).
    public private(set) var meterRaw: UInt8?
    /// Monotonic counter of received 0x31/0x32 meter replies; lets the host count
    /// consecutive bad samples even when `meterOK` does not change.
    public private(set) var meterSampleCount = 0
    /// Raw telemetry / unexpected packets, for diagnostics.
    public private(set) var lastTelemetry: Data?

    public var autoReconnect: Bool = false
    public var onUpdate: (() -> Void)?
    public var onTelemetry: ((Data) -> Void)?

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var txChar: CBCharacteristic?
    private var rxChar: CBCharacteristic?
    private var pending: [Data] = []
    private var wantRunning = false
    private var handshakeRetries = 0

    private var scanTimer: DispatchWorkItem?
    private var connectTimer: DispatchWorkItem?
    private var handshakeTimer: DispatchWorkItem?
    private var reconnectWork: DispatchWorkItem?

    public override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: nil,
                                   options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    deinit {
        scanTimer?.cancel(); connectTimer?.cancel(); handshakeTimer?.cancel(); reconnectWork?.cancel()
    }

    // MARK: Lifecycle

    public func start() {
        wantRunning = true
        switch central.state {
        case .poweredOn:
            beginScan()
        case .poweredOff:
            state = .bluetoothOff
        case .unauthorized:
            state = .unauthorized
        case .unsupported:
            state = .failed(L("Bluetooth LE unsupported"))
        default:
            state = .scanning
        }
    }

    public func disconnect() {
        wantRunning = false
        cancelTimers()
        central.stopScan()
        if let p = peripheral {
            p.delegate = nil
            central.cancelPeripheralConnection(p)
        }
        peripheral = nil
        txChar = nil
        rxChar = nil
        pending.removeAll()
        firmware = nil
        meterOK = nil
        meterRaw = nil
        meterSampleCount = 0
        deviceName = nil
        state = .idle
    }

    // MARK: Commands (queued until handshake completes)

    /// Pump command 0x1C. Frame layout (verified against Windows BLE captures:
    /// 45% = `FE 1C 01 07 2D`, 60% = `FE 1C 01 07 3C`, Max = `FE 1C 01 02 00`):
    /// `[FE, 1C, on, voltageCode, duty, 0, 0, EF]`.
    @discardableResult
    public func setPump(on: Bool, duty: Int, voltage: CoolerPumpVoltage) -> Bool {
        let d = UInt8(min(100, max(0, duty)))
        return send(frame(0x1C, on ? 1 : 0, on ? UInt8(voltage.rawValue) : 0, on ? d : 0))
    }

    @discardableResult
    public func setFan(on: Bool, duty: Int) -> Bool {
        let d = UInt8(min(100, max(0, duty)))
        return send(frame(0x1B, on ? 1 : 0, on ? d : 0))
    }

    @discardableResult
    public func setHeadLED(on: Bool, color: LEDColor, mode: CoolerLEDMode) -> Bool {
        send(frame(0x1E, on ? 1 : 0, color.r, color.g, color.b, mode.rawValue))
    }

    /// Fan LED (0x33). `mode` is byte[6]: 0...3 = static/breath/colorful/colorful-breath,
    /// 4 = rotating spot / fan spin, 5 = fan rainbow (LCT22002).
    @discardableResult
    public func setFanLED(on: Bool, color: LEDColor, mode: UInt8) -> Bool {
        send(frame(0x33, on ? 1 : 0, color.r, color.g, color.b, mode))
    }

    /// Windows-compatible pump gear. `.auto` is resolved on the host from temperature.
    @discardableResult
    public func setPumpProfile(_ profile: CoolerPumpProfile) -> Bool {
        switch profile {
        case .auto:     return true
        case .custom:   return false   // use setPump(on:duty:voltage:)
        case .off:      return send(frame(0x1C, 0, 0, 0, 0, 0))
        case .cruise:   return send(frame(0x1C, 1, 7, 45, 0, 0))   // 7 V / 45%
        case .balanced: return send(frame(0x1C, 1, 7, 60, 0, 0))   // 7 V / 60%
        case .turbo:    return send(frame(0x1C, 1, 2, 0, 0, 0))    // native max gear
        }
    }

    /// Fan gear: profile 0...3 = 30 / 40 / 60 / 90 % (strategy tiers);
    /// profile 4 = 100 %, reserved for Smart Control at >= 85 °C.
    @discardableResult
    public func setFanProfile(_ profile: Int) -> Bool {
        let duty: Int
        switch profile {
        case 0: duty = 30
        case 1: duty = 40
        case 2: duty = 60
        case 3: duty = 90
        case 4: duty = 100
        default: return false
        }
        return send(frame(0x1B, 1, UInt8(duty), 0, 0, 0))
    }

    /// Apply one of the Windows control-center liquid-cooling light presets.
    /// Every preset owns both the tank head LED (0x1E) and the fan LED (0x33), so
    /// switching between tank modes and fan-only modes never leaves a stale channel lit.
    @discardableResult
    public func applyLightProfile(_ profile: CoolerLightProfile, color: LEDColor) -> Bool {
        let black = LEDColor(r: 0, g: 0, b: 0)
        let cyan = LEDColor.cyan
        let headOn: Bool
        let headColor: LEDColor
        let headMode: CoolerLEDMode
        let fanOn: Bool
        let fanMode: UInt8
        switch profile {
        case .cyanStatic:
            headOn = true; headColor = cyan; headMode = .staticColor
            fanOn = false; fanMode = 0
        case .cyanBreath:
            headOn = true; headColor = cyan; headMode = .breathe
            fanOn = false; fanMode = 0
        case .colorful:
            headOn = true; headColor = black; headMode = .colorful
            fanOn = false; fanMode = 0
        case .colorfulBreath:
            headOn = true; headColor = black; headMode = .breatheColor
            fanOn = false; fanMode = 0
        case .customStatic:
            headOn = true; headColor = color; headMode = .staticColor
            fanOn = false; fanMode = 0
        case .customBreath:
            headOn = true; headColor = color; headMode = .breathe
            fanOn = false; fanMode = 0
        case .rotateSpot:
            headOn = true; headColor = black; headMode = .rotateSpot
            fanOn = true; fanMode = 4
        case .fanRotate:
            headOn = false; headColor = black; headMode = .staticColor
            fanOn = true; fanMode = 4
        case .fanRainbow:
            headOn = false; headColor = black; headMode = .staticColor
            fanOn = true; fanMode = 5
        case .off:
            headOn = false; headColor = black; headMode = .staticColor
            fanOn = false; fanMode = 0
        }
        let head = setHeadLED(on: headOn, color: headColor, mode: headMode)
        let fan = setFanLED(on: fanOn, color: black, mode: fanMode)
        return head && fan
    }

    @discardableResult
    public func setSystem(on: Bool) -> Bool {
        send(frame(0x1A, on ? 1 : 0))
    }

    @discardableResult
    public func resetAll() -> Bool {
        send(frame(0x1F))
    }

    @discardableResult
    public func startPriming() -> Bool {
        send(frame(0x19, 0x01, 0x04, 0x50))
    }

    @discardableResult
    public func stopPriming() -> Bool {
        send(frame(0x19, 0x00, 0x04))
    }

    @discardableResult
    public func sleep() -> Bool {
        send(frame(0x19, 0x00, 0x01))
    }

    @discardableResult
    public func lineOff() -> Bool {
        send(frame(0x38))
    }

    @discardableResult
    public func queryMeter() -> Bool {
        send(frame(0x32))
    }

    @discardableResult
    public func requestTelemetry() -> Bool {
        send(frame(0x30))
    }

    // MARK: Frame Helpers

    private func frame(_ cmd: UInt8, _ b2: UInt8 = 0, _ b3: UInt8 = 0,
                       _ b4: UInt8 = 0, _ b5: UInt8 = 0, _ b6: UInt8 = 0) -> Data {
        Data([0xFE, cmd, b2, b3, b4, b5, b6, 0xEF])
    }

    @discardableResult
    private func send(_ data: Data) -> Bool {
        guard state == .ready, peripheral != nil, txChar != nil else {
            if pending.count < 64 { pending.append(data) }
            return false
        }
        logCoolerTx(data, tag: "TX")
        writeRaw(data)
        return true
    }

    private func writeRaw(_ data: Data) {
        guard let p = peripheral, let tx = txChar else { return }
        let type: CBCharacteristicWriteType = tx.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        p.writeValue(data, for: tx, type: type)
    }

    private func flushPending() {
        guard state == .ready else { return }
        let items = pending
        pending.removeAll()
        for d in items { writeRaw(d) }
    }

    // MARK: Timers

    private func cancelTimers() {
        scanTimer?.cancel(); scanTimer = nil
        connectTimer?.cancel(); connectTimer = nil
        handshakeTimer?.cancel(); handshakeTimer = nil
        reconnectWork?.cancel(); reconnectWork = nil
    }

    private func after(_ seconds: TimeInterval, _ work: @escaping () -> Void) -> DispatchWorkItem {
        let w = DispatchWorkItem(block: work)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: w)
        return w
    }

    private func beginScan() {
        guard wantRunning else { return }
        cancelTimers()
        if let p = peripheral {
            p.delegate = nil
            central.cancelPeripheralConnection(p)
            peripheral = nil
        }
        txChar = nil; rxChar = nil
        firmware = nil
        meterOK = nil
        meterRaw = nil
        meterSampleCount = 0
        pending.removeAll()
        handshakeRetries = 0
        state = .scanning
        central.scanForPeripherals(withServices: [Self.serviceUUID],
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        scanTimer = after(10.0) { [weak self] in
            guard let self, self.state == .scanning else { return }
            self.central.stopScan()
            self.state = .notFound
            self.scheduleReconnect()
        }
    }

    private func scheduleReconnect() {
        guard autoReconnect, wantRunning else { return }
        reconnectWork?.cancel()
        reconnectWork = after(4.0) { [weak self] in
            guard let self, self.wantRunning else { return }
            if case .scanning = self.state { return }
            switch self.state {
            case .notFound, .disconnected, .failed: self.beginScan()
            default: break
            }
        }
    }

    private func fail(_ message: String) {
        central.stopScan()
        cancelTimers()
        if let p = peripheral {
            p.delegate = nil
            central.cancelPeripheralConnection(p)
        }
        peripheral = nil; txChar = nil; rxChar = nil
        state = .failed(message)
        scheduleReconnect()
    }

    // MARK: CBCentralManagerDelegate

    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            if wantRunning { beginScan() }
        case .poweredOff:
            cancelTimers()
            state = .bluetoothOff
        case .unauthorized:
            cancelTimers()
            state = .unauthorized
        case .unsupported:
            state = .failed(L("Bluetooth LE unsupported"))
        default:
            break
        }
    }

    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                               advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard state == .scanning, self.peripheral == nil else { return }
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? ""
        let match = name.contains("CoolingSystem") || name.contains("LCT2")
        guard match else { return }
        central.stopScan()
        scanTimer?.cancel(); scanTimer = nil
        self.peripheral = peripheral
        peripheral.delegate = self
        state = .connecting
        central.connect(peripheral, options: nil)
        connectTimer = after(10.0) { [weak self] in
            guard let self, self.state == .connecting, let p = self.peripheral else { return }
            p.delegate = nil
            self.central.cancelPeripheralConnection(p)
            self.peripheral = nil
            self.fail(L("Connect timeout"))
        }
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connectTimer?.cancel(); connectTimer = nil
        deviceName = peripheral.name
        state = .handshaking
        peripheral.discoverServices([Self.serviceUUID])
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        self.peripheral = nil
        fail(L("Connect failed: %@", error?.localizedDescription ?? L("unknown")))
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        guard self.peripheral?.identifier == peripheral.identifier else { return }
        self.peripheral = nil
        txChar = nil; rxChar = nil
        firmware = nil
        meterOK = nil
        meterRaw = nil
        meterSampleCount = 0
        pending.removeAll()
        if wantRunning && autoReconnect {
            state = .disconnected
            scheduleReconnect()
        } else if state != .idle {
            state = .disconnected
        }
    }

    // MARK: CBPeripheralDelegate

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let svc = peripheral.services?.first(where: { $0.uuid == Self.serviceUUID }) else {
            fail(L("Nordic UART service not found"))
            return
        }
        peripheral.discoverCharacteristics([Self.txUUID, Self.rxUUID], for: svc)
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for c in service.characteristics ?? [] {
            if c.uuid == Self.rxUUID { rxChar = c; peripheral.setNotifyValue(true, for: c) }
            if c.uuid == Self.txUUID { txChar = c }
        }
        guard txChar != nil, rxChar != nil else {
            fail(L("Nordic UART characteristics not found"))
            return
        }
        handshakeRetries = 0
        sendHandshake()
        handshakeTimer = after(1.2) { [weak self] in self?.retryHandshake() }
    }

    private func sendHandshake() {
        guard let p = peripheral, let tx = txChar else { return }
        let type: CBCharacteristicWriteType = tx.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        p.writeValue(Data([0x73, 0x77]), for: tx, type: type)   // "sw"
    }

    private func retryHandshake() {
        guard state == .handshaking else { return }
        handshakeRetries += 1
        if handshakeRetries > 4 {
            fail(L("Handshake timeout (no firmware reply)"))
            return
        }
        sendHandshake()
        handshakeTimer = after(1.2) { [weak self] in self?.retryHandshake() }
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        if characteristic.uuid == Self.rxUUID, characteristic.isNotifying, state == .handshaking, firmware == nil {
            // Ensure "sw" goes out once notifications are live.
            sendHandshake()
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == Self.rxUUID, let d = characteristic.value, !d.isEmpty else { return }
        if d[0] == 0xFE {
            if d.count >= 4, d[1] == 0x31 || d[1] == 0x32 {
                meterRaw = d[3]
                let ok = (d[3] == 2)
                if meterOK != ok {
                    coolerLog.notice("flow meter raw=\(d[3], privacy: .public) ok=\(ok, privacy: .public)")
                }
                meterOK = ok
                meterSampleCount &+= 1
                onUpdate?()
            } else {
                lastTelemetry = d
                onTelemetry?(d)
            }
            return
        }
        // Firmware version string (UTF-8, no framing)
        let s = (String(data: d, encoding: .utf8) ?? "")
            .replacingOccurrences(of: "\0", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return }
        firmware = s
        coolerLog.notice("handshake ok: firmware \(s, privacy: .public), device \(self.deviceName ?? "?", privacy: .public)")
        handshakeTimer?.cancel(); handshakeTimer = nil
        state = .ready
        flushPending()
        // Ask for meter state once right after handshake.
        writeRaw(frame(0x32))
    }
}

// MARK: - Scan-only helper (mrctl cooler scan)

public final class CoolerScanner: NSObject, CBCentralManagerDelegate {
    public var onDevice: ((String, Int, Bool) -> Void)?
    public private(set) var bluetoothOff = false
    private var central: CBCentralManager!
    private var seen = Set<UUID>()
    private var wantScan = false

    public override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: nil,
                                   options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    public func start() {
        wantScan = true
        if central.state == .poweredOn { scan() }
        else if central.state == .poweredOff { bluetoothOff = true }
    }

    public func stop() {
        wantScan = false
        central.stopScan()
    }

    private func scan() {
        central.scanForPeripherals(withServices: nil, options: nil)
    }

    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn: if wantScan { scan() }
        case .poweredOff: bluetoothOff = true
        default: break
        }
    }

    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                               advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard !seen.contains(peripheral.identifier) else { return }
        seen.insert(peripheral.identifier)
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? ""
        let connectable = advertisementData[CBAdvertisementDataIsConnectable] as? Bool ?? false
        onDevice?(name, RSSI.intValue, connectable)
    }
}
