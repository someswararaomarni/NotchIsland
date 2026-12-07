import AppKit
import ScreenCaptureKit
import ApplicationServices

/// Scrolling screenshot: select an area, auto-scroll it, stitch the slices into one tall image.
final class ScrollCapture {
    static let shared = ScrollCapture()
    static let activityID = "scrollcap"
    static let maxSlices = 20

    private(set) var running = false
    private var stopRequested = false
    private var selector: AreaSelector?
    private var escMonitor: Any?

    // MARK: Start / stop

    func start() {
        guard !running else { return }
        // Posting scroll events needs Accessibility.
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        guard AXIsProcessTrustedWithOptions(opts) else {
            publish("Allow Accessibility, then try again", progress: nil, finished: true)
            return
        }
        selector = AreaSelector { [weak self] rect in
            self?.selector = nil
            guard let rect else { return }
            Task { await self?.run(rect) }
        }
        selector?.show()
    }

    func stop() { stopRequested = true }

    // MARK: Capture loop

    private func run(_ rect: NSRect) async {
        running = true
        stopRequested = false
        await MainActor.run {
            escMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in
                if e.keyCode == 53 { self?.stop() }   // Esc
            }
        }
        defer {
            running = false
            DispatchQueue.main.async {
                if let m = self.escMonitor { NSEvent.removeMonitor(m); self.escMonitor = nil }
            }
        }

        guard let screen = NSScreen.screens.first(where: { $0.frame.intersects(rect) }) else { return }
        // Point to scroll at: the centre of the selection (CoreGraphics coordinates, top-left origin).
        let mainH = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let center = CGPoint(x: rect.midX, y: mainH - rect.midY)
        CGWarpMouseCursorPosition(center)
        try? await Task.sleep(nanoseconds: 150_000_000)

        var stitcher: Stitcher?
        var stillCount = 0
        for i in 0..<Self.maxSlices {
            if stopRequested { break }
            guard let img = await Self.capture(rect, on: screen) else { break }
            if stitcher == nil {
                stitcher = Stitcher(first: img)
            } else {
                let moved = stitcher!.add(img)
                stillCount = moved ? 0 : stillCount + 1
                if stillCount >= 2 { break }          // reached the bottom
            }
            publish("Capturing… \(i + 1) screen\(i == 0 ? "" : "s")",
                    progress: Double(i + 1) / Double(Self.maxSlices), finished: false)
            // Scroll by ~70% of the visible height (in points), in small steps so lazy pages keep up.
            let total = Int(rect.height * 0.7)
            for _ in 0..<4 {
                Self.scroll(by: -total / 4, at: center)
                try? await Task.sleep(nanoseconds: 40_000_000)
            }
            try? await Task.sleep(nanoseconds: 380_000_000)   // let the page settle / load
        }

        guard let result = stitcher?.render() else {
            publish("Scrolling capture failed", progress: nil, finished: true)
            return
        }
        await MainActor.run { self.save(result) }
    }

    private static func scroll(by pixels: Int, at point: CGPoint) {
        guard let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                              wheel1: Int32(pixels), wheel2: 0, wheel3: 0) else { return }
        e.location = point
        e.post(tap: .cghidEventTap)
    }

    /// One slice of the selection, without the island's own windows.
    private static func capture(_ rect: NSRect, on screen: NSScreen) async -> CGImage? {
        guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) else { return nil }
        let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        guard let display = content.displays.first(where: { $0.displayID == id }) else { return nil }
        let own = content.windows.filter { $0.owningApplication?.bundleIdentifier == Bundle.main.bundleIdentifier }
        let filter = SCContentFilter(display: display, excludingWindows: own)
        let cfg = SCStreamConfiguration()
        let scale = screen.backingScaleFactor
        cfg.sourceRect = CGRect(x: rect.minX - screen.frame.minX, y: screen.frame.maxY - rect.maxY,
                                width: rect.width, height: rect.height)
        cfg.width = Int(rect.width * scale)
        cfg.height = Int(rect.height * scale)
        cfg.showsCursor = false
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
    }

    private func save(_ image: CGImage) {
        let rep = NSBitmapImageRep(cgImage: image)
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let url = ScreenshotStore.shared.folder.appendingPathComponent("Scrolling \(stamp).png")
        try? png.write(to: url)
        ScreenshotStore.copy(url)
        ScreenshotStore.shared.reload()
        var a = LiveActivity(id: Self.activityID, kind: .custom, title: "Scrolling capture saved",
                             subtitle: "\(image.width)×\(image.height) · copied", icon: "checkmark", color: Theme.green)
        a.finished = true
        a.fileURL = url
        ActivityCenter.shared.upsert(a)
        Haptics.tick()
        EditorWindow.show(url)
    }

    private func publish(_ title: String, progress: Double?, finished: Bool) {
        DispatchQueue.main.async {
            var a = LiveActivity(id: Self.activityID, kind: .custom, title: title,
                                 subtitle: finished ? "" : "Esc or Stop to finish", icon: "arrow.down.to.line",
                                 color: finished ? Theme.orange : Theme.accent)
            a.progress = progress
            a.finished = finished
            ActivityCenter.shared.upsert(a)
        }
    }
}

// MARK: - Stitching

/// Joins slices by matching rows. Fixed headers/footers (rows that don't move) are kept once.
struct Stitcher {
    private var slices: [(image: CGImage, from: Int, to: Int)] = []   // rows of each slice to keep
    private var lastRows: [UInt64]
    private var header = 0, footer = 0
    private let width: Int, height: Int
    private let first: CGImage
    private var last: CGImage

    init(first: CGImage) {
        self.first = first
        self.last = first
        width = first.width
        height = first.height
        lastRows = Stitcher.rowHashes(first)
    }

    /// Adds a slice. Returns false when the content didn't move (end of page).
    mutating func add(_ img: CGImage) -> Bool {
        guard img.width == width, img.height == height else { return false }
        let rows = Stitcher.rowHashes(img)
        if rows == lastRows { return false }

        // Fixed header/footer: rows identical in the same place (capped at 30% each).
        let cap = height * 3 / 10
        var top = 0
        while top < cap && rows[top] == lastRows[top] { top += 1 }
        var bottom = 0
        while bottom < cap && rows[height - 1 - bottom] == lastRows[height - 1 - bottom] { bottom += 1 }
        if slices.isEmpty { header = top; footer = bottom }

        // Find the shift s (in rows) where the new slice's top matches the old slice lower down.
        let lo = header, hi = height - footer
        let region = hi - lo
        guard region > 40 else { return false }
        var best = 0, bestScore = 0.0
        let minOverlap = max(20, region / 8)
        for s in 1..<(region - minOverlap) {
            var match = 0, informative = 0
            var i = lo
            while i + s < hi {
                // Skip flat rows (blank background matches everywhere).
                if rows[i] != rows[max(lo, i - 1)] {
                    informative += 1
                    if lastRows[i + s] == rows[i] { match += 1 }
                }
                i += 2
            }
            guard informative > 8 else { continue }
            let score = Double(match) / Double(informative)
            if score > bestScore { bestScore = score; best = s }
            if score > 0.985 { break }   // first near-perfect shift is the right one
        }
        guard best > 0, bestScore > 0.75 else { return false }

        // New content = the last `best` rows of the body.
        slices.append((img, hi - best, hi))
        lastRows = rows
        last = img
        return true
    }

    func render() -> CGImage? {
        let body = slices.reduce(0) { $0 + ($1.to - $1.from) }
        let totalH = height + body
        guard let ctx = CGContext(data: nil, width: width, height: totalH, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        // CoreGraphics draws bottom-up; y measured from the top here, converted when drawing.
        func draw(_ img: CGImage, rows from: Int, _ to: Int, atTop y: Int) {
            guard to > from, let part = img.cropping(to: CGRect(x: 0, y: from, width: width, height: to - from)) else { return }
            ctx.draw(part, in: CGRect(x: 0, y: totalH - y - (to - from), width: width, height: to - from))
        }
        // First slice without its footer, then each new body part, then the footer from the last slice.
        draw(first, rows: 0, height - footer, atTop: 0)
        var y = height - footer
        for s in slices {
            draw(s.image, rows: s.from, s.to, atTop: y)
            y += s.to - s.from
        }
        draw(last, rows: height - footer, height, atTop: y)
        return ctx.makeImage()
    }

    /// One hash per row, sampling every 4th pixel (fast and tolerant enough for screenshots).
    static func rowHashes(_ img: CGImage) -> [UInt64] {
        let w = img.width, h = img.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let data = ctx.data else { return [] }
        let p = data.bindMemory(to: UInt8.self, capacity: w * h * 4)
        var out = [UInt64](repeating: 0, count: h)
        for row in 0..<h {
            // Bitmap memory is top-down for CGContext-created buffers.
            var hash: UInt64 = 1469598103934665603
            let base = row * w * 4
            var x = 0
            while x < w {
                let o = base + x * 4
                // Drop the lowest bits so tiny anti-aliasing differences don't break matches.
                hash = (hash ^ UInt64(p[o] >> 2)) &* 1099511628211
                hash = (hash ^ UInt64(p[o + 1] >> 2)) &* 1099511628211
                hash = (hash ^ UInt64(p[o + 2] >> 2)) &* 1099511628211
                x += 4
            }
            out[row] = hash
        }
        return out
    }
}
