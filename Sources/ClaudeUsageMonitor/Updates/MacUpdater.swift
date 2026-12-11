// Updates for the Developer ID copy of Claude Usage Monitor, through Sparkle
// (scripts/release-mac-update.sh makes them). The feed is SUFeedURL, one
// fixed address of the app's publisher — updates.markrwatts.com — built into
// every copy. Each zip is signed with the EdDSA key whose public half is
// SUPublicEDKey in Info.plist; Sparkle refuses any update that doesn't
// verify, whoever served it, so the feed needs no sign-in of its own.
//
// A menu bar app rarely quits, so an update that waited for quit could wait
// until the next logout. Once one has downloaded it installs at once and the
// app relaunches; the session cookie is in the Keychain, so it stays signed in.
//
// Ported from macOS-SMB-Mounter (MAC-APP-UPDATES-PATTERN.md), for macOS 13:
// NSApp.activate() is macOS 14, so this uses activate(ignoringOtherApps:).
//
// Each update's notes (approved when it was released) ride in the appcast.
// Sparkle shows them in its update window; when an update installs by
// itself there's no window, so they're kept from the check that found it
// and shown as What's New the first time the new version opens.
//
// Off in Debug builds (they'd always be "older" than a release), in a build
// without the update key, and in a copy with an App Store receipt.

import AppKit
import Combine
import Foundation
import Sparkle

@MainActor
final class MacUpdater: ObservableObject {
    static let shared = MacUpdater()

    /// False while a check is already running, or in a build that doesn't
    /// update itself — what the menu item follows.
    @Published private(set) var canCheckForUpdates = false

    /// The notes of the update this copy just became, once, after it
    /// installs; set to nil when the window is closed, which forgets them.
    @Published var whatsNew: UpdateNotes? {
        didSet { if whatsNew == nil { UpdateNotes.forget() } }
    }

    private let feed: Feed
    private let controller: SPUStandardUpdaterController?
    private var subscriptions: Set<AnyCancellable> = []

    var updater: SPUUpdater? { controller?.updater }

    private init() {
        let feed = Feed()
        self.feed = feed
        controller = Self.updatesItself
            ? SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: feed, userDriverDelegate: feed)
            : nil
    }

    private final class Feed: NSObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
        /// Keeps the notes of everything newer than this copy whenever a
        /// check reads the appcast, so they're at hand after an install.
        func updater(_ updater: SPUUpdater, didFinishLoading appcast: SUAppcast) {
            UpdateNotes(newerThanRunningIn: appcast)?.remember()
        }

        /// A downloaded update installs now and relaunches, rather than on a
        /// quit that may not come for weeks.
        func updater(_ updater: SPUUpdater,
                     willInstallUpdateOnQuit item: SUAppcastItem,
                     immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
            immediateInstallHandler()
            return true
        }

        /// A menu bar app: Sparkle shouldn't pull a scheduled update's window
        /// in front of whatever the user is doing.
        var supportsGentleScheduledUpdateReminders: Bool { true }
    }

    /// A Developer ID release: not Debug, built with the update key
    /// (SPARKLE_PUBLIC_ED_KEY in project.yml), and no App Store receipt.
    private static var updatesItself: Bool {
        #if DEBUG
        return false
        #else
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String
        guard let key, !key.isEmpty else { return false }
        guard let receipt = Bundle.main.appStoreReceiptURL else { return true }
        return !FileManager.default.fileExists(atPath: receipt.path)
        #endif
    }

    /// Called once, at launch.
    func start() {
        guard let controller else { return }
        // Assigned only when there's something: nil would forget notes
        // still waiting for a newer build to install.
        if let notes = UpdateNotes.forRunningVersion() {
            whatsNew = notes
            WhatsNewWindow.show(notes) { [weak self] in self?.whatsNew = nil }
        }
        controller.startUpdater()
        controller.updater.publisher(for: \.canCheckForUpdates)
            .receive(on: RunLoop.main)
            .sink { [weak self] can in self?.canCheckForUpdates = can }
            .store(in: &subscriptions)
    }

    func checkForUpdates() {
        NSApp.activate(ignoringOtherApps: true)    // a menu bar app: bring Sparkle's window forward
        controller?.checkForUpdates(nil)
    }

    /// Sparkle's own two preferences, kept in the app's defaults. Both start
    /// on (SUEnableAutomaticChecks and SUAutomaticallyUpdate in Info.plist).
    var checksAutomatically: Bool {
        get { updater?.automaticallyChecksForUpdates ?? false }
        set { objectWillChange.send(); updater?.automaticallyChecksForUpdates = newValue }
    }

    var installsAutomatically: Bool {
        get { updater?.automaticallyDownloadsUpdates ?? false }
        set { objectWillChange.send(); updater?.automaticallyDownloadsUpdates = newValue }
    }
}

/// Release notes for one or more updates, as the appcast carries them:
/// an HTML fragment per item (scripts/release-mac-update.sh writes them).
struct UpdateNotes: Codable, Identifiable, Equatable {
    struct Release: Codable, Equatable {
        let version: String
        let html: String
    }

    /// The build these notes lead up to: shown only once that's running.
    let build: String
    /// Newest first.
    let releases: [Release]

    var id: String { build }

    private static let defaultsKey = "claudeusagemonitor.updates.pendingNotes"
    private static var runningBuild: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    }

    /// Every item newer than this copy, so a Mac that skipped a release
    /// still hears what was in it. Nil when nothing newer has notes.
    init?(newerThanRunningIn appcast: SUAppcast) {
        let comparator = SUStandardVersionComparator.default
        let running = Self.runningBuild
        let newer = appcast.items
            .filter { comparator.compareVersion($0.versionString, toVersion: running) == .orderedDescending }
            .sorted { comparator.compareVersion($0.versionString, toVersion: $1.versionString) == .orderedDescending }
        guard let newest = newer.first else { return nil }
        let releases = newer.compactMap { item -> Release? in
            guard let html = item.itemDescription, !html.isEmpty,
                  item.itemDescriptionFormat != "plain-text" else { return nil }
            return Release(version: "\(item.displayVersionString) (\(item.versionString))", html: html)
        }
        guard !releases.isEmpty else { return nil }
        self.build = newest.versionString
        self.releases = releases
    }

    func remember() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        UserDefaults.standard.set(data, forKey: Self.defaultsKey)
    }

    static func forget() {
        UserDefaults.standard.removeObject(forKey: defaultsKey)
    }

    /// The kept notes if this copy is the build they lead up to. Notes for
    /// any other build are stale — an update that never installed, or one
    /// already shown — and are dropped.
    static func forRunningVersion() -> UpdateNotes? {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let notes = try? JSONDecoder().decode(UpdateNotes.self, from: data) else { return nil }
        guard notes.build == runningBuild else {
            if SUStandardVersionComparator.default.compareVersion(notes.build, toVersion: runningBuild) != .orderedDescending {
                forget()
            }
            return nil
        }
        return notes
    }
}
