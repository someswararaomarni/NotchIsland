import AppKit
import SwiftUI
import ScreenCaptureKit
import AVFoundation
import Accelerate

// MARK: - Lyrics (LRCLIB: free, synced lyrics by title + artist)

final class LyricsStore: ObservableObject {
    static let shared = LyricsStore()
    struct Line: Equatable { let time: Double; let text: String }

    @Published var showing = ProcessInfo.processInfo.environment["NI_LYRICS"] != nil   // debug: start in lyrics view
    @Published private(set) var lines: [Line] = []
    @Published private(set) var plain: String?
    @Published private(set) var state: State = .idle
    enum State: Equatable { case idle, loading, ready, none }

    private var key = ""
    private var cache: [String: ([Line], String?)] = [:]

    /// Fetch lyrics for what's playing (once per song).
    func load(title: String, artist: String, duration: Double) {
        let clean = Self.cleanTitle(title)
        let k = clean.lowercased() + "|" + artist.lowercased()
        guard k != key else { return }
        key = k
        if let c = cache[k] { lines = c.0; plain = c.1; state = c.0.isEmpty && c.1 == nil ? .none : .ready; return }
        lines = []; plain = nil; state = .loading
        let queries = Self.queries(title: title, artist: artist)
        DispatchQueue.global(qos: .userInitiated).async {
            // Try each version of the title until one has lyrics (synced preferred).
            var best: [String: Any]?
            for q in queries {
                let results = Self.search(q)
                let pick = results.sorted { a, b in
                    let da = abs((a["duration"] as? Double ?? 0) - duration), db = abs((b["duration"] as? Double ?? 0) - duration)
                    let sa = a["syncedLyrics"] is String ? 0 : 1, sb = b["syncedLyrics"] is String ? 0 : 1
                    return (sa, da) < (sb, db)
                }.first { r in duration <= 0 || abs((r["duration"] as? Double ?? duration) - duration) < 25 }
                if let p = pick {
                    if p["syncedLyrics"] is String { best = p; break }
                    if best == nil { best = p }
                }
            }
            let synced = (best?["syncedLyrics"] as? String).map(Self.parse) ?? []
            let plain = best?["plainLyrics"] as? String
            DispatchQueue.main.async {
                guard self.key == k else { return }
                self.cache[k] = (synced, plain)
                self.lines = synced; self.plain = plain
                self.state = synced.isEmpty && plain == nil ? .none : .ready
            }
        }
    }

    /// Versions of the song to look up, most specific first.
    static func queries(title: String, artist: String) -> [[URLQueryItem]] {
        let t = cleanTitle(title), a = cleanArtist(artist)
        var out: [[URLQueryItem]] = [[.init(name: "track_name", value: t), .init(name: "artist_name", value: a)]]
        // "Artist - Song" or "Song - Artist" in YouTube titles
        let base = title.components(separatedBy: " | ").first ?? title
        for sep in [" - ", " – "] where base.contains(sep) {
            let parts = base.components(separatedBy: sep).map { cleanTitle($0) }
            if parts.count >= 2 {
                out.append([.init(name: "track_name", value: parts[1]), .init(name: "artist_name", value: parts[0])])
                out.append([.init(name: "track_name", value: parts[0]), .init(name: "artist_name", value: parts[1])])
            }
        }
        // Film songs: drop "(From …)" and featured artists, then title only, then free text
        let firstArtist = a.components(separatedBy: CharacterSet(charactersIn: ",&")).first?.trimmingCharacters(in: .whitespaces) ?? a
        if firstArtist != a { out.append([.init(name: "track_name", value: t), .init(name: "artist_name", value: firstArtist)]) }
        out.append([.init(name: "track_name", value: t)])
        out.append([.init(name: "q", value: "\(t) \(firstArtist)")])
        return out
    }

    private static func search(_ items: [URLQueryItem]) -> [[String: Any]] {
        var comps = URLComponents(string: "https://lrclib.net/api/search")!
        comps.queryItems = items
        guard let url = comps.url else { return [] }
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.setValue("NotchIsland (https://github.com/someswararaomarni/NotchIsland)", forHTTPHeaderField: "User-Agent")
        let sem = DispatchSemaphore(value: 0)
        var out: [[String: Any]] = []
        URLSession.shared.dataTask(with: req) { data, _, _ in
            out = (data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [[String: Any]]) ?? []
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + 9)
        return out
    }

    func index(at t: Double) -> Int? {
        guard !lines.isEmpty else { return nil }
        var i = 0
        for (n, l) in lines.enumerated() where l.time <= t + 0.25 { i = n }
        return lines[0].time > t ? nil : i
    }

    private static func parse(_ lrc: String) -> [Line] {
        lrc.split(separator: "\n").compactMap { raw in
            let s = String(raw)
            guard s.hasPrefix("["), let close = s.firstIndex(of: "]") else { return nil }
            let stamp = s[s.index(after: s.startIndex)..<close].split(separator: ":")
            guard stamp.count == 2, let m = Double(stamp[0]), let sec = Double(stamp[1]) else { return nil }
            let text = s[s.index(after: close)...].trimmingCharacters(in: .whitespaces)
            return Line(time: m * 60 + sec, text: text.isEmpty ? "♪" : text)
        }
    }

    /// "All The Stars - Music Video | Black Panther" → "All The Stars"
    static func cleanTitle(_ t: String) -> String {
        var s = t.components(separatedBy: " | ").first ?? t
        s = s.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
        if let r = s.range(of: #"\s[-–]\s(music video|official|lyric|audio|video|full video).*$"#, options: [.regularExpression, .caseInsensitive]) { s.removeSubrange(r) }
        return s.trimmingCharacters(in: .whitespaces)
    }
    static func cleanArtist(_ a: String) -> String {
        a.replacingOccurrences(of: " - Topic", with: "").replacingOccurrences(of: "VEVO", with: "").trimmingCharacters(in: .whitespaces)
    }
}

/// Three synced lines over the blurred cover: previous faded, current large, next faded.
struct LyricsView: View {
    @ObservedObject var lyrics = LyricsStore.shared
    @ObservedObject var music = MusicController.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { _ in
            let i = lyrics.index(at: music.shownPosition)
            VStack(alignment: .leading, spacing: 6) {
                switch lyrics.state {
                case .loading: Text("Finding lyrics…").font(Theme.md()).foregroundStyle(Theme.ink2)
                case .none, .idle: Text("No lyrics for this song").font(Theme.md()).foregroundStyle(Theme.ink2)
                case .ready:
                    if lyrics.lines.isEmpty, let p = lyrics.plain {
                        ScrollView(showsIndicators: false) { Text(p).font(Theme.md()).foregroundStyle(Theme.ink) }
                    } else {
                        line(i.map { $0 - 1 }, current: false)
                        line(i ?? -1, current: true)
                        line((i ?? -1) + 1, current: false)
                    }
                }
            }
            .animation(.spring(response: 0.45, dampingFraction: 0.85), value: i)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private func line(_ n: Int?, current: Bool) -> some View {
        let text = n.flatMap { lyrics.lines.indices.contains($0) ? lyrics.lines[$0].text : nil } ?? (current ? "♪" : " ")
        Text(text)
            .font(.system(size: (current ? 17 : 12.5) * Appearance.shared.textScale, weight: current ? .bold : .medium))
            .foregroundStyle(current ? Theme.ink : Theme.ink.opacity(0.4))
            .lineLimit(current ? 2 : 1)
            .id((n ?? -1) * 10 + (current ? 1 : 0))
            .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .move(edge: .top).combined(with: .opacity)))
    }
}

// MARK: - Bars that follow the music (system audio via ScreenCaptureKit)

final class AudioLevels: NSObject, ObservableObject, SCStreamOutput, SCStreamDelegate {
    static let shared = AudioLevels()
    @Published private(set) var bands: [Float] = [0, 0, 0, 0, 0]
    @Published private(set) var bass: Float = 0
    @Published private(set) var active = false
    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "audioBars") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "audioBars"); newValue ? update() : stop() }
    }

    private var stream: SCStream?
    private let queue = DispatchQueue(label: "ni.audio")
    private var smooth: [Float] = [0, 0, 0, 0, 0]
    private var lastPublish = Date.distantPast
    private var fft: vDSP.FFT<DSPSplitComplex>?
    private let n = 1024
    private var timer: Timer?

    func begin() {
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.update() }
    }

    /// Runs only while music plays and the user has already allowed Screen & System Audio Recording (never prompts).
    private func update() {
        let want = enabled && MusicController.shared.playing && CGPreflightScreenCaptureAccess()
        if want && stream == nil { start() } else if !want && stream != nil { stop() }
    }

    private func start() {
        Task {
            guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
                  let display = content.displays.first else { return }
            let cfg = SCStreamConfiguration()
            cfg.capturesAudio = true
            cfg.excludesCurrentProcessAudio = true
            cfg.sampleRate = 48000
            cfg.channelCount = 1
            cfg.width = 2; cfg.height = 2
            cfg.minimumFrameInterval = CMTime(value: 1, timescale: 1)
            let s = SCStream(filter: SCContentFilter(display: display, excludingWindows: []), configuration: cfg, delegate: self)
            do {
                try s.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
                try await s.startCapture()
                stream = s
                await MainActor.run { self.active = true }
            } catch { stream = nil }
        }
    }

    func stop() {
        let s = stream; stream = nil
        Task { try? await s?.stopCapture() }
        DispatchQueue.main.async { self.active = false; self.bands = [0, 0, 0, 0, 0]; self.bass = 0 }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) { stop() }

    func stream(_ stream: SCStream, didOutputSampleBuffer sb: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio else { return }
        var abl = AudioBufferList()
        var block: CMBlockBuffer?
        guard CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(sb, bufferListSizeNeededOut: nil, bufferListOut: &abl,
              bufferListSize: MemoryLayout<AudioBufferList>.size, blockBufferAllocator: nil, blockBufferMemoryAllocator: nil,
              flags: 0, blockBufferOut: &block) == noErr,
              let data = abl.mBuffers.mData else { return }
        let count = Int(abl.mBuffers.mDataByteSize) / MemoryLayout<Float>.size
        guard count >= n else { return }
        let samples = Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: Float.self), count: n))
        analyse(samples)
    }

    private func analyse(_ x: [Float]) {
        if fft == nil { fft = vDSP.FFT(log2n: vDSP_Length(log2(Double(n))), radix: .radix2, ofType: DSPSplitComplex.self) }
        guard let fft else { return }
        var win = [Float](repeating: 0, count: n)
        vDSP_hann_window(&win, vDSP_Length(n), Int32(vDSP_HANN_NORM))
        let w = vDSP.multiply(x, win)
        var re = [Float](repeating: 0, count: n / 2), im = [Float](repeating: 0, count: n / 2)
        var mags = [Float](repeating: 0, count: n / 2)
        re.withUnsafeMutableBufferPointer { rp in
            im.withUnsafeMutableBufferPointer { ip in
                var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                w.withUnsafeBufferPointer { wp in
                    wp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: n / 2) { vDSP_ctoz($0, 2, &split, 1, vDSP_Length(n / 2)) }
                }
                fft.forward(input: split, output: &split)
                vDSP.absolute(split, result: &mags)
            }
        }
        // 5 log-spaced bands: ~60 Hz, 250, 1 k, 3 k, 8 k (bin = 46.9 Hz at 48 kHz / 1024)
        let edges = [1, 4, 12, 40, 110, 300]
        var out = [Float](repeating: 0, count: 5)
        for b in 0..<5 {
            let slice = mags[edges[b]..<min(edges[b + 1], mags.count)]
            let avg = slice.reduce(0, +) / Float(max(slice.count, 1))
            out[b] = min(1, log10(1 + avg * 6) / 1.1)
        }
        for i in 0..<5 { smooth[i] = out[i] > smooth[i] ? out[i] * 0.7 + smooth[i] * 0.3 : smooth[i] * 0.82 + out[i] * 0.18 }
        guard Date().timeIntervalSince(lastPublish) > 1.0 / 30 else { return }
        lastPublish = Date()
        let s = smooth
        DispatchQueue.main.async { self.bands = s; self.bass = s[0] * 0.6 + s[1] * 0.4 }
    }
}

// MARK: - Swipe-to-skip feedback

final class TrackSwipe: ObservableObject {
    static let shared = TrackSwipe()
    /// +1 next, −1 previous; bumps `token` so the cover can slide.
    @Published private(set) var direction = 0
    @Published private(set) var token = 0
    func skip(_ d: Int) {
        Haptics.tick()
        direction = d
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { token += 1 }
        MusicController.shared.command(d > 0 ? "next track" : "previous track")
    }
}

/// Settings › Music: gestures, bars and lyrics.
struct MusicExtrasRow: View {
    @State private var bars = AudioLevels.shared.enabled
    @State private var gestures = UserDefaults.standard.object(forKey: "notchGestures") as? Bool ?? true
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Gestures").font(Theme.md(.semibold))
                    Text("Scroll down on the notch to open, up to close · swipe sideways on the player to skip").font(Theme.sm()).foregroundStyle(Theme.ink2)
                }
                Spacer()
                GlassSwitch(isOn: Binding(get: { gestures }, set: { gestures = $0; UserDefaults.standard.set($0, forKey: "notchGestures") }))
            }
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Bars follow the music").font(Theme.md(.semibold))
                    Text(CGPreflightScreenCaptureAccess() ? "Uses your Mac's sound (nothing is recorded or saved)" : "Needs Screen & System Audio Recording (same as screen recording)")
                        .font(Theme.sm()).foregroundStyle(Theme.ink2)
                }
                Spacer()
                if !CGPreflightScreenCaptureAccess() {
                    Button("Allow") { CGRequestScreenCaptureAccess() }.buttonStyle(SecondaryButtonStyle())
                }
                GlassSwitch(isOn: Binding(get: { bars }, set: { bars = $0; AudioLevels.shared.enabled = $0 }))
            }
        }
    }
}

/// Five synced lines; the current one is large and fills with colour as it's sung (karaoke).
struct BigLyrics: View {
    @ObservedObject var lyrics = LyricsStore.shared
    @ObservedObject var music = MusicController.shared
    @ObservedObject private var tint = Tint.shared

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20)) { _ in
            let t = music.shownPosition
            let i = lyrics.index(at: t)
            Group {
                switch lyrics.state {
                case .loading:
                    HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Finding lyrics…").foregroundStyle(Theme.ink2) }
                case .none, .idle:
                    VStack(spacing: 4) {
                        Image(systemName: "quote.bubble").font(.system(size: 20)).foregroundStyle(Theme.ink3)
                        Text("No lyrics for this song").foregroundStyle(Theme.ink2)
                    }
                case .ready:
                    if lyrics.lines.isEmpty, let p = lyrics.plain {
                        ScrollView(showsIndicators: false) {
                            Text(p).font(.system(size: 13)).foregroundStyle(Theme.ink).multilineTextAlignment(.center).frame(maxWidth: .infinity)
                        }
                    } else {
                        VStack(spacing: 5) {
                            ForEach(-2...2, id: \.self) { off in
                                lineView(index: (i ?? -1) + off, offset: off, t: t)
                            }
                        }
                        .animation(.spring(response: 0.5, dampingFraction: 0.86), value: i)
                    }
                }
            }
            .font(.system(size: 13))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private func lineView(index n: Int, offset: Int, t: Double) -> some View {
        let ok = lyrics.lines.indices.contains(n)
        let text = ok ? lyrics.lines[n].text : (offset == 0 ? "♪" : " ")
        if offset == 0, text == "♪" || text.trimmingCharacters(in: .whitespaces).isEmpty {
            // Instrumental break: a moving wave and three dots that fill as the next line gets close.
            let start = ok ? lyrics.lines[n].time : t
            let next = lyrics.lines.indices.contains(n + 1) ? lyrics.lines[n + 1].time : start + 6
            InstrumentalBreak(progress: max(0, min(1, (t - start) / max(next - start, 0.1))))
                .id(n)
                .transition(.opacity.combined(with: .scale(scale: 0.9)))
        } else if offset == 0 {
            // Karaoke fill from the line's start to the next line's start.
            let start = ok ? lyrics.lines[n].time : t
            let end = lyrics.lines.indices.contains(n + 1) ? lyrics.lines[n + 1].time : start + 4
            let p = max(0, min(1, (t - start) / max(end - start, 0.1)))
            Text(text)
                .font(.system(size: 21 * Appearance.shared.textScale, weight: .heavy, design: .rounded))
                .foregroundStyle(Theme.ink.opacity(0.35))
                .overlay {
                    GeometryReader { g in
                        Text(text)
                            .font(.system(size: 21 * Appearance.shared.textScale, weight: .heavy, design: .rounded))
                            .foregroundStyle(LinearGradient(colors: [.white, tint.color.opacity(0.95)], startPoint: .leading, endPoint: .trailing))
                            .frame(width: g.size.width, height: g.size.height)
                            .mask(alignment: .leading) { Rectangle().frame(width: g.size.width * p) }
                    }
                }
                .shadow(color: tint.color.opacity(0.45), radius: 10)
                .lineLimit(1).minimumScaleFactor(0.6)
                .multilineTextAlignment(.center)
                .id(n)
                .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .move(edge: .top).combined(with: .opacity)))
        } else {
            Text(text)
                .font(.system(size: abs(offset) == 1 ? 13.5 : 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.ink.opacity(abs(offset) == 1 ? 0.5 : 0.22))
                .lineLimit(1).blur(radius: abs(offset) == 2 ? 0.6 : 0)
                .id(n)
                .transition(.opacity)
        }
    }
}


/// Shown between sung lines: live bars (or a soft wave) and three dots counting down to the next line.
struct InstrumentalBreak: View {
    var progress: Double
    @ObservedObject private var tint = Tint.shared
    @ObservedObject private var audio = AudioLevels.shared
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            VStack(spacing: 8) {
                HStack(alignment: .center, spacing: 3) {
                    ForEach(0..<14, id: \.self) { i in
                        let live = audio.active ? CGFloat(audio.bands[i % 5]) : 0
                        let wave = CGFloat((sin(t * 4 + Double(i) * 0.55) + 1) / 2)
                        Capsule()
                            .fill(LinearGradient(colors: [tint.color, tint.color.opacity(0.45)], startPoint: .top, endPoint: .bottom))
                            .frame(width: 4, height: 5 + 22 * (audio.active ? max(live, wave * 0.25) : wave))
                    }
                }
                .frame(height: 28)
            }
        }
    }
}
