import AppKit
import CoreGraphics
import IOKit

/// Brightness (built-in + external via DDC), Mirror/Extend, Night Shift and Dark mode.
final class DisplayController: ObservableObject {
    static let shared = DisplayController()

    struct Screen: Identifiable {
        let id: CGDirectDisplayID
        let name: String
        let builtIn: Bool
    }

    @Published private(set) var screens: [Screen] = []
    @Published var brightness: [CGDirectDisplayID: Double] = [:]
    @Published private(set) var mirrored = false
    @Published private(set) var darkMode = false
    @Published private(set) var nightShift = false

    private var poll: Timer?
    private var lastSet = Date.distantPast

    private init() {
        refresh()
        // Follow brightness keys / Control Centre (built-in screens can be read back; DDC monitors can't).
        poll = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.syncBrightness() }
    }

    private func syncBrightness() {
        guard Date().timeIntervalSince(lastSet) > 0.8 else { return }   // don't fight a slider being dragged
        for s in screens where s.builtIn {
            if let v = Self.builtInBrightness(s.id), abs(v - (brightness[s.id] ?? -1)) > 0.004 { brightness[s.id] = v }
        }
    }

    func refresh() {
        var count: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetOnlineDisplayList(count, &ids, &count)
        screens = ids.map { id in
            let ns = NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == id }
            return Screen(id: id, name: ns?.localizedName ?? "Display", builtIn: CGDisplayIsBuiltin(id) != 0)
        }
        mirrored = ids.contains { CGDisplayIsInMirrorSet($0) != 0 }
        for s in screens where brightness[s.id] == nil {
            brightness[s.id] = s.builtIn ? (Self.builtInBrightness(s.id) ?? 0.7) : (UserDefaults.standard.object(forKey: "ddc-\(s.id)") as? Double ?? 0.5)
        }
        darkMode = UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
            || NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        nightShift = NightShift.isEnabled
    }

    var hasExternal: Bool { screens.contains { !$0.builtIn } }

    /// How an external screen's brightness is controlled: "hardware" (DDC) or "software" (picture dimming).
    func mode(for s: Screen) -> String { s.builtIn ? "" : (DDC.works ? "hardware" : "software dim") }

    // MARK: Brightness

    func setBrightness(_ value: Double, for id: CGDirectDisplayID) {
        let v = min(max(value, 0), 1)
        brightness[id] = v
        lastSet = Date()
        if screens.first(where: { $0.id == id })?.builtIn == true {
            Self.setBuiltInBrightness(id, v)
        } else {
            UserDefaults.standard.set(v, forKey: "ddc-\(id)")
            if DDC.works {
                DDC.setBrightness(Int(v * 100))
            } else {
                SoftwareDim.set(id, v)
            }
        }
    }

    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private static let ds = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)

    private static func builtInBrightness(_ id: CGDirectDisplayID) -> Double? {
        guard let sym = dlsym(ds, "DisplayServicesGetBrightness") else { return nil }
        var v: Float = 0
        return unsafeBitCast(sym, to: GetFn.self)(id, &v) == 0 ? Double(v) : nil
    }

    private static func setBuiltInBrightness(_ id: CGDirectDisplayID, _ v: Double) {
        guard let sym = dlsym(ds, "DisplayServicesSetBrightness") else { return }
        _ = unsafeBitCast(sym, to: SetFn.self)(id, Float(v))
    }

    // MARK: Mirror / Extend

    func setMirrored(_ on: Bool) {
        guard screens.count > 1 else { return }
        let main = CGMainDisplayID()
        var cfg: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&cfg) == .success else { return }
        for s in screens where s.id != main {
            CGConfigureDisplayMirrorOfDisplay(cfg, s.id, on ? main : kCGNullDirectDisplay)
        }
        CGCompleteDisplayConfiguration(cfg, .permanently)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.refresh() }
    }

    // MARK: Dark mode / Night Shift

    func setDarkMode(_ on: Bool) {
        darkMode = on
        // Direct, no permission needed (SkyLight); fall back to System Events (asks for Automation once).
        typealias SetTheme = @convention(c) (Bool) -> Void
        let sky = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
        if let sym = dlsym(sky, "SLSSetAppearanceThemeLegacy") {
            unsafeBitCast(sym, to: SetTheme.self)(on)
        } else {
            let src = "tell application \"System Events\" to tell appearance preferences to set dark mode to \(on)"
            DispatchQueue.global().async { _ = MusicController.run(src) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.refreshAppearance() }
    }

    func setNightShift(_ on: Bool) {
        nightShift = on
        NightShift.setEnabled(on)

    }

    private func refreshAppearance() {
        darkMode = UserDefaults(suiteName: ".GlobalPreferences")?.string(forKey: "AppleInterfaceStyle") == "Dark"
            || NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    func step(_ id: CGDirectDisplayID, by delta: Double) {
        setBrightness((brightness[id] ?? 0.5) + delta, for: id)
        Haptics.tick()
    }
}

/// Night Shift through CoreBrightness's CBBlueLightClient.
enum NightShift {
    private static let client: NSObject? = {
        dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW)
        guard let cls = NSClassFromString("CBBlueLightClient") as? NSObject.Type else { return nil }
        return cls.init()
    }()

    static var isEnabled: Bool {
        // Status is a C struct; byte 1 is "enabled" on current macOS versions.
        guard let c = client, c.responds(to: NSSelectorFromString("getBlueLightStatus:")) else { return false }
        var status = [UInt8](repeating: 0, count: 64)
        typealias Fn = @convention(c) (AnyObject, Selector, UnsafeMutableRawPointer) -> Bool
        let sel = NSSelectorFromString("getBlueLightStatus:")
        let imp = c.method(for: sel)
        let ok = unsafeBitCast(imp, to: Fn.self)(c, sel, &status)
        return ok && status[1] != 0
    }

    static func setEnabled(_ on: Bool) {
        guard let c = client else { return }
        typealias Fn = @convention(c) (AnyObject, Selector, Bool) -> Bool
        let sel = NSSelectorFromString("setEnabled:")
        guard c.responds(to: sel) else { return }
        _ = unsafeBitCast(c.method(for: sel), to: Fn.self)(c, sel, on)
    }
}

/// DDC/CI brightness for external monitors on Apple Silicon (IOAVService). Beta: not every monitor supports it.
enum DDC {
    private typealias CreateFn = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<AnyObject>?
    private typealias WriteFn = @convention(c) (AnyObject, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> Int32
    private static let iokit = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW)

    private static var services: [AnyObject] = {
        guard let createSym = dlsym(iokit, "IOAVServiceCreateWithService") else { return [] }
        let create = unsafeBitCast(createSym, to: CreateFn.self)
        var out: [AnyObject] = []
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iter) == KERN_SUCCESS else { return [] }
        var svc = IOIteratorNext(iter)
        while svc != 0 {
            let loc = IORegistryEntryCreateCFProperty(svc, "Location" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String
            if loc == "External", let av = create(kCFAllocatorDefault, svc)?.takeRetainedValue() { out.append(av) }
            IOObjectRelease(svc)
            svc = IOIteratorNext(iter)
        }
        IOObjectRelease(iter)
        return out
    }()

    /// Whether the external monitor accepts DDC writes (tested once, lazily).
    static let works: Bool = {
        guard let writeSym = dlsym(iokit, "IOAVServiceWriteI2C"), !services.isEmpty else { return false }
        let write = unsafeBitCast(writeSym, to: WriteFn.self)
        var req: [UInt8] = [0x82, 0x01, 0x10]   // harmless "get brightness" request
        var ck: UInt8 = 0x6E ^ 0x51; for b in req { ck ^= b }; req.append(ck)
        return services.contains { write($0, 0x37, 0x51, &req, UInt32(req.count)) == 0 }
    }()

    /// VCP 0x10 = luminance, 0...100.
    static func setBrightness(_ value: Int) {
        guard let writeSym = dlsym(iokit, "IOAVServiceWriteI2C") else { return }
        let write = unsafeBitCast(writeSym, to: WriteFn.self)
        let v = UInt8(clamping: value)
        var packet: [UInt8] = [0x84, 0x03, 0x10, 0x00, v]
        var checksum: UInt8 = 0x6E ^ 0x51
        for b in packet { checksum ^= b }
        packet.append(checksum)
        DispatchQueue.global(qos: .userInitiated).async {
            for s in services {
                for _ in 0..<2 {   // DDC is unreliable; send twice
                    _ = write(s, 0x37, 0x51, &packet, UInt32(packet.count))
                    usleep(20_000)
                }
            }
        }
    }
}


/// Fallback for monitors without DDC: dims the picture by scaling the display's gamma (15%–100%).
enum SoftwareDim {
    static func set(_ id: CGDirectDisplayID, _ value: Double) {
        let v = Float(0.15 + 0.85 * min(max(value, 0), 1))
        if v >= 0.999 {
            CGDisplayRestoreColorSyncSettings()
        } else {
            CGSetDisplayTransferByFormula(id, 0, v, 1, 0, v, 1, 0, v, 1)
        }
    }

    /// Re-apply saved dimming (gamma resets when displays reconfigure) — and clear it on quit.
    static func reapply() {
        for s in DisplayController.shared.screens where !s.builtIn && !DDC.works {
            if let v = UserDefaults.standard.object(forKey: "ddc-\(s.id)") as? Double, v < 0.999 { set(s.id, v) }
        }
    }
}
