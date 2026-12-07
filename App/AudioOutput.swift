import AppKit
import CoreAudio
import SwiftUI

/// Lists sound output devices (MacBook speakers, monitor over HDMI/DisplayPort, AirPods, AirPlay…)
/// and switches the system output with CoreAudio.
final class AudioOutputs: ObservableObject {
    static let shared = AudioOutputs()

    struct Device: Identifiable, Equatable {
        let id: AudioDeviceID
        let name: String
        let transport: UInt32
        let uid: String
        let hasVolume: Bool       // HDMI/DisplayPort monitors usually don't: volume is on the monitor
        var works = true          // false when the device can't actually start (e.g. HDMI audio over an adapter)

        var icon: String {
            switch transport {
            case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "display"
            case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
                return name.localizedCaseInsensitiveContains("airpods") ? "airpodspro" : "headphones"
            case kAudioDeviceTransportTypeAirPlay: return "airplayaudio"
            case kAudioDeviceTransportTypeBuiltIn: return "laptopcomputer"
            case kAudioDeviceTransportTypeUSB: return "cable.connector"
            default: return "speaker.wave.2.fill"
            }
        }
        var isDisplay: Bool {
            transport == kAudioDeviceTransportTypeHDMI || transport == kAudioDeviceTransportTypeDisplayPort
        }
    }

    @Published private(set) var devices: [Device] = []
    @Published private(set) var current: AudioDeviceID = 0
    /// Result of the silent playback test per device (monitors only).
    private var probed: [String: Bool] = [:]

    private init() {
        reload()
        // Refresh when devices come and go or the default output changes.
        for selector in [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultOutputDevice] {
            var addr = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                  mElement: kAudioObjectPropertyElementMain)
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main) { [weak self] _, _ in
                self?.reload()
            }
        }
    }

    var hasDisplayAudio: Bool { devices.contains(where: \.isDisplay) }

    private var loadedOnce = false
    static let suggestPrefix = "audio-suggest-"

    func reload() {
        let before = Set(devices.map(\.id))
        devices = Self.allDeviceIDs().compactMap { id in
            guard Self.hasOutput(id) else { return nil }
            let uid = Self.uid(id)
            var d = Device(id: id, name: Self.name(id), transport: Self.transport(id),
                           uid: uid, hasVolume: Self.hasVolume(id))
            d.works = probed[uid] ?? true
            return d
        }
        probeMonitors()
        current = Self.defaultOutput()
        // A monitor with speakers just appeared (not at launch) and isn't already playing: offer to switch.
        if loadedOnce, let d = devices.first(where: { $0.isDisplay && !before.contains($0.id) && $0.id != current }) {
            // Only offer it once the silent test says it can really play.
            let uid = d.uid
            DispatchQueue.global(qos: .userInitiated).async {
                let ok = Self.canPlay(d.id)
                DispatchQueue.main.async {
                    self.probed[uid] = ok
                    if ok { self.suggest(d) }
                    self.applyProbes()
                }
            }
        }
        loadedOnce = true
    }

    /// Silent test of each monitor output (HDMI/DisplayPort), once per device.
    private func probeMonitors() {
        for d in devices where d.isDisplay && probed[d.uid] == nil {
            let id = d.id, uid = d.uid
            probed[uid] = true   // optimistic until tested
            DispatchQueue.global(qos: .utility).async {
                let ok = Self.canPlay(id)
                DispatchQueue.main.async { self.probed[uid] = ok; self.applyProbes() }
            }
        }
    }

    private func applyProbes() {
        devices = devices.map { var d = $0; d.works = probed[d.uid] ?? true; return d }
    }

    /// Starts the device for ~0.4 s writing silence and checks macOS actually asks for audio.
    static func canPlay(_ id: AudioDeviceID) -> Bool {
        var procID: AudioDeviceIOProcID?
        var calls = 0
        let lock = NSLock()
        guard AudioDeviceCreateIOProcIDWithBlock(&procID, id, nil, { _, _, _, out, _ in
            for b in UnsafeMutableAudioBufferListPointer(out) { if let p = b.mData { memset(p, 0, Int(b.mDataByteSize)) } }
            lock.lock(); calls += 1; lock.unlock()
        }) == noErr, let proc = procID else { return false }
        defer { AudioDeviceDestroyIOProcID(id, proc) }
        guard AudioDeviceStart(id, proc) == noErr else { return false }
        Thread.sleep(forTimeInterval: 0.4)
        AudioDeviceStop(id, proc)
        lock.lock(); defer { lock.unlock() }
        return calls > 0
    }

    private func suggest(_ d: Device) {
        let currentName = devices.first { $0.id == current }?.name ?? "this Mac"
        var a = LiveActivity(id: Self.suggestPrefix + String(d.id), kind: .custom,
                             title: "Play sound on \(d.name)?",
                             subtitle: "Monitor connected. Sound is playing on \(currentName).",
                             icon: "hifispeaker.and.homepod.fill", color: Theme.accent)
        a.needsInput = true          // pops the island open
        ActivityCenter.shared.upsert(a)
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { ActivityCenter.shared.remove(a.id) }
    }

    /// Called by the Switch button on the suggestion.
    func acceptSuggestion(_ activityID: String) {
        let raw = activityID.dropFirst(Self.suggestPrefix.count)
        if let id = AudioDeviceID(raw), let d = devices.first(where: { $0.id == id }) { select(d) }
        ActivityCenter.shared.remove(activityID)
    }

    /// Switches output. If media is playing, pause → switch → resume, so browsers (Chrome/YouTube)
    /// restart their audio cleanly instead of freezing the video for a few seconds.
    func select(_ d: Device) {
        guard d.id != current, d.works else { return }
        let music = MusicController.shared
        let wasPlaying = music.playing && music.system != nil
        if wasPlaying {
            NowPlaying.shared.send(.pause)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                self.setDefault(d)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { NowPlaying.shared.send(.play) }
            }
        } else {
            setDefault(d)
        }
        current = d.id
        Haptics.tick()
    }

    /// Plays a short chime on that device only, without switching.
    func test(_ d: Device) {
        guard let s = NSSound(named: "Glass")?.copy() as? NSSound else { return }
        s.playbackDeviceIdentifier = d.uid
        s.play()
    }

    private func setDefault(_ d: Device) {
        var id = d.id
        let size = UInt32(MemoryLayout<AudioDeviceID>.size)
        for selector in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultSystemOutputDevice] {
            var addr = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                  mElement: kAudioObjectPropertyElementMain)
            AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, size, &id)
        }
    }

    // MARK: CoreAudio helpers

    private static func allDeviceIDs() -> [AudioDeviceID] {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size)
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids)
        return ids
    }

    private static func hasOutput(_ id: AudioDeviceID) -> Bool {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioDevicePropertyScopeOutput,
                                              mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size)
        return size > 0
    }

    private static func name(_ id: AudioDeviceID) -> String {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName, mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &name)
        return (name?.takeRetainedValue() as String?) ?? "Output"
    }

    private static func uid(_ id: AudioDeviceID) -> String {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceUID, mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var uid: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &uid)
        return (uid?.takeRetainedValue() as String?) ?? ""
    }

    private static func hasVolume(_ id: AudioDeviceID) -> Bool {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar, mScope: kAudioDevicePropertyScopeOutput,
                                              mElement: kAudioObjectPropertyElementMain)
        if AudioObjectHasProperty(id, &addr) { return true }
        addr.mElement = 1   // some devices expose per-channel volume only
        return AudioObjectHasProperty(id, &addr)
    }

    private static func transport(_ id: AudioDeviceID) -> UInt32 {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType, mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var t: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &t)
        return t
    }

    private static func defaultOutput() -> AudioDeviceID {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var id: AudioDeviceID = 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return id
    }
}

/// "Sound output" row: one pill per device; the active one is filled.
struct AudioOutputSection: View {
    @ObservedObject var audio = AudioOutputs.shared

    var body: some View {
        if audio.devices.count > 1 {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "speaker.wave.2.fill").font(.system(size: 12)).frame(width: 22)
                    Text("Sound output").font(.system(size: 12, weight: .bold))
                    Spacer()
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(audio.devices) { d in
                            HStack(spacing: 4) {
                                SelectPill(title: d.name, icon: d.works ? d.icon : "speaker.slash.fill",
                                           selected: audio.current == d.id) { audio.select(d) }
                                    .opacity(d.works ? 1 : 0.45)
                                    .disabled(!d.works)
                                    .help(d.works ? "Play sound on \(d.name)" : "Can't play sound over this connection")
                                Button { audio.test(d) } label: {
                                    Image(systemName: "speaker.wave.1.fill").font(.system(size: 8, weight: .bold))
                                }
                                .buttonStyle(IconCircleStyle(size: 18))
                                    .help("Play a test sound on \(d.name)")
                            }
                        }
                    }
                }
                if let bad = audio.devices.first(where: { !$0.works }) {
                    Text("\(bad.name) can't play sound over this connection. The cable, adapter or hub may not carry audio; try a direct HDMI/DisplayPort cable.")
                        .font(.system(size: 10)).foregroundStyle(Theme.orange).lineLimit(2)
                } else if let d = audio.devices.first(where: { $0.id == audio.current }), d.isDisplay, !d.hasVolume {
                    Text("\(d.name)'s volume is controlled on the monitor. No sound? Check its volume, mute and sound output settings.")
                        .font(.system(size: 10)).foregroundStyle(Theme.orange).lineLimit(2)
                }
            }
        }
    }
}

/// Small output picker for the Music card (shows only when there's more than one output).
struct AudioOutputMenu: View {
    @ObservedObject var audio = AudioOutputs.shared
    var body: some View {
        if audio.devices.count > 1 {
            Menu {
                ForEach(audio.devices) { d in
                    Button { audio.select(d) } label: {
                        Label(d.works ? d.name : "\(d.name) (no sound over this connection)",
                              systemImage: audio.current == d.id ? "checkmark" : d.icon)
                    }
                    .disabled(!d.works)
                }
            } label: {
                Image(systemName: audio.devices.first { $0.id == audio.current }?.icon ?? "speaker.wave.2.fill")
                    .font(.system(size: 11, weight: .bold))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Sound output")
        }
    }
}
