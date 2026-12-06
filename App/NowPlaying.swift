import AppKit

/// System-wide "Now Playing" (whatever Control Centre shows: any app or website),
/// read through the bundled NowPlayingBridge running inside /usr/bin/perl.
final class NowPlaying {
    static let shared = NowPlaying()

    struct Info: Equatable {
        var title = "", artist = "", album = ""
        var duration = 0.0, elapsed = 0.0, rate = 0.0, timestamp = Date()
        var playing = false
        var pid: Int32 = 0
        var bundle = ""
        var artwork: URL?

        /// Elapsed time right now, extrapolated from the last report.
        var position: Double { playing ? elapsed + Date().timeIntervalSince(timestamp) * (rate > 0 ? rate : 1) : elapsed }
    }

    private(set) var latest: Info?
    private(set) var available = false
    var onChange: ((Info?) -> Void)?
    private var process: Process?
    private var buffer = Data()

    private var bridgePath: String? { Bundle.main.path(forResource: "libNowPlayingBridge", ofType: "dylib") }

    private static func perlScript(_ fn: String) -> String {
        "use DynaLoader; my $l=DynaLoader::dl_load_file($ARGV[0],0) or die DynaLoader::dl_error(); " +
        "my $s=DynaLoader::dl_find_symbol($l,'\(fn)') or die 'missing symbol'; " +
        "DynaLoader::dl_install_xsub('main::f',$s); main::f();"
    }

    func start() {
        guard process == nil, let lib = bridgePath else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = ["-e", Self.perlScript("np_stream"), lib]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            guard !data.isEmpty else { return }
            self?.consume(data)
        }
        p.terminationHandler = { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                self?.process = nil
                self?.start()            // restart if it ever dies
            }
        }
        do { try p.run(); process = p } catch { available = false }
    }

    func stop() { process?.terminationHandler = nil; process?.terminate(); process = nil }

    private func consume(_ data: Data) {
        buffer.append(data)
        while let nl = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<nl]
            buffer.removeSubrange(buffer.startIndex...nl)
            guard let j = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            var i = Info()
            i.title = j["title"] as? String ?? ""
            i.artist = j["artist"] as? String ?? ""
            i.album = j["album"] as? String ?? ""
            i.duration = (j["duration"] as? NSNumber)?.doubleValue ?? 0
            i.elapsed = (j["elapsed"] as? NSNumber)?.doubleValue ?? 0
            i.rate = (j["rate"] as? NSNumber)?.doubleValue ?? 0
            i.timestamp = Date(timeIntervalSince1970: (j["timestamp"] as? NSNumber)?.doubleValue ?? Date().timeIntervalSince1970)
            // Playing only if the app says so AND the playback rate isn't 0 (Chrome keeps "playing" ghosts).
            i.playing = ((j["playing"] as? NSNumber)?.boolValue ?? false) && i.rate != 0
            i.pid = (j["pid"] as? NSNumber)?.int32Value ?? 0
            i.bundle = j["bundle"] as? String ?? ""
            if let a = j["artwork"] as? String, !a.isEmpty { i.artwork = URL(fileURLWithPath: a) }
            let info: Info? = i.title.isEmpty && i.pid == 0 ? nil : i
            DispatchQueue.main.async {
                self.available = true
                if info != self.latest {
                    self.latest = info
                    self.onChange?(info)
                }
            }
        }
    }

    enum Command: String { case toggle, play, pause, next, previous }

    func send(_ c: Command) { send(raw: c.rawValue) }
    func seek(to seconds: Double) { send(raw: "seek:\(max(0, seconds))") }

    private func send(raw: String) {
        guard let lib = bridgePath else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = ["-e", Self.perlScript("np_send"), lib]
        var env = ProcessInfo.processInfo.environment
        env["NP_CMD"] = raw
        p.environment = env
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }
}
