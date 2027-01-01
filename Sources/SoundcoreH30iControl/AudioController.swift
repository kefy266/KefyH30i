import Foundation
import CoreAudio
import AudioToolbox

struct AudioDeviceEntry: Identifiable, Hashable {
    let id: AudioDeviceID
    let name: String
    var isInput: Bool
    var isOutput: Bool
}

final class AudioController {
    static let shared = AudioController()

    private init() {}

    private func property<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                             _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                             initialSize: UInt32 = 0) -> T? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(object, &address) else { return nil }
        var size = initialSize
        if size == 0 {
            if AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) != noErr { return nil }
        }
        var data = [UInt8](repeating: 0, count: Int(size))
        let status = data.withUnsafeMutableBytes { raw -> OSStatus in
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, raw.baseAddress!)
        }
        guard status == noErr else { return nil }
        return data.withUnsafeBytes { raw -> T? in
            raw.baseAddress?.load(as: T.self)
        }
    }

    private func deviceIDArrayProperty(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> [AudioDeviceID]? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(object, &address) else { return nil }
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr else { return nil }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var data = [AudioDeviceID](repeating: 0, count: count)
        let status = data.withUnsafeMutableBytes { raw -> OSStatus in
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, raw.baseAddress!)
        }
        guard status == noErr else { return nil }
        return data
    }

    private func stringProperty(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(object, &address) else { return nil }
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr else { return nil }
        var data = [UInt8](repeating: 0, count: Int(size))
        let status = data.withUnsafeMutableBytes { raw -> OSStatus in
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, raw.baseAddress!)
        }
        guard status == noErr else { return nil }
        return data.withUnsafeBytes { raw -> String? in
            guard let ptr = raw.baseAddress?.assumingMemoryBound(to: CFString.self) else { return nil }
            let cf = ptr.pointee
            let length = CFStringGetLength(cf)
            var buffer = [UniChar](repeating: 0, count: length)
            CFStringGetCharacters(cf, CFRange(location: 0, length: length), &buffer)
            return String(utf16CodeUnits: buffer, count: length)
        }
    }

    func devices() -> [AudioDeviceEntry] {
        guard let ids = deviceIDArrayProperty(AudioObjectID(kAudioObjectSystemObject),
                                              kAudioHardwarePropertyDevices) else { return [] }
        return ids.compactMap { id in
            let name = stringProperty(id, kAudioObjectPropertyName) ?? "Bilinmeyen cihaz (\(id))"
            let inAddress = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreamConfiguration,
                mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain
            )
            let outAddress = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreamConfiguration,
                mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain
            )
            let isInput = channelCount(id, address: inAddress) > 0
            let isOutput = channelCount(id, address: outAddress) > 0
            return AudioDeviceEntry(id: id, name: name, isInput: isInput, isOutput: isOutput)
        }
    }

    private func channelCount(_ id: AudioDeviceID, address: AudioObjectPropertyAddress) -> UInt32 {
        var addr = address
        guard AudioObjectHasProperty(id, &addr) else { return 0 }
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size) == noErr else { return 0 }
        var data = [UInt8](repeating: 0, count: Int(size))
        let status = data.withUnsafeMutableBytes { raw -> OSStatus in
            AudioObjectGetPropertyData(id, &addr, 0, nil, &size, raw.baseAddress!)
        }
        guard status == noErr else { return 0 }
        return data.withUnsafeMutableBytes { raw -> UInt32 in
            guard let base = raw.baseAddress else { return 0 }
            let buffers = UnsafeMutableAudioBufferListPointer(
                base.assumingMemoryBound(to: AudioBufferList.self)
            )
            return buffers.reduce(UInt32(0)) { $0 + $1.mNumberChannels }
        }
    }

    func defaultOutputID() -> AudioDeviceID? {
        property(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice)
    }

    func defaultInputID() -> AudioDeviceID? {
        property(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice)
    }

    @discardableResult
    func setDefaultOutput(_ id: AudioDeviceID) -> Bool {
        var value = id
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
        )
        return AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                          UInt32(MemoryLayout<AudioDeviceID>.size), &value) == noErr
    }

    @discardableResult
    func setDefaultInput(_ id: AudioDeviceID) -> Bool {
        var value = id
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
        )
        return AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
                                          UInt32(MemoryLayout<AudioDeviceID>.size), &value) == noErr
    }

    func outputVolume(for id: AudioDeviceID) -> Float? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(id, &address) {
            var v: Float = 0
            var size = UInt32(MemoryLayout<Float>.size)
            if AudioObjectGetPropertyData(id, &address, 0, nil, &size, &v) == noErr { return v }
        }
        // Try master channel 1
        address.mElement = 1
        var v: Float = 0
        var size = UInt32(MemoryLayout<Float>.size)
        if AudioObjectGetPropertyData(id, &address, 0, nil, &size, &v) == noErr { return v }
        return nil
    }

    @discardableResult
    func setOutputVolume(_ value: Float, for id: AudioDeviceID) -> Bool {
        var v = max(0, min(1, value))
        let size = UInt32(MemoryLayout<Float>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain
        )
        if AudioObjectHasProperty(id, &address) {
            return AudioObjectSetPropertyData(id, &address, 0, nil, size, &v) == noErr
        }
        address.mElement = 1
        return AudioObjectSetPropertyData(id, &address, 0, nil, size, &v) == noErr
    }
}
