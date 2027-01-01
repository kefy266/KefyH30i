import Foundation
import IOBluetooth

// MARK: - Wire framing (Soundcore / Jieli RFCOMM)

enum SCCommand {
    static let state: (UInt8, UInt8)         = (0x01, 0x01)
    static let batteryLevel: (UInt8, UInt8)  = (0x01, 0x03)
    static let batteryCharging: (UInt8, UInt8) = (0x01, 0x04)
    static let info: (UInt8, UInt8)          = (0x01, 0x05)
    static let setEQApplied: (UInt8, UInt8)  = (0x02, 0x83)
    static let setEQ: (UInt8, UInt8)         = (0x02, 0x81)
    static let soundModes: (UInt8, UInt8)    = (0x06, 0x01)
    static let setSoundModes: (UInt8, UInt8) = (0x06, 0x81)
    static let lowBatteryPrompt: (UInt8, UInt8) = (0x10, 0x82)
    static let dualConnection: (UInt8, UInt8)   = (0x0B, 0x84)
    static let multiPointState: (UInt8, UInt8)  = (0x0B, 0x01)
}

struct SCFrame {
    let group: UInt8
    let command: UInt8
    let body: [UInt8]

    var key: (UInt8, UInt8) { (group, command) }
    var hex: String { ([group, command] + body).map { String(format: "%02x", $0) }.joined(separator: " ") }
}

func scChecksum(_ bytes: [UInt8]) -> UInt8 {
    bytes.reduce(UInt8(0)) { $0 &+ $1 }
}

func scEncode(group: UInt8, command: UInt8, body: [UInt8] = []) -> [UInt8] {
    var out: [UInt8] = [0x08, 0xEE, 0x00, 0x00, 0x00, group, command]
    let len = UInt16(10 + body.count)
    out.append(UInt8(len & 0xFF))
    out.append(UInt8(len >> 8))
    out.append(contentsOf: body)
    out.append(scChecksum(out))
    return out
}

final class SCFrameParser {
    private static let inboundHeader: [UInt8] = [0x09, 0xFF, 0x00, 0x00, 0x01]
    private var buffer: [UInt8] = []

    func push(_ data: [UInt8]) -> [SCFrame] {
        buffer.append(contentsOf: data)
        var result: [SCFrame] = []
        while true {
            if let start = buffer.firstIndex(where: { $0 == 0x09 }),
               start + 5 <= buffer.count,
               Array(buffer[start..<(start + 5)]) == Self.inboundHeader {
                if start > 0 { buffer.removeFirst(start) }
            } else if buffer.count >= 5 {
                buffer.removeAll(keepingCapacity: true)
                return result
            } else {
                return result
            }
            if buffer.count < 9 { return result }
            let len = Int(buffer[7]) | (Int(buffer[8]) << 8)
            guard (10...1024).contains(len) else {
                buffer.removeFirst()
                continue
            }
            if buffer.count < len { return result }
            let frameBytes = Array(buffer[..<len])
            guard scChecksum(Array(frameBytes[..<(len - 1)])) == frameBytes[len - 1] else {
                buffer.removeFirst()
                continue
            }
            result.append(SCFrame(group: frameBytes[5], command: frameBytes[6],
                                  body: Array(frameBytes[9..<(len - 1)])))
            buffer.removeFirst(len)
        }
    }
}

// MARK: - RFCOMM link

final class SoundcoreLink: NSObject, IOBluetoothRFCOMMChannelDelegate {
    private let device: IOBluetoothDevice
    private let channelID: BluetoothRFCOMMChannelID
    private var channel: IOBluetoothRFCOMMChannel?
    private let parser = SCFrameParser()
    private var onFrame: ((SCFrame) -> Void)?
    private var onDisconnect: (() -> Void)?
    private var openCompletion: ((Bool, IOReturn) -> Void)?

    init(device: IOBluetoothDevice, channelID: BluetoothRFCOMMChannelID,
         onFrame: ((SCFrame) -> Void)? = nil, onDisconnect: (() -> Void)? = nil) {
        self.device = device
        self.channelID = channelID
        self.onFrame = onFrame
        self.onDisconnect = onDisconnect
        super.init()
    }

    var isOpen: Bool { channel?.isOpen() == true }
    var mtu: Int { max(32, Int(channel?.getMTU() ?? 0)) }

    /// Asynchronously opens the vendor RFCOMM channel. Completion fires on the main queue.
    func open(completion: @escaping (Bool, IOReturn) -> Void) {
        guard device.isConnected() else {
            completion(false, kIOReturnNotOpen)
            return
        }
        openCompletion = completion
        var ch: IOBluetoothRFCOMMChannel?
        let result = device.openRFCOMMChannelAsync(&ch, withChannelID: channelID, delegate: self)
        channel = ch
        if result != kIOReturnSuccess {
            let c = openCompletion
            openCompletion = nil
            c?(false, result)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let self, let c = self.openCompletion else { return }
            self.openCompletion = nil
            c(false, kIOReturnTimeout)
        }
    }

    func close() {
        channel?.setDelegate(nil)
        channel?.close()
        channel = nil
    }

    func send(group: UInt8, command: UInt8, body: [UInt8] = []) -> Bool {
        guard let channel, channel.isOpen() else { return false }
        let bytes = scEncode(group: group, command: command, body: body)
        for chunk in bytes.chunks(mtu) {
            var mutable = Array(chunk)
            let count = mutable.count
            let result = mutable.withUnsafeMutableBytes { raw -> IOReturn in
                channel.writeAsync(raw.baseAddress!, length: UInt16(count), refcon: nil)
            }
            if result != kIOReturnSuccess { return false }
        }
        return true
    }

    nonisolated func rfcommChannelOpenComplete(_ rfcommChannel: IOBluetoothRFCOMMChannel!, status error: IOReturn) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let c = self.openCompletion
            self.openCompletion = nil
            c?(error == kIOReturnSuccess && rfcommChannel.isOpen(), error)
        }
    }

    nonisolated func rfcommChannelData(_ rfcommChannel: IOBluetoothRFCOMMChannel!, data dataPointer: UnsafeMutableRawPointer!, length dataLength: Int) {
        let bytes = Array(UnsafeRawBufferPointer(start: dataPointer, count: dataLength))
        DispatchQueue.main.async { [weak self] in
            for frame in self?.parser.push(bytes) ?? [] {
                self?.onFrame?(frame)
            }
        }
    }

    nonisolated func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let c = self.openCompletion
            self.openCompletion = nil
            c?(false, kIOReturnNotOpen)
            self.onDisconnect?()
        }
    }
}

private extension Array {
    func chunks(_ size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}

// MARK: - H30i Equalizer (official app capture, A3012 / firmware 01.24)

/// 9 adjustable bands, gains in tenths of a dB (-60 ... +60, 0x78 = 0 dB on the wire).
struct H30iEQ: Equatable {
    static let bandCount = 9
    static let frequencies = ["100", "200", "400", "800", "1.6k", "3.2k", "6.4k", "12.8k", "16k"]
    static let minGain: Int = -60
    static let maxGain: Int = 60
    static let zero: UInt8 = 0x78

    var presetID: UInt16
    var gains: [Int] // 9 values, tenths of dB

    init(presetID: UInt16, gains: [Int]) {
        self.presetID = presetID
        self.gains = Array(gains.prefix(Self.bandCount)) + Array(repeating: 0, count: max(0, Self.bandCount - gains.count))
    }

    static func from(bytes: [UInt8]) -> H30iEQ? {
        guard bytes.count == 22 else { return nil }
        let id = UInt16(bytes[0]) | (UInt16(bytes[1]) << 8)
        let gains = bytes[2..<11].map { Int($0) - 120 }
        return H30iEQ(presetID: id, gains: gains)
    }

    /// `[preset:2][displayed:10][applied:10]` exactly as sent by the official Soundcore app.
    var wireBody: [UInt8] {
        let display: [UInt8] = gains.map { UInt8(max(0, min(240, $0 + 120))) } + [UInt8(0)]
        // The device keeps a lightly damped copy as the applied curve.
        let appliedCurve: [UInt8] = gains.enumerated().map { i, g in
            let prev = i > 0 ? gains[i - 1] : g
            let next = i < gains.count - 1 ? gains[i + 1] : g
            let smoothed = (prev + 2 * g + next) / 4
            return UInt8(max(0, min(240, smoothed + 120)))
        } + [UInt8(0)]
        return [UInt8(presetID & 0xFF), UInt8(presetID >> 8)] + display + appliedCurve
    }
}

struct EQPreset: Identifiable, Hashable {
    let id: UInt16
    let name: String
    let gains: [Int]
    var eq: H30iEQ { H30iEQ(presetID: id, gains: gains) }
}

enum EQPresets {
    static let customID: UInt16 = 0xFEFE
    static let bassUpID: UInt16 = 0x7E7E

    static let list: [EQPreset] = [
        EQPreset(id: 0x0000, name: "Soundcore Signature", gains: [0, 0, 0, 0, 0, 0, 0, 0, 0]),
        EQPreset(id: 0x7E7E, name: "BassUp",               gains: [40, 30, 10, 0, 0, 0, 0, 0, 0]),
        EQPreset(id: 0x0001, name: "Akustik",              gains: [40, 10, 20, 20, 40, 40, 40, 20, 0]),
        EQPreset(id: 0x0003, name: "Bas Azaltma",          gains: [-40, -30, -10, 0, 0, 0, 0, 0, 0]),
        EQPreset(id: 0x0004, name: "Klasik",               gains: [30, 30, -20, -20, 0, 20, 30, 40, 0]),
        EQPreset(id: 0x0005, name: "Podcast",              gains: [-30, 20, 40, 40, 30, 20, 0, -20, 0]),
        EQPreset(id: 0x0006, name: "Dans",                 gains: [20, -30, -10, 10, 20, 20, 10, -30, 0]),
        EQPreset(id: 0x0007, name: "Derin",                gains: [20, 10, 30, 30, 20, -20, -40, -50, 0]),
        EQPreset(id: 0x0008, name: "Elektronik",           gains: [30, 20, -20, 20, 10, 20, 30, 30, 0]),
        EQPreset(id: 0x0009, name: "Düz",                  gains: [-20, -20, -10, 0, 0, 0, -20, -20, 0]),
        EQPreset(id: 0x000A, name: "Hip-Hop",              gains: [20, 30, -10, -10, 20, -10, 20, 30, 0]),
        EQPreset(id: 0x000B, name: "Caz",                  gains: [20, 20, -20, -20, 0, 20, 30, 40, 0]),
        EQPreset(id: 0x000C, name: "Latin",                gains: [0, 0, -20, -20, -20, 0, 30, 50, 0]),
        EQPreset(id: 0x000D, name: "Lounge",               gains: [-10, 20, 40, 30, 0, -20, 20, 10, 0]),
        EQPreset(id: 0x000E, name: "Piyano",               gains: [0, 30, 30, 20, 40, 50, 30, 40, 0]),
        EQPreset(id: 0x000F, name: "Pop",                  gains: [-10, 10, 30, 30, 10, -10, -20, -30, 0]),
        EQPreset(id: 0x0010, name: "R&B",                  gains: [60, 20, -20, -20, 20, 30, 30, 40, 0]),
        EQPreset(id: 0x0011, name: "Rock",                 gains: [30, 20, -10, -10, 10, 30, 40, 50, 0]),
        EQPreset(id: 0x0012, name: "Küçük Hoparlör",       gains: [40, 30, 10, 0, -20, -30, -40, -40, 0]),
        EQPreset(id: 0x0013, name: "Konuşma",              gains: [-30, -20, 10, 20, 20, 10, 0, -30, 0]),
        EQPreset(id: 0x0014, name: "Tiz Artırma",          gains: [-20, -20, -20, -10, 10, 20, 20, 40, 0]),
        EQPreset(id: 0x0015, name: "Tiz Azaltma",          gains: [0, 0, 0, -20, -30, -40, -40, -60, 0]),
    ]

    static func preset(for id: UInt16) -> EQPreset? { list.first { $0.id == id } }
}

// MARK: - Controller

@MainActor
final class SoundcoreController: ObservableObject {
    @Published private(set) var linkState: String = "Bekleniyor"
    @Published private(set) var channelAvailable: Bool = false
    @Published private(set) var lastCommand: String = "-"
    @Published var eq: H30iEQ = EQPresets.list[0].eq
    @Published var bassUp: Bool = false
    @Published var lowBatteryPrompt: Bool = true
    @Published var dualConnection: Bool = false

    private var link: SoundcoreLink?
    private var logHandler: ((String) -> Void)?

    func connect(log: ((String) -> Void)? = nil) {
        self.logHandler = log
        link?.close()
        link = nil
        guard let dev = BluetoothInspector.findH30i() else {
            linkState = "Kulaklık bulunamadı"
            channelAvailable = false
            log?("H30i eşleşmiş cihaz listesinde yok")
            return
        }
        guard dev.isConnected() else {
            linkState = "Kulaklık bağlı değil"
            channelAvailable = false
            return
        }
        linkState = "Kontrol kanalı açılıyor..."
        // macOS's IOBluetooth shim requires this app's own session to have an ACL link
        // handle before RFCOMM can be opened; a system-wide connection is not enough.
        let connResult = dev.openConnection()
        log?("ACL openConnection=\(connResult)")
        attemptOpen(dev, attempt: 1, maxAttempts: 3, log: log)
    }

    private func attemptOpen(_ dev: IOBluetoothDevice, attempt: Int, maxAttempts: Int,
                             log: ((String) -> Void)?) {
        let newLink = SoundcoreLink(device: dev, channelID: 10, onFrame: { [weak self] frame in
            self?.handle(frame)
        }, onDisconnect: { [weak self] in
            self?.channelAvailable = false
            self?.linkState = "Kontrol kanalı kapandı"
        })
        link = newLink
        newLink.open { [weak self] ok, status in
            guard let self else { return }
            if ok {
                self.channelAvailable = true
                self.linkState = "Kontrol kanalı hazır (RFCOMM 10)"
                log?("RFCOMM 10 açıldı")
                _ = newLink.send(group: SCCommand.state.0, command: SCCommand.state.1)
            } else {
                newLink.close()
                let code = String(format: "0x%08x", UInt32(bitPattern: status))
                if attempt < maxAttempts {
                    log?("RFCOMM 10 deneme \(attempt) başarısız (\(code)), yeniden deneniyor...")
                    _ = dev.openConnection()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                        self?.attemptOpen(dev, attempt: attempt + 1, maxAttempts: maxAttempts, log: log)
                    }
                } else {
                    self.channelAvailable = false
                    self.linkState = "Kontrol kanalı açılamadı (\(code))"
                    log?("RFCOMM 10 açma hatası \(code)")
                }
            }
        }
    }

    func disconnect() {
        link?.close()
        link = nil
        channelAvailable = false
        linkState = "Bağlı değil"
    }

    func applyEQ(_ eq: H30iEQ) {
        self.eq = eq
        bassUp = (eq.presetID == EQPresets.bassUpID)
        let body = eq.wireBody
        lastCommand = "02 83 " + body.map { String(format: "%02x", $0) }.joined(separator: " ")
        logHandler?("EQ -> \(lastCommand)")
        guard channelAvailable, let link else {
            linkState = "EQ önizlendi (kulaklığa gönderilemedi: kontrol kanalı kapalı)"
            return
        }
        if link.send(group: SCCommand.setEQApplied.0, command: SCCommand.setEQApplied.1, body: body) {
            linkState = "EQ gönderildi · \(EQPresets.preset(for: eq.presetID)?.name ?? "Özel")"
        } else {
            linkState = "EQ gönderilemedi (RFCOMM yazma hatası)"
        }
    }

    func selectPreset(_ preset: EQPreset) {
        applyEQ(preset.eq)
    }

    func setCustomGain(_ gain: Int, at index: Int) {
        var gains = eq.gains
        gains[index] = max(H30iEQ.minGain, min(H30iEQ.maxGain, gain))
        applyEQ(H30iEQ(presetID: EQPresets.customID, gains: gains))
    }

    func toggleBassUp() {
        if bassUp {
            selectPreset(EQPresets.list[0])
        } else {
            selectPreset(EQPresets.preset(for: EQPresets.bassUpID)!)
        }
    }

    func setLowBatteryPrompt(_ enabled: Bool) {
        lowBatteryPrompt = enabled
        send(group: SCCommand.lowBatteryPrompt.0, command: SCCommand.lowBatteryPrompt.1, body: [enabled ? 1 : 0],
             label: "Düşük pil uyarısı")
    }

    func setDualConnection(_ enabled: Bool) {
        dualConnection = enabled
        send(group: SCCommand.dualConnection.0, command: SCCommand.dualConnection.1, body: [enabled ? 1 : 0],
             label: "Çift cihaz bağlantısı")
    }

    private func send(group: UInt8, command: UInt8, body: [UInt8], label: String) {
        lastCommand = String(format: "%02x %02x", group, command) + " " + body.map { String(format: "%02x", $0) }.joined(separator: " ")
        guard channelAvailable, let link else {
            linkState = "\(label) ayarlandı (kulaklığa gönderilemedi)"
            return
        }
        if link.send(group: group, command: command, body: body) {
            linkState = "\(label) gönderildi"
        } else {
            linkState = "\(label) gönderilemedi"
        }
    }

    private func handle(_ frame: SCFrame) {
        lastCommand = "RX " + frame.hex
        if frame.group == SCCommand.state.0 && frame.command == SCCommand.state.1,
           let parsed = H30iEQ.from(bytes: frame.body) {
            eq = parsed
            bassUp = (parsed.presetID == EQPresets.bassUpID)
        }
    }
}
