import AppKit
import Sparkle

/// Updates from the GitHub releases through Sparkle: checks once a day on its own and asks before installing
/// (never silent). Every update must carry a valid EdDSA signature for `SUPublicEDKey` in Info.plist.
/// Inactive when the app runs without a packaged Info.plist carrying the feed and key (swift run, or a build
/// made before the signing key existed), so a development build never replaces itself.
@MainActor
final class Updater: NSObject, ObservableObject, SPUUpdaterDelegate {
    static let shared = Updater()
    
    private var controller: SPUStandardUpdaterController?
    private var observation: NSKeyValueObservation?
    @Published private(set) var canCheck = false
    /// Set when a check (scheduled or by hand) found a newer release.
    @Published private(set) var newVersion: String?
    
    private override init() {
        super.init()
        let info = Bundle.main.infoDictionary ?? [:]
        guard info["SUFeedURL"] is String, info["SUPublicEDKey"] is String else { return }
        let c = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
        controller = c
        canCheck = c.updater.canCheckForUpdates
        observation = c.updater.observe(\.canCheckForUpdates, options: [.new]) { [weak self] updater, _ in
            let can = updater.canCheckForUpdates
            Task { @MainActor in self?.canCheck = can }
        }
    }
    
    var isAvailable: Bool { controller != nil }
    
    func checkForUpdates() { controller?.checkForUpdates(nil) }
    
    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        newVersion = item.displayVersionString
    }
    
    func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        newVersion = nil
    }
    
    /// "Skip this version": Sparkle will not offer it again, so the notice goes away.
    func updater(_ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice,
                 forUpdate updateItem: SUAppcastItem, state: SPUUserUpdateState) {
        if choice == .skip, state.stage != .installing { newVersion = nil }
    }
}
