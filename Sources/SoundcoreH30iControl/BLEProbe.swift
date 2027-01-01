import Foundation
import CoreBluetooth

final class BLEProbe: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private var central: CBCentralManager!
    private var lines: [String] = []
    private let path = "/private/var/folders/dj/9tsstzs11fz7h8yxjjqzbbnw0000gn/T/opencode/h30i_ble.txt"
    private var done = false

    func start() {
        central = CBCentralManager(delegate: self, queue: .main)
        RunLoop.main.run()
    }

    private func log(_ s: String) {
        lines.append(s)
        try? lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        log("STATE=\(central.state.rawValue)")
        if central.state == .poweredOn {
            central.scanForPeripherals(withServices: nil,
                                       options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
            log("SCAN_START")
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
                guard let self, !self.done else { return }
                self.done = true
                self.central.stopScan()
                self.log("Bitti")
                exit(0)
            }
        } else {
            exit(0)
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String : Any], rssi RSSI: NSNumber) {
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? "?"
        let svcs = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID])?.map { $0.uuidString } ?? []
        let data = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        let dataHex = data?.map { String(format: "%02x", $0) }.joined() ?? ""
        log("NAME=\(name) RSSI=\(RSSI) SVCS=\(svcs) MFG=\(dataHex.prefix(60))")
        if name.lowercased().contains("h30i") || name.lowercased().contains("soundcore") {
            peripheral.delegate = self
            central.connect(peripheral, options: nil)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        log("CONNECTED=\(peripheral.name ?? "?")")
        peripheral.discoverServices(nil)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let services = peripheral.services else { return }
        for s in services {
            log("SERVICE=\(s.uuid.uuidString)")
            peripheral.discoverCharacteristics(nil, for: s)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for c in service.characteristics ?? [] {
            log("  CHAR=\(c.uuid.uuidString) PROPS=\(c.properties.rawValue)")
        }
    }
}
