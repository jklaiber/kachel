import AudioToolbox
import CoreAudio
import Foundation
import IOKit.pwr_mgt

/// Sound out and in, through Core Audio: the volume, where sound goes, and
/// whether the microphone is in use or muted.
enum Audio {
    struct Device: Identifiable, Equatable {
        var id: AudioObjectID
        var name: String
    }

    // MARK: output

    static func defaultOutput() -> AudioObjectID? { defaultDevice(kAudioHardwarePropertyDefaultOutputDevice) }
    static func defaultInput() -> AudioObjectID? { defaultDevice(kAudioHardwarePropertyDefaultInputDevice) }

    /// Every device sound can go to (speakers, headphones, AirPods, a display).
    static func outputs() -> [Device] { devices(scope: kAudioObjectPropertyScopeOutput) }

    static func setDefaultOutput(_ id: AudioObjectID) {
        var dev = id
        var a = address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &dev)
        // System sounds follow, like choosing it in Control Center.
        var b = address(kAudioHardwarePropertyDefaultSystemOutputDevice)
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &b, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &dev)
        Log.info("sound: output \(name(id) ?? "\(id)")")
    }

    /// 0…1, nil when the device has no volume of its own (some displays).
    static func volume(_ dev: AudioObjectID, input: Bool = false) -> Double? {
        var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope(input))
        guard AudioObjectHasProperty(dev, &a) else { return nil }
        var v: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(dev, &a, 0, nil, &size, &v) == noErr else { return nil }
        return Double(v)
    }

    static func canSetVolume(_ dev: AudioObjectID) -> Bool {
        var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput)
        var settable: DarwinBoolean = false
        return AudioObjectHasProperty(dev, &a) && AudioObjectIsPropertySettable(dev, &a, &settable) == noErr && settable.boolValue
    }

    @discardableResult
    static func setVolume(_ dev: AudioObjectID, _ value: Double, input: Bool = false) -> Bool {
        var a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope(input))
        var v = Float32(min(1, max(0, value)))
        let ok = AudioObjectSetPropertyData(dev, &a, 0, nil, UInt32(MemoryLayout<Float32>.size), &v) == noErr
        // Turning it up unmutes, like the volume keys.
        if ok, !input, v > 0, muted(dev) == true { setMuted(dev, false) }
        return ok
    }

    static func muted(_ dev: AudioObjectID, input: Bool = false) -> Bool? {
        var a = address(kAudioDevicePropertyMute, scope(input))
        guard AudioObjectHasProperty(dev, &a) else { return nil }
        var v: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(dev, &a, 0, nil, &size, &v) == noErr else { return nil }
        return v != 0
    }

    @discardableResult
    static func setMuted(_ dev: AudioObjectID, _ on: Bool, input: Bool = false) -> Bool {
        var a = address(kAudioDevicePropertyMute, scope(input))
        var settable: DarwinBoolean = false
        guard AudioObjectHasProperty(dev, &a), AudioObjectIsPropertySettable(dev, &a, &settable) == noErr, settable.boolValue
        else { return false }
        var v: UInt32 = on ? 1 : 0
        return AudioObjectSetPropertyData(dev, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &v) == noErr
    }

    // MARK: input

    /// Whether any app records from a microphone right now (the orange dot).
    static func micInUse() -> Bool {
        devices(scope: kAudioObjectPropertyScopeInput).contains { dev in
            var a = address(kAudioDevicePropertyDeviceIsRunningSomewhere)
            var v: UInt32 = 0
            var size = UInt32(MemoryLayout<UInt32>.size)
            return AudioObjectGetPropertyData(dev.id, &a, 0, nil, &size, &v) == noErr && v != 0
        }
    }

    // MARK: watching

    /// Call `changed` (on the main queue) when the devices, the default ones,
    /// their volume or mute, or the microphone's use change. Returns a stop.
    static func observe(_ changed: @escaping () -> Void) -> () -> Void {
        var stops: [() -> Void] = []
        let queue = DispatchQueue.main
        let block: AudioObjectPropertyListenerBlock = { _, _ in changed() }
        func listen(_ obj: AudioObjectID, _ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) {
            var a = address(selector, scope)
            guard AudioObjectHasProperty(obj, &a),
                  AudioObjectAddPropertyListenerBlock(obj, &a, queue, block) == noErr else { return }
            stops.append { var a = address(selector, scope); AudioObjectRemovePropertyListenerBlock(obj, &a, queue, block) }
        }
        var perDevice: [() -> Void] = []
        func watchDevices() {
            perDevice.forEach { $0() }
            let before = stops.count
            if let out = defaultOutput() {
                listen(out, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput)
                listen(out, kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput)
            }
            if let inp = defaultInput() { listen(inp, kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput) }
            for d in devices(scope: kAudioObjectPropertyScopeInput) { listen(d.id, kAudioDevicePropertyDeviceIsRunningSomewhere) }
            perDevice = Array(stops[before...])
            stops.removeSubrange(before...)
        }
        watchDevices()
        let system = AudioObjectID(kAudioObjectSystemObject)
        let rewatch: AudioObjectPropertyListenerBlock = { _, _ in watchDevices(); changed() }
        var systemStops: [() -> Void] = []
        for sel in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultInputDevice] {
            var a = address(sel)
            if AudioObjectAddPropertyListenerBlock(system, &a, queue, rewatch) == noErr {
                systemStops.append { var a = address(sel); AudioObjectRemovePropertyListenerBlock(system, &a, queue, rewatch) }
            }
        }
        return { perDevice.forEach { $0() }; systemStops.forEach { $0() } }
    }

    // MARK: helpers

    private static func scope(_ input: Bool) -> AudioObjectPropertyScope {
        input ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput
    }

    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func defaultDevice(_ selector: AudioObjectPropertySelector) -> AudioObjectID? {
        var a = address(selector)
        var dev = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &dev) == noErr, dev != 0
        else { return nil }
        return dev
    }

    private static func devices(scope: AudioObjectPropertyScope) -> [Device] {
        var a = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            var s = address(kAudioDevicePropertyStreams, scope)
            var n: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &s, 0, nil, &n) == noErr, n > 0 else { return nil }
            // Hidden helpers (aggregate devices of other apps) aren't for choosing.
            var h = address(kAudioDevicePropertyIsHidden)
            var hidden: UInt32 = 0
            var hs = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectGetPropertyData(id, &h, 0, nil, &hs, &hidden) == noErr, hidden != 0 { return nil }
            return Device(id: id, name: name(id) ?? "Device \(id)")
        }
    }

    static func name(_ id: AudioObjectID) -> String? {
        var a = address(kAudioObjectPropertyName)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &name) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }
}

/// The microphone's mute: the device's own when it has one, else its input
/// volume at 0 (built-in microphones often have no mute), remembered to restore.
enum MicMute {
    private static var volumeBefore: [AudioObjectID: Double] = [:]

    static func isMuted() -> Bool {
        guard let dev = Audio.defaultInput() else { return false }
        if let m = Audio.muted(dev, input: true), m { return true }
        if let v = Audio.volume(dev, input: true) { return v <= 0.001 }
        return false
    }

    static func toggle() {
        guard let dev = Audio.defaultInput() else { return }
        let mute = !isMuted()
        if Audio.setMuted(dev, mute, input: true) {
            // A device that mutes may also have been turned down by us before.
            if !mute, let v = volumeBefore.removeValue(forKey: dev) { Audio.setVolume(dev, v, input: true) }
        } else if mute {
            volumeBefore[dev] = Audio.volume(dev, input: true) ?? 0.75
            Audio.setVolume(dev, 0, input: true)
        } else {
            Audio.setVolume(dev, volumeBefore.removeValue(forKey: dev) ?? 0.75, input: true)
        }
        Log.info("microphone: \(mute ? "muted" : "on")")
    }
}

/// Keeping the Mac and its display awake, like `caffeinate -d`.
final class KeepAwake {
    static let shared = KeepAwake()
    private var assertion: IOPMAssertionID = 0
    private var timer: Timer?
    /// When it ends by itself; nil = until turned off (or not on).
    private(set) var until: Date?
    var isOn: Bool { assertion != 0 }
    var onChange: (() -> Void)?

    /// - for: how long; nil = until turned off.
    func start(for duration: TimeInterval?) {
        stop(log: false)
        var id: IOPMAssertionID = 0
        let r = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                            IOPMAssertionLevel(kIOPMAssertionLevelOn), "Kachel: Keep Awake" as CFString, &id)
        guard r == kIOReturnSuccess else { Log.info("keep awake: failed (\(r))"); return }
        assertion = id
        if let d = duration {
            until = Date().addingTimeInterval(d)
            let t = Timer(timeInterval: d, repeats: false) { [weak self] _ in self?.stop() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
        Log.info("keep awake: on\(duration.map { " for \(Int($0 / 60)) min" } ?? "")")
        onChange?()
    }

    func stop(log: Bool = true) {
        timer?.invalidate()
        timer = nil
        until = nil
        guard assertion != 0 else { return }
        IOPMAssertionRelease(assertion)
        assertion = 0
        if log { Log.info("keep awake: off") }
        onChange?()
    }
}
