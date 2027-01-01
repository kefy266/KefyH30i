import Foundation
import IOBluetooth

struct SDPAttributeLine: Identifiable {
    let id = UUID()
    let key: String
    let value: String
}

struct SDPRecordSummary: Identifiable {
    let id = UUID()
    let name: String
    let attributes: [SDPAttributeLine]
}

final class BluetoothInspector {
    static func findH30i() -> IOBluetoothDevice? {
        (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice])?.first {
            let n = ($0.name ?? "").lowercased()
            return n.contains("h30i") || n.contains("soundcore")
        }
    }

    static func inspect() -> String {
        var lines: [String] = []
        guard let device = findH30i() else {
            return "Eşleşmiş cihazlar arasında soundcore H30i bulunamadı."
        }
        lines.append("Ad: \(device.name ?? "-")")
        lines.append("Adres: \(device.addressString ?? "-")")
        lines.append("Bağlı: \(device.isConnected() ? "Evet" : "Hayır")")
        lines.append("RSSI: \(device.rawRSSI())")
        lines.append("Sınıf: 0x\(String(format: "%06x", device.classOfDevice))")
        lines.append("")

        if let services = device.services, !services.isEmpty {
            lines.append("SDP Servis Kayıtları (\(services.count)):")
            for (idx, item) in services.enumerated() {
                guard let rec = item as? IOBluetoothSDPServiceRecord else { continue }
                lines.append("  [\(idx + 1)] \(rec.getServiceName() ?? "Adsız")")
                for attrID in [0x0000, 0x0001, 0x0002, 0x0003, 0x0004, 0x0005, 0x0006, 0x0007, 0x0008, 0x0009, 0x000A] {
                    if let el = rec.getAttributeDataElement(UInt16(attrID)) {
                        lines.append("      0x\(String(format: "%04x", attrID)): \(describe(el))")
                    }
                }
            }
        } else {
            lines.append("SDP servis kaydı okunamadı (cihaz bağlı değilse macOS SDP bilgisi döndürmeyebilir).")
        }

        return lines.joined(separator: "\n")
    }

    private static func describe(_ el: IOBluetoothSDPDataElement) -> String {
        let type = el.getTypeDescriptor()
        switch type {
        case 0: // nil
            return "nil"
        case 1, 2: // unsigned / signed int
            return "\(el.getNumberValue()?.stringValue ?? "?")"
        case 3: // UUID
            if let uuid = el.getUUIDValue() {
                let data = uuid as Data
                return "UUID(\(data.map { String(format: "%02x", $0) }.joined()))"
            }
            return "UUID(?)"
        case 4, 8: // text string / URL
            return "\"\(el.getStringValue() ?? "")\""
        case 5: // boolean
            return el.getNumberValue()?.boolValue == true ? "true" : "false"
        case 6, 7: // sequence / alternative
            let arr = el.getArrayValue() as? [IOBluetoothSDPDataElement] ?? []
            return "[\(arr.map(describe).joined(separator: ", "))]"
        case 9: // data
            return "\(String(describing: el.getValue()))"
        default:
            if let data = el.getDataValue() {
                return "data(\(data.map { String(format: "%02x", $0) }.joined()))"
            }
            return "type=\(type) value=\(String(describing: el.getValue() as Any))"
        }
    }
}
