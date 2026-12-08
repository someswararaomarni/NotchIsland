import AppKit
import SwiftUI
import Sparkle

/// In-app updates with Sparkle (EdDSA-signed appcast on GitHub).
/// Scheduled checks are shown as an island live activity ("gentle reminders") instead of a pop-up window.
final class Updater: NSObject, ObservableObject, SPUStandardUserDriverDelegate, SPUUpdaterDelegate {
    static let shared = Updater()
    static let activityID = "update"

    private var controller: SPUStandardUpdaterController!
    @Published private(set) var available: String?      // version waiting to be installed
    @Published var autoCheck: Bool = true {
        didSet { controller?.updater.automaticallyChecksForUpdates = autoCheck }
    }

    var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?" }

    override init() {
        super.init()
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
        autoCheck = controller.updater.automaticallyChecksForUpdates
    }

    /// Opens Sparkle's window: release notes, download, install and relaunch.
    func checkNow() {
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
    }

    // MARK: Gentle reminders → island

    var supportsGentleScheduledUpdateReminders: Bool { true }

    /// Background check found an update: show it in the island instead of popping a window.
    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        false
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        guard !handleShowingUpdate else { return }
        DispatchQueue.main.async {
            self.available = update.displayVersionString
            var a = LiveActivity(id: Self.activityID, kind: .custom,
                                 title: "Update available: NotchIsland \(update.displayVersionString)",
                                 subtitle: "You have \(self.version). Your settings and permissions stay as they are.",
                                 icon: "arrow.down.circle.fill", color: Theme.accent)
            a.needsInput = true
            ActivityCenter.shared.upsert(a)
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { ActivityCenter.shared.update(Self.activityID) { $0.needsInput = false } }
        }
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        DispatchQueue.main.async { ActivityCenter.shared.remove(Self.activityID) }
    }

    func standardUserDriverWillFinishUpdateSession() {
        DispatchQueue.main.async { self.available = nil }
    }

    /// Same as the daily scheduled check (results go to the island).
    func checkInBackground() { controller.updater.checkForUpdatesInBackground() }

    func later() {
        ActivityCenter.shared.remove(Self.activityID)
    }
}

/// Controls › Updates row.
struct UpdatesRow: View {
    @ObservedObject var updater = Updater.shared
    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Updates").font(.system(size: 13, weight: .bold))
                Text(updater.available.map { "Version \($0) is ready to install" } ?? "NotchIsland \(updater.version) · checks daily")
                    .font(.system(size: 11)).foregroundStyle(updater.available == nil ? Theme.secondary : Theme.accent)
            }
            Spacer()
            HStack(spacing: 6) {
                Text("Auto").font(.system(size: 10)).foregroundStyle(Theme.secondary)
                GlassSwitch(isOn: $updater.autoCheck)
            }
            Button(updater.available == nil ? "Check now" : "Update") { updater.checkNow() }
                .buttonStyle(PillButtonStyle(fill: updater.available == nil ? Theme.cardHi : Theme.accent))
        }
    }
}
