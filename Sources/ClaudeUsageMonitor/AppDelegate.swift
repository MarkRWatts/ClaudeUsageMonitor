import AppKit
import ClaudeUsageKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = UsageStore()
    private let loginController = LoginWindowController()
    private let consoleLoginController = LoginWindowController(site: .console)
    private let settingsWindowController = SettingsWindowController()
    private let historyWindowController = HistoryWindowController()
    private var statusItemController: StatusItemController?

    private var foregroundTimer: Timer?
    private var backgroundTimer: Timer?

    private let foregroundInterval: TimeInterval = 60
    private let backgroundInterval: TimeInterval = 180

    func applicationDidFinishLaunching(_ notification: Notification) {
        MacUpdater.shared.start()

        statusItemController = StatusItemController(
            store: store,
            onOpen: { [weak self] in
                self?.startForegroundPolling()
                Task { await self?.refresh() }
            },
            onClose: { [weak self] in
                self?.stopForegroundPolling()
            },
            onOpenSettings: { [weak self] in
                self?.openSettings()
            })

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(handleWake), name: NSWorkspace.didWakeNotification,
            object: nil)

        startBackgroundTimer()
        Task { await ensureAuthenticatedAndRefresh() }
    }

    @objc private func handleWake() {
        Task { await refresh() }
    }

    private func startBackgroundTimer() {
        backgroundTimer?.invalidate()
        backgroundTimer = Timer.scheduledTimer(
            withTimeInterval: backgroundInterval, repeats: true
        ) { [weak self] _ in
            Task { await self?.refresh() }
        }
    }

    private func startForegroundPolling() {
        stopForegroundPolling()
        foregroundTimer = Timer.scheduledTimer(
            withTimeInterval: foregroundInterval, repeats: true
        ) { [weak self] _ in
            Task { await self?.refresh() }
        }
    }

    private func stopForegroundPolling() {
        foregroundTimer?.invalidate()
        foregroundTimer = nil
    }

    private func openSettings() {
        settingsWindowController.show(
            store: store,
            updater: .shared,
            credential: CredentialStore.load(),
            onSignOut: { [weak self] in
                self?.signOut()
            },
            onQuit: {
                NSApp.terminate(nil)
            },
            onOpenHistory: { [weak self] in
                guard let organizationId = CredentialStore.load()?.organizationId else { return }
                self?.historyWindowController.show(organizationId: organizationId)
            },
            onConnectConsole: { [weak self] in
                self?.consoleLoginController.presentLogin { _ in
                    Task { await self?.refreshConsoleCredits() }
                }
            },
            onDisconnectConsole: { [weak self] in
                self?.consoleLoginController.logout {
                    self?.store.promotionalCredits = []
                    self?.store.consoleOrganizationName = nil
                }
            })
    }

    /// Signs out of claude.ai and disconnects the Console as well, so whoever signs in next
    /// doesn't see the previous account's API credits.
    ///
    /// Both Keychain credentials are cleared at once, before anything asynchronous, so neither
    /// depends on the other's web-data purge calling back. The purges then run side by side,
    /// and the login window comes up once both are done.
    private func signOut() {
        stopForegroundPolling()
        CredentialStore.clear()
        ConsoleCredentialStore.clear()
        store.reset()

        let purges = DispatchGroup()
        purges.enter()
        loginController.logout { purges.leave() }
        purges.enter()
        consoleLoginController.logout { purges.leave() }
        purges.notify(queue: .main) { [weak self] in
            Task { await self?.ensureAuthenticatedAndRefresh() }
        }
    }

    private func ensureAuthenticatedAndRefresh() async {
        if CredentialStore.load() == nil {
            await MainActor.run {
                loginController.presentLogin { [weak self] _ in
                    Task { await self?.refresh() }
                }
            }
        } else {
            await refresh()
        }
    }

    private func refresh() async {
        guard let credential = CredentialStore.load() else {
            await ensureAuthenticatedAndRefresh()
            return
        }

        do {
            let usage = try await UsageAPIClient.fetchUsage(credential)
            await MainActor.run { store.apply(usage) }
            let organization = try? await UsageAPIClient.fetchOrganization(
                cookieHeader: credential.cookieHeader)
            if let organization {
                await MainActor.run { store.planName = organization.planName }
            }
            UsageHistoryRecorder.record(
                usage: usage, organization: organization,
                organizationId: credential.organizationId, performMaintenance: true)
            await refreshConsoleCredits()
        } catch UsageAPIError.unauthorized {
            CredentialStore.clear()
            await MainActor.run {
                loginController.presentLogin { [weak self] _ in
                    Task { await self?.refresh() }
                }
            }
        } catch {
            // Transient network error — the next timer tick retries.
        }
    }

    /// The Console's promotional credits, when it's connected. Optional, so it never asks to
    /// sign in by itself: an expired session just drops the credits until the user reconnects
    /// from Settings.
    private func refreshConsoleCredits() async {
        guard let console = ConsoleCredentialStore.load() else {
            await MainActor.run {
                store.promotionalCredits = []
                store.consoleOrganizationName = nil
            }
            return
        }
        do {
            let credits = try await ConsoleAPIClient.fetchPromotionalCredits(console)
            await MainActor.run {
                store.promotionalCredits = credits
                store.consoleOrganizationName = console.organizationName
            }
        } catch UsageAPIError.unauthorized {
            ConsoleCredentialStore.clear()
            await MainActor.run {
                store.promotionalCredits = []
                store.consoleOrganizationName = nil
            }
        } catch {
            // Transient: keep what's shown until the next refresh.
        }
    }
}
