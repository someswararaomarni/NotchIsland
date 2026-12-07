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
            return Device(id: id, name: Self.name(id), transport: Self.transport(id))
        }
        current = Self.defaultOutput()
        // A monitor with speakers just appeared (not at launch) and isn't already playing: offer to switch.
        if loadedOnce, let d = devices.first(where: { $0.isDisplay && !before.contains($0.id) && $0.id != current }) {
            suggest(d)
        }
        loadedOnce = true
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

    func select(_ d: Device) {
        var id = d.id
        let size = UInt32(MemoryLayout<AudioDeviceID>.size)
        for selector in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDefaultSystemOutputDevice] {
            var addr = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                  mElement: kAudioObjectPropertyElementMain)
            AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, size, &id)
        }
        current = d.id
        Haptics.tick()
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
                            SelectPill(title: d.name, icon: d.icon, selected: audio.current == d.id) { audio.select(d) }
                        }
                    }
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
                        Label(d.name, systemImage: audio.current == d.id ? "checkmark" : d.icon)
                    }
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
