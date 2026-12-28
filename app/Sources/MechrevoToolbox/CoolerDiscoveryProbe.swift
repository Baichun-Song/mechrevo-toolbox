import Foundation
import AppKit
import CoreBluetooth

/// One-shot BLE diagnostic triggered by `MechrevoToolbox --scan-all`.
/// Logs every nearby advertisement (name, RSSI, service UUIDs) for 8 seconds
/// without the app's normal CoolingSystem filter, then terminates.
/// Normal launches never instantiate this class.
final class CoolerDiscoveryProbe: NSObject, CBCentralManagerDelegate {
    private var central: CBCentralManager!
    private var seen = Set<UUID>()
    private let logURL: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/MechrevoToolbox", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("cooler-scan-all.log")
    }()

    func run(seconds: TimeInterval = 8) {
        write("=== scan start \(Date()) ===")
        central = CBCentralManager(delegate: self, queue: .main,
                                   options: [CBCentralManagerOptionShowPowerAlertKey: false])
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self else { return }
            self.central.stopScan()
            self.write("=== scan end (devices: \(self.seen.count)) ===")
            NSApp.terminate(nil)
        }
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        write("central.state = \(central.state.rawValue)")
        if central.state == .poweredOn {
            central.scanForPeripherals(withServices: nil, options: nil)
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard seen.insert(peripheral.identifier).inserted else { return }
        let name = peripheral.name
            ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String)
            ?? "(unnamed)"
        let services = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?
            .map(\.uuidString).joined(separator: ",") ?? "—"
        let connectable = advertisementData[CBAdvertisementDataIsConnectable] as? Bool ?? false
        write("name=\(name) rssi=\(RSSI) connectable=\(connectable) services=[\(services)]")
    }

    private func write(_ line: String) {
        let text = line + "\n"
        if let fh = try? FileHandle(forWritingTo: logURL) {
            defer { try? fh.close() }
            fh.seekToEndOfFile()
            fh.write(Data(text.utf8))
        } else {
            try? text.write(to: logURL, atomically: true, encoding: .utf8)
        }
    }
}
