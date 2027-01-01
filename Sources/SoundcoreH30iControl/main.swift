import AppKit
import SwiftUI
import IOBluetooth
import CoreAudio
import CoreGraphics

struct DeviceInfo {
    var name: String = "soundcore H30i"
    var address: String = "-"
    var connected: Bool = false
    var battery: Int? = nil
    var firmware: String = "-"
    var rssi: Int? = nil
    var minorType: String = "-"
    var services: String = "-"
    var audioInput: String = "-"
    var audioOutput: String = "-"
}

func shell(_ args: [String]) -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    p.arguments = args
    let out = Pipe()
    let err = Pipe()
    p.standardOutput = out
    p.standardError = err
    do { try p.run() } catch { return "" }
    p.waitUntilExit()
    let data = out.fileHandleForReading.readDataToEndOfFile()
    return String(data: data, encoding: .utf8) ?? ""
}

func readDeviceInfo() -> DeviceInfo {
    var info = DeviceInfo()

    // pmset for battery
    let pm = shell(["pmset", "-g", "accps"])
    for line in pm.split(separator: "\n") {
        let s = String(line)
        if s.lowercased().contains("soundcore h30i") || s.lowercased().contains("h30i") {
            info.name = s.trimmingCharacters(in: .whitespaces)
                .components(separatedBy: " (id=").first ?? "soundcore H30i"
            if let range = s.range(of: #"(\d+)%"#, options: .regularExpression) {
                let num = s[range].dropLast()
                info.battery = Int(num)
            }
            info.connected = true
        }
    }

    // system_profiler for bluetooth details
    let sp = shell(["system_profiler", "SPBluetoothDataType", "-json"])
    if let data = sp.data(using: .utf8),
       let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
       let arr = json["SPBluetoothDataType"] as? [[String: Any]],
       let root = arr.first {
        // connected
        if let connected = root["device_connected"] as? [[String: Any]] {
            for item in connected {
                for (k, v) in item {
                    if k.lowercased().contains("h30i") || k.lowercased().contains("soundcore") {
                        info.name = k
                        info.connected = true
                        if let d = v as? [String: Any] {
                            info.address = d["device_address"] as? String ?? info.address
                            info.firmware = d["device_firmwareVersion"] as? String ?? info.firmware
                            if let rssi = d["device_rssi"] as? String { info.rssi = Int(rssi) }
                            else if let rssi = d["device_rssi"] as? Int { info.rssi = rssi }
                            info.minorType = d["device_minorType"] as? String ?? info.minorType
                            info.services = d["device_services"] as? String ?? info.services
                        }
                    }
                }
            }
        }
        // not connected
        if !info.connected, let notc = root["device_not_connected"] as? [[String: Any]] {
            for item in notc {
                for (k, v) in item {
                    if k.lowercased().contains("h30i") || k.lowercased().contains("soundcore") {
                        info.name = k
                        info.connected = false
                        if let d = v as? [String: Any] {
                            info.address = d["device_address"] as? String ?? info.address
                            info.firmware = d["device_firmwareVersion"] as? String ?? info.firmware
                            if let rssi = d["device_rssi"] as? String { info.rssi = Int(rssi) }
                            else if let rssi = d["device_rssi"] as? Int { info.rssi = rssi }
                            info.minorType = d["device_minorType"] as? String ?? info.minorType
                            info.services = d["device_services"] as? String ?? info.services
                        }
                    }
                }
            }
        }
    }

    // audio
    let audio = shell(["system_profiler", "SPAudioDataType"])
    var currentName: String? = nil
    var blocks: [(String, String)] = []
    var currentBlock = ""
    for line in audio.split(separator: "\n", omittingEmptySubsequences: false) {
        let s = String(line)
        if s.hasPrefix("        ") && s.trimmingCharacters(in: .whitespaces).hasSuffix(":") && !s.contains(": ") {
            if let n = currentName { blocks.append((n, currentBlock)) }
            currentName = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ":", with: "")
            currentBlock = ""
        } else {
            currentBlock += s + "\n"
        }
    }
    if let n = currentName { blocks.append((n, currentBlock)) }
    for (name, block) in blocks {
        if name.lowercased().contains("h30i") || name.lowercased().contains("soundcore") {
            let isInput = block.contains("Input Channels")
            let isOutput = block.contains("Output Channels")
            let defOut = block.contains("Default Output Device: Yes")
            let defIn = block.contains("Default Input Device: Yes")
            if isOutput { info.audioOutput = defOut ? "Varsayılan çıkış" : "Çıkış (varsayılan değil)" }
            if isInput { info.audioInput = defIn ? "Varsayılan giriş" : "Giriş (varsayılan değil)" }
        }
    }

    // also try to get IOBluetooth connection state if possible
    if let devices = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] {
        for d in devices {
            let name = d.name ?? ""
            if name.lowercased().contains("h30i") || name.lowercased().contains("soundcore") {
                info.connected = d.isConnected()
                if info.address == "-" { info.address = d.addressString ?? "-" }
            }
        }
    }

    return info
}

final class AppModel: ObservableObject {
    @Published var info: DeviceInfo = readDeviceInfo()
    @Published var status: String = "Hazır"
    @Published var isBusy: Bool = false
    @Published var audioDevices: [AudioDeviceEntry] = AudioController.shared.devices()
    @Published var selectedOutputID: AudioDeviceID = AudioController.shared.defaultOutputID() ?? 0
    @Published var volume: Float = 0
    @Published var inspectionText: String = ""
    @Published var showInspection: Bool = false
    private var timer: Timer?

    private var h30iOutput: AudioDeviceEntry? {
        audioDevices.first { ($0.name.lowercased().contains("h30i") || $0.name.lowercased().contains("soundcore")) && $0.isOutput }
    }
    private var h30iInput: AudioDeviceEntry? {
        audioDevices.first { ($0.name.lowercased().contains("h30i") || $0.name.lowercased().contains("soundcore")) && $0.isInput }
    }

    func start() {
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            self?.refresh(silent: true)
        }
    }

    func refresh(silent: Bool = false) {
        let newInfo = readDeviceInfo()
        let devices = AudioController.shared.devices()
        let outID = AudioController.shared.defaultOutputID() ?? 0
        let vol = AudioController.shared.outputVolume(for: outID) ?? 0
        DispatchQueue.main.async {
            self.info = newInfo
            self.audioDevices = devices
            self.selectedOutputID = outID
            self.volume = vol
            if !silent { self.status = "Güncellendi: \(Self.timeString())" }
        }
    }

    static func timeString() -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f.string(from: Date())
    }

    func openBluetoothSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") {
            NSWorkspace.shared.open(url)
        }
    }

    func openSoundSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.sound") {
            NSWorkspace.shared.open(url)
        }
    }

    func toggleConnection() {
        isBusy = true
        status = info.connected ? "Bağlantı kesiliyor..." : "Bağlanıyor..."
        DispatchQueue.global(qos: .userInitiated).async {
            guard let devices = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice],
                  let target = devices.first(where: { ($0.name ?? "").lowercased().contains("h30i") || ($0.name ?? "").lowercased().contains("soundcore") }) else {
                DispatchQueue.main.async {
                    self.status = "Cihaz eşleşmiş cihazlar listesinde bulunamadı."
                    self.isBusy = false
                }
                return
            }
            let result: IOReturn
            if target.isConnected() {
                result = target.closeConnection()
            } else {
                result = target.openConnection()
            }
            Thread.sleep(forTimeInterval: 1.5)
            let newInfo = readDeviceInfo()
            DispatchQueue.main.async {
                self.info = newInfo
                if result == kIOReturnSuccess {
                    self.status = (target.isConnected() ? "Bağlandı" : "Bağlantı kesildi") + " (\(Self.timeString()))"
                } else {
                    self.status = "İşlem sonucu: \(result). Durum güncellendi."
                }
                self.isBusy = false
            }
        }
    }

    func selectH30iOutput() {
        guard let device = h30iOutput else {
            status = "H30i ses çıkış cihazı bulunamadı (kulaklık bağlı mı?)"
            return
        }
        if AudioController.shared.setDefaultOutput(device.id) {
            status = "Varsayılan çıkış: \(device.name) (\(Self.timeString()))"
            refresh(silent: true)
        } else {
            status = "Ses çıkışı değiştirilemedi."
        }
    }

    func setOutputDevice(_ id: AudioDeviceID) {
        if AudioController.shared.setDefaultOutput(id) {
            let name = audioDevices.first { $0.id == id }?.name ?? "Cihaz"
            status = "Varsayılan çıkış: \(name)"
            refresh(silent: true)
        } else {
            status = "Ses çıkışı değiştirilemedi."
        }
    }

    func setVolume(_ value: Float) {
        volume = value
        AudioController.shared.setOutputVolume(value, for: selectedOutputID)
    }

    func useAsInput() {
        guard let device = h30iInput else {
            status = "H30i mikrofon girişi bulunamadı."
            return
        }
        if AudioController.shared.setDefaultInput(device.id) {
            status = "Varsayılan mikrofon: \(device.name)"
        } else {
            status = "Mikrofon girişi değiştirilemedi."
        }
    }

    func mediaKey(_ code: CGKeyCode, label: String) {
        let src = CGEventSource(stateID: .hidSystemState)
        let down = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: true)
        let up = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: false)
        down?.flags = .maskSecondaryFn
        up?.flags = .maskSecondaryFn
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
        status = "\(label) gönderildi (\(Self.timeString()))"
    }

    func inspectSDP() {
        showInspection = true
        status = "SDP kayıtları okunuyor..."
        DispatchQueue.global(qos: .userInitiated).async {
            let text = BluetoothInspector.inspect()
            DispatchQueue.main.async {
                self.inspectionText = text
                self.status = "İnceleme tamamlandı: \(Self.timeString())"
            }
        }
    }

    func copyInfo() {
        let text = """
        Cihaz: \(info.name)
        Adres: \(info.address)
        Bağlı: \(info.connected ? "Evet" : "Hayır")
        Pil: \(info.battery.map { "\($0)%" } ?? "Bilinmiyor")
        Firmware: \(info.firmware)
        RSSI: \(info.rssi.map { "\($0) dBm" } ?? "-")
        Tür: \(info.minorType)
        Servisler: \(info.services)
        Ses Çıkışı: \(info.audioOutput)
        Ses Girişi: \(info.audioInput)
        """
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        status = "Bilgiler panoya kopyalandı."
    }
}

@main
struct SoundcoreH30iApp: App {
    @StateObject private var model = AppModel()
    @StateObject private var soundcore = SoundcoreController()

    init() {
        if CommandLine.arguments.contains("--restore-audio") {
            let devices = AudioController.shared.devices()
            if let out = devices.first(where: { $0.isOutput && $0.name.contains("H30i") }) {
                _ = AudioController.shared.setDefaultOutput(out.id)
            }
            if let inp = devices.first(where: { $0.isInput && $0.name.contains("H30i") }) {
                _ = AudioController.shared.setDefaultInput(inp.id)
            }
            exit(0)
        }

        if CommandLine.arguments.contains("--inspect") {
            var out = BluetoothInspector.inspect()
            out += "\n\n--- SES CİHAZLARI ---\n"
            for d in AudioController.shared.devices() {
                out += "\(d.name) | in=\(d.isInput) out=\(d.isOutput) | id=\(d.id)\n"
            }
            try? out.write(toFile: "/private/var/folders/dj/9tsstzs11fz7h8yxjjqzbbnw0000gn/T/opencode/h30i_inspect.txt",
                           atomically: true, encoding: .utf8)
            exit(0)
        }
    }

    var body: some Scene {
        WindowGroup("soundcore H30i") {
            ContentView(model: model, soundcore: soundcore)
                .onAppear {
                    model.start()
                    soundcore.connect { msg in model.status = msg }
                }
        }
        .windowResizability(.contentSize)
    }
}
