import AppKit
import SwiftUI
import CoreImage

/// The adaptive accent colour: follows the active task, else the album art, else the music source.
final class Tint: ObservableObject {
    static let shared = Tint()
    static let fallback = Color(red: 0.04, green: 0.52, blue: 1.0)      // #0a84ff
    static let claude = Color(red: 0.85, green: 0.47, blue: 0.34)       // #d97757
    static let antigravity = Color(red: 0.35, green: 0.58, blue: 1.0)   // #5994ff
    static let update = Color(red: 0.19, green: 0.82, blue: 0.35)       // green

    @Published private(set) var color: Color = Tint.fallback
    private var artCache: [URL: Color] = [:]
    private var loading: Set<URL> = []
    private var timer: Timer?

    private init() {
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.update() }
    }

    /// Black or white, whichever reads better on the accent.
    var onAccent: Color { color.isLight ? .black : .white }

    private func update() {
        let next = compute()
        if next != color { withAnimation(.easeInOut(duration: 0.6)) { color = next } }
    }

    private func compute() -> Color {
        if let a = ActivityCenter.shared.top, !a.finished {
            if a.kind == .agent, (a.id + a.title).localizedCaseInsensitiveContains("claude") { return Self.claude }
            if a.kind == .agent, a.id.hasPrefix("agy-") { return Self.antigravity }
            return a.color
        }
        let m = MusicController.shared
        guard !m.title.isEmpty else { return Updater.shared.available != nil ? Self.update : Self.fallback }
        if let url = m.artworkURL {
            if let c = artCache[url] { return c }
            loadArt(url)
        }
        switch m.app {
        case "Spotify": return Color(red: 0.12, green: 0.84, blue: 0.38)
        case "Music": return Color(red: 0.98, green: 0.24, blue: 0.35)
        case "YouTube", "YT Music", "Netflix": return Color(red: 1.0, green: 0.2, blue: 0.2)
        default: return Self.fallback
        }
    }

    private func loadArt(_ url: URL) {
        guard !loading.contains(url) else { return }
        loading.insert(url)
        URLSession.shared.dataTask(with: url) { data, _, _ in
            let c = data.flatMap(Self.dominant)
            DispatchQueue.main.async {
                self.loading.remove(url)
                if let c { self.artCache[url] = c; self.update() }
            }
        }.resume()
    }

    /// Average colour of the image, pushed to a vivid, readable accent.
    static func dominant(_ data: Data) -> Color? {
        guard let ci = CIImage(data: data),
              let f = CIFilter(name: "CIAreaAverage",
                               parameters: [kCIInputImageKey: ci, kCIInputExtentKey: CIVector(cgRect: ci.extent)]),
              let out = f.outputImage else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        CIContext().render(out, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        let ns = NSColor(red: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ns.usingColorSpace(.deviceRGB)?.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        if s < 0.12 { return fallback }   // grey covers → keep the default blue
        return Color(hue: h, saturation: min(max(s * 1.4, 0.55), 0.9), brightness: min(max(b * 1.3, 0.8), 0.98))
    }
}

extension Color {
    var isLight: Bool {
        guard let c = NSColor(self).usingColorSpace(.deviceRGB) else { return false }
        return 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent > 0.62
    }
}
