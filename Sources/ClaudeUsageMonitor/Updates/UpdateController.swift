import AppKit
import Combine
import Sparkle

/// Owns the Sparkle updater for the app's lifetime and exposes the bits Settings binds to.
///
/// The app is an `LSUIElement` agent with no Dock icon or main window, so scheduled update
/// alerts would otherwise pop up over whatever the user is doing. Opting into Sparkle's
/// "gentle reminders" lets it hold back a scheduled alert until the app is next activated.
final class UpdateController: NSObject, ObservableObject, SPUStandardUserDriverDelegate {
    @Published private(set) var canCheckForUpdates = false

    private var controller: SPUStandardUpdaterController!
    private var cancellables = Set<AnyCancellable>()

    override init() {
        super.init()
        controller = SPUStandardUpdaterController(
            startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self)
        controller.updater.publisher(for: \.canCheckForUpdates)
            .receive(on: DispatchQueue.main)
            .assign(to: \.canCheckForUpdates, on: self)
            .store(in: &cancellables)
    }

    var automaticallyChecksForUpdates: Bool {
        get { controller.updater.automaticallyChecksForUpdates }
        set {
            objectWillChange.send()
            controller.updater.automaticallyChecksForUpdates = newValue
        }
    }

    func checkForUpdates() {
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
    }

    // MARK: - SPUStandardUserDriverDelegate

    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        // Sparkle is about to show its window: bring the agent app forward so it isn't
        // left behind other apps' windows.
        if handleShowingUpdate {
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}
