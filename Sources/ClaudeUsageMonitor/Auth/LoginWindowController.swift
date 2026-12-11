import AppKit
import ClaudeUsageKit
import WebKit

final class LoginWindowController: NSObject, WKNavigationDelegate {
    /// Which site this window signs in to: claude.ai (the app's own session) or the Claude
    /// Console (optional, for the API organization's promotional credits).
    struct Site {
        let loginURL: URL
        let title: String
        /// The domain its website data is filed under, for clearing it on sign-out.
        let dataDomain: String
        let makeCredential: ([HTTPCookie]) async throws -> StoredCredential
        let save: (StoredCredential) -> Void
        let clear: () -> Void

        static let claudeAI = Site(
            loginURL: URL(string: "https://claude.ai/login")!,
            title: "Log in to Claude",
            dataDomain: "claude.ai",
            makeCredential: AuthSessionBuilder.credential(fromCookies:),
            save: CredentialStore.save,
            clear: CredentialStore.clear)

        static let console = Site(
            loginURL: URL(string: "https://platform.claude.com/login")!,
            title: "Log in to Claude Console",
            dataDomain: "claude.com",
            makeCredential: AuthSessionBuilder.consoleCredential(fromCookies:),
            save: ConsoleCredentialStore.save,
            clear: ConsoleCredentialStore.clear)
    }

    private let site: Site
    private var window: NSWindow?
    private var webView: WKWebView?
    private var completion: ((StoredCredential) -> Void)?
    private var pollTimer: Timer?
    private var isChecking = false

    init(site: Site = .claudeAI) {
        self.site = site
    }

    func presentLogin(completion: @escaping (StoredCredential) -> Void) {
        self.completion = completion

        // Reuse the existing (possibly hidden) window/webView rather than ever deallocating
        // and recreating one — see closeWindowSafely() for why.
        let webView: WKWebView
        if let existing = self.webView {
            webView = existing
        } else {
            webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 480, height: 640))
            webView.navigationDelegate = self
            self.webView = webView
        }

        let window: NSWindow
        if let existing = self.window {
            window = existing
        } else {
            window = NSWindow(
                contentRect: webView.frame,
                styleMask: [.titled, .closable, .resizable],
                backing: .buffered,
                defer: false)
            window.title = site.title
            window.contentView = webView
            window.isReleasedWhenClosed = false
            self.window = window
        }

        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        webView.load(URLRequest(url: site.loginURL))

        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.checkForSession()
        }
    }

    private func checkForSession() {
        guard !isChecking, let webView else { return }
        isChecking = true

        webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
            guard let self else { return }

            Task {
                do {
                    let credential = try await self.site.makeCredential(cookies)
                    self.site.save(credential)
                    await MainActor.run {
                        self.pollTimer?.invalidate()
                        self.pollTimer = nil
                        self.closeWindowSafely()
                        self.completion?(credential)
                    }
                } catch {
                    // Not authenticated yet (still filling in the login form) — the next
                    // poll tick or navigation will retry.
                    await MainActor.run { self.isChecking = false }
                }
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        checkForSession()
    }

    /// Deallocating an NSWindow/WKWebView right after a navigation completes can crash inside
    /// WebKit's own teardown (EXC_BAD_ACCESS in AutoreleasePoolPage, unrelated to our code —
    /// a known WKWebView issue). Just hiding the window and keeping it alive sidesteps it
    /// entirely; the window is reused (reloaded) the next time login is needed.
    private func closeWindowSafely() {
        window?.orderOut(nil)
    }

    /// Clears our stored credential and the site's actual session data (cookies, local
    /// storage) so the next login genuinely requires re-authenticating, not just a silent
    /// cookie-replay.
    func logout(completion: @escaping () -> Void) {
        site.clear()
        let dataDomain = site.dataDomain
        let dataStore = WKWebsiteDataStore.default()
        dataStore.fetchDataRecords(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes()) { records in
            let claudeRecords = records.filter { $0.displayName.contains(dataDomain) }
            dataStore.removeData(
                ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), for: claudeRecords
            ) {
                DispatchQueue.main.async { completion() }
            }
        }
    }
}
