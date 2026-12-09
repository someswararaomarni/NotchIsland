import SwiftUI

/// "Mix" style: ticker line under the closed pill, a split bubble for the second live thing,
/// album art as the island's material, card-stack peeks and shape that follows the content.
enum Mix {
    static var on: Bool { Appearance.shared.style == .mix }
    static let tickerHeight: CGFloat = 17
    static let bubble: CGFloat = 30
}

/// What the closed island's second line says right now, or nil.
final class TickerFeed: ObservableObject {
    static let shared = TickerFeed()
    @Published private(set) var text: String?
    @Published private(set) var color: Color = .white
    private var timer: Timer?
    private var lastTitle = ""

    private init() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
    }

    private func tick() {
        guard Mix.on else { if text != nil { text = nil }; return }
        let music = MusicController.shared, live = ActivityCenter.shared
        var t: String? = nil, c = Tint.shared.color
        if let a = live.top, !a.finished {
            c = a.color
            if a.needsInput { t = a.subtitle.isEmpty ? "Waiting for you" : a.subtitle }
            else if !a.subtitle.isEmpty { t = a.subtitle }
        } else if music.playing {
            if music.title != lastTitle {
                lastTitle = music.title
                LyricsStore.shared.load(title: music.title, artist: music.artist, duration: music.duration)
            }
            let ly = LyricsStore.shared
            if let i = ly.index(at: music.shownPosition) {
                let s = ly.lines[i].text.trimmingCharacters(in: .whitespaces)
                t = s.isEmpty ? nil : "♪ " + s
            } else if !music.artist.isEmpty { t = music.artist }
        }
        if t != text { withAnimation(.easeInOut(duration: 0.25)) { text = t } }
        color = c
    }
}

struct TickerLine: View {
    @ObservedObject var feed = TickerFeed.shared
    var body: some View {
        if let t = feed.text {
            Text(t)
                .font(.system(size: 10.5 * Appearance.shared.textScale, weight: .medium))
                .foregroundStyle(feed.color.opacity(0.9))
                .lineLimit(1).truncationMode(.tail)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, alignment: .center)
                .frame(height: Mix.tickerHeight, alignment: .top)
                .id(t)
                .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
        }
    }
}

/// A separate small black bubble beside the island for the second live thing (iPhone-style split).
struct SplitBubble: View {
    let activity: LiveActivity
    var body: some View {
        ActivityGlyph(activity: activity, size: 18)
            .frame(width: Mix.bubble, height: Mix.bubble)
            .background(Color.black, in: UnevenRoundedRectangle(bottomLeadingRadius: Mix.bubble / 2, bottomTrailingRadius: Mix.bubble / 2))
            .shadow(color: activity.color.opacity(0.35), radius: 6, y: 3)
    }
}

/// Blurred album art used as the open island's material.
struct AlbumSkin: View {
    @ObservedObject var music = MusicController.shared
    var body: some View {
        if music.playing, music.artworkURL != nil {
            Artwork(url: music.artworkURL, size: 760, radius: 0, site: music.site)
                .blur(radius: 46)
                .saturation(1.3)
                .opacity(0.55)
                .overlay(LinearGradient(colors: [.black, .black.opacity(0.45), .black.opacity(0.6)],
                                        startPoint: .top, endPoint: .bottom))
                .transition(.opacity)
                .allowsHitTesting(false)
        }
    }
}

/// Cards peeking under the open island when more than one thing is live.
struct StackPeek: View {
    let count: Int
    let width: CGFloat
    var body: some View {
        ZStack(alignment: .top) {
            if count > 2 {
                UnevenRoundedRectangle(bottomLeadingRadius: 20, bottomTrailingRadius: 20)
                    .fill(Color(white: 0.09)).frame(width: width - 70, height: 20).offset(y: 9)
            }
            UnevenRoundedRectangle(bottomLeadingRadius: 22, bottomTrailingRadius: 22)
                .fill(Color(white: 0.05)).frame(width: width - 36, height: 20)
        }
        .frame(height: 30, alignment: .top)
        .allowsHitTesting(false)
    }
}
