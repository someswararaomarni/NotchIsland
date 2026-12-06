import AppKit
import ScreenCaptureKit

enum RecordArea: String, CaseIterable, Identifiable {
    case full = "Full screen", area = "Area", window = "Window"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .full: return "rectangle.inset.filled"
        case .area: return "rectangle.dashed"
        case .window: return "macwindow"
        }
    }
}

enum RecordQuality: Int, CaseIterable, Identifiable {
    case p720 = 720, p1080 = 1080, p1440 = 1440, p2160 = 2160
    var id: Int { rawValue }
    var label: String { self == .p2160 ? "4K" : "\(rawValue)p" }
}

/// Screen recording with ScreenCaptureKit (macOS 15+: built-in file output and microphone capture).
final class ScreenRecorder: NSObject, ObservableObject {
    static let shared = ScreenRecorder()

    @Published var area: RecordArea = .full
    @Published var quality: RecordQuality = .p1080
    @Published var systemAudio = true
    @Published var microphone = false
    @Published private(set) var isRecording = false
    @Published private(set) var startedAt: Date?
    @Published var lastError: String?

    let folder: URL = {
        let f = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies/NotchIsland", isDirectory: true)
        try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        return f
    }()

    private var stream: SCStream?
    private var output: AnyObject?          // SCRecordingOutput (macOS 15)
    private var outputURL: URL?
    private var ticker: Timer?
    private var selector: AreaSelector?
    static let activityID = "recording"

    var supported: Bool { if #available(macOS 15.0, *) { return true } else { return false } }

    // MARK: Start / stop

    func start() {
        guard supported else { lastError = "Screen recording needs macOS 15 or later."; return }
        guard !isRecording else { return }
        lastError = nil
        switch area {
        case .full:
            Task { await begin(rect: nil, window: nil) }
        case .area:
            selector = AreaSelector { [weak self] rect in
                self?.selector = nil
                guard let rect else { return }
                Task { await self?.begin(rect: rect, window: nil) }
            }
            selector?.show()
        case .window:
            if #available(macOS 15.0, *) { WindowPicker.shared.pick { [weak self] filter in
                guard let filter else { return }
                Task { await self?.begin(rect: nil, window: filter) }
            } }
        }
    }

    func stop() {
        guard let stream else { return }
        Task {
            try? await stream.stopCapture()
            await MainActor.run { self.finish() }
        }
    }

    // MARK: Internals

    /// `rect` is in global screen points (bottom-left origin, AppKit). `window` is a picked filter.
    private func begin(rect: NSRect?, window: SCContentFilter?) async {
        guard #available(macOS 15.0, *) else { return }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let screen = rect.flatMap { r in NSScreen.screens.first { $0.frame.intersects(r) } }
                ?? NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main!
            let displayID = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            guard let display = content.displays.first(where: { $0.displayID == displayID }) ?? content.displays.first else {
                throw NSError(domain: "NotchIsland", code: 1, userInfo: [NSLocalizedDescriptionKey: "No display found"])
            }
            // Keep the island itself out of the recording.
            let own = content.windows.filter { $0.owningApplication?.bundleIdentifier == Bundle.main.bundleIdentifier }
            let filter = window ?? SCContentFilter(display: display, excludingWindows: own)

            let config = SCStreamConfiguration()
            let scale = screen.backingScaleFactor
            var size: CGSize
            if let rect {
                // Display-local, top-left origin, in points.
                let local = CGRect(x: rect.minX - screen.frame.minX,
                                   y: screen.frame.maxY - rect.maxY,
                                   width: rect.width, height: rect.height)
                config.sourceRect = local
                size = CGSize(width: rect.width * scale, height: rect.height * scale)
            } else if window != nil {
                let r = filter.contentRect
                size = CGSize(width: r.width * CGFloat(filter.pointPixelScale), height: r.height * CGFloat(filter.pointPixelScale))
            } else {
                size = CGSize(width: CGFloat(display.width) * scale, height: CGFloat(display.height) * scale)
            }
            // Fit to the chosen quality (never upscale).
            let target = CGFloat(quality.rawValue)
            if size.height > target { size = CGSize(width: size.width * target / size.height, height: target) }
            config.width = Int(size.width) / 2 * 2
            config.height = Int(size.height) / 2 * 2
            config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
            config.showsCursor = true
            config.capturesAudio = systemAudio
            config.excludesCurrentProcessAudio = true
            config.captureMicrophone = microphone

            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let url = folder.appendingPathComponent("Recording \(stamp).mp4")
            let rc = SCRecordingOutputConfiguration()
            rc.outputURL = url
            rc.outputFileType = .mp4
            rc.videoCodecType = .h264
            let out = SCRecordingOutput(configuration: rc, delegate: self)

            let s = SCStream(filter: filter, configuration: config, delegate: self)
            try s.addRecordingOutput(out)
            try await s.startCapture()

            await MainActor.run {
                self.stream = s; self.output = out; self.outputURL = url
                self.isRecording = true; self.startedAt = Date()
                self.publishActivity()
                self.ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.publishActivity() }
                Haptics.bump()
            }
        } catch {
            await MainActor.run { self.lastError = error.localizedDescription }
        }
    }

    private func publishActivity() {
        let t = Int(Date().timeIntervalSince(startedAt ?? Date()))
        let audio = [systemAudio ? "System" : nil, microphone ? "Mic" : nil].compactMap { $0 }.joined(separator: " + ")
        ActivityCenter.shared.upsert(LiveActivity(
            id: Self.activityID, kind: .custom, title: "Recording",
            subtitle: String(format: "%d:%02d · %@ · %@", t / 60, t % 60, quality.label, audio.isEmpty ? "No audio" : audio),
            icon: "record.circle.fill", color: Theme.red))
    }

    private func finish() {
        ticker?.invalidate(); ticker = nil
        stream = nil; output = nil
        isRecording = false
        let url = outputURL
        startedAt = nil
        var a = LiveActivity(id: Self.activityID, kind: .custom, title: "Recording saved",
                             subtitle: url?.lastPathComponent ?? "", icon: "checkmark", color: Theme.green)
        a.finished = true
        a.fileURL = url
        ActivityCenter.shared.upsert(a)
        Haptics.tick()
    }
}

extension ScreenRecorder: SCStreamDelegate {
    func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async {
            self.lastError = error.localizedDescription
            if self.isRecording { self.finish() }
        }
    }
}

@available(macOS 15.0, *)
extension ScreenRecorder: SCRecordingOutputDelegate {
    func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        DispatchQueue.main.async { self.lastError = error.localizedDescription }
    }
}

// MARK: - Window picker (system UI)

@available(macOS 15.0, *)
final class WindowPicker: NSObject, SCContentSharingPickerObserver {
    static let shared = WindowPicker()
    private var completion: ((SCContentFilter?) -> Void)?

    func pick(_ completion: @escaping (SCContentFilter?) -> Void) {
        self.completion = completion
        let picker = SCContentSharingPicker.shared
        var cfg = SCContentSharingPickerConfiguration()
        cfg.allowedPickerModes = [.singleWindow]
        picker.defaultConfiguration = cfg
        picker.add(self)
        picker.isActive = true
        picker.present(using: .window)
    }

    private func done(_ f: SCContentFilter?) {
        let picker = SCContentSharingPicker.shared
        picker.remove(self)
        picker.isActive = false
        let c = completion; completion = nil
        DispatchQueue.main.async { c?(f) }
    }

    func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) { done(nil) }
    func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) { done(filter) }
    func contentSharingPickerStartDidFailWithError(_ error: Error) { done(nil) }
}

// MARK: - Drag-to-select area overlay

final class AreaSelector {
    private var windows: [NSWindow] = []
    private let completion: (NSRect?) -> Void

    init(completion: @escaping (NSRect?) -> Void) { self.completion = completion }

    func show() {
        for screen in NSScreen.screens {
            let w = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.level = .screenSaver
            w.isOpaque = false
            w.backgroundColor = .clear
            w.ignoresMouseEvents = false
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            let v = SelectionView(frame: NSRect(origin: .zero, size: screen.frame.size))
            v.onDone = { [weak self] rect in
                guard let self else { return }
                let global = rect.map { NSRect(x: $0.minX + screen.frame.minX, y: $0.minY + screen.frame.minY,
                                               width: $0.width, height: $0.height) }
                self.close()
                self.completion(global)
            }
            w.contentView = v
            w.makeKeyAndOrderFront(nil)
            w.makeFirstResponder(v)
            windows.append(w)
        }
        NSApp.activate(ignoringOtherApps: true)
        NSCursor.crosshair.push()
    }

    private func close() {
        NSCursor.pop()
        windows.forEach { $0.orderOut(nil) }
        windows.removeAll()
    }

    final class SelectionView: NSView {
        var onDone: ((NSRect?) -> Void)?
        private var start: NSPoint?
        private var current: NSRect?

        override var acceptsFirstResponder: Bool { true }

        override func draw(_ dirtyRect: NSRect) {
            NSColor.black.withAlphaComponent(0.35).setFill()
            bounds.fill()
            guard let r = current else {
                let hint = "Drag to choose the area to record · Esc to cancel" as NSString
                let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 15, weight: .semibold),
                                                            .foregroundColor: NSColor.white]
                let size = hint.size(withAttributes: attrs)
                hint.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY), withAttributes: attrs)
                return
            }
            NSColor.clear.setFill()
            r.fill(using: .copy)
            NSColor.systemRed.setStroke()
            let path = NSBezierPath(rect: r); path.lineWidth = 2; path.stroke()
            let label = "\(Int(r.width)) × \(Int(r.height))" as NSString
            label.draw(at: NSPoint(x: r.minX + 6, y: r.maxY + 6),
                       withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
                                        .foregroundColor: NSColor.white])
        }

        override func mouseDown(with e: NSEvent) { start = convert(e.locationInWindow, from: nil) }
        override func mouseDragged(with e: NSEvent) {
            guard let s = start else { return }
            let p = convert(e.locationInWindow, from: nil)
            current = NSRect(x: min(s.x, p.x), y: min(s.y, p.y), width: abs(p.x - s.x), height: abs(p.y - s.y))
            needsDisplay = true
        }
        override func mouseUp(with e: NSEvent) {
            if let r = current, r.width > 20, r.height > 20 { onDone?(r) } else { current = nil; needsDisplay = true }
        }
        override func keyDown(with e: NSEvent) { if e.keyCode == 53 { onDone?(nil) } }
    }
}
