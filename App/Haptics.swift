import AppKit

/// Trackpad haptics (Force Touch trackpads; felt while a finger rests on the trackpad).
enum Haptics {
    private static let key = "hapticsEnabled"
    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    /// Light tick: a card snapping into place, a chip tapped.
    static func tick() { perform(.generic) }
    /// Gentle bump: the island opening.
    static func bump() {
        perform(.levelChange)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.07) { perform(.generic) }
    }
    /// Firm double tap: something needs you.
    static func alert() {
        perform(.generic)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { perform(.generic) }
    }

    /// Three short taps: something went wrong.
    static func triple() {
        for i in 0..<3 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1 * Double(i)) { perform(.generic) } }
    }

    private static func perform(_ pattern: NSHapticFeedbackManager.FeedbackPattern) {
        guard enabled else { return }
        // .now plays even when NotchIsland isn't the active app (the island never activates it).
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }
}
