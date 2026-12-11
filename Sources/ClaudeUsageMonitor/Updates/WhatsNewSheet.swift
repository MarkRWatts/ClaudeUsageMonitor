// What's New: the notes of the update that just installed (MacUpdater),
// shown once the first time the new version opens. A menu bar app has no
// main window to hang a sheet on, so it gets a small window of its own.
// The notes are the HTML fragments scripts/release-mac-update.sh embeds in
// the appcast — bullets and paragraphs — drawn here as plain rows.

import AppKit
import SwiftUI

struct WhatsNewSheet: View {
    let notes: UpdateNotes
    let onContinue: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("What's New in Claude Usage Monitor")
                .font(.title2.bold())
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(notes.releases, id: \.version) { release in
                        VStack(alignment: .leading, spacing: 8) {
                            if notes.releases.count > 1 {
                                Text(release.version)
                                    .font(.headline)
                                    .foregroundStyle(.secondary)
                            }
                            ForEach(Array(Self.blocks(fromHTML: release.html).enumerated()), id: \.offset) { _, block in
                                switch block {
                                case .bullet(let text):
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        Text("•").foregroundStyle(Color.accentColor)
                                        Text(text)
                                    }
                                case .paragraph(let text):
                                    Text(text)
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            }
            HStack {
                Spacer()
                Button("Continue", action: onContinue)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 480, height: 420)
    }

    enum Block { case bullet(String), paragraph(String) }

    /// `<li>` → a bullet, `<p>` → a paragraph; anything else in the
    /// fragment is only its text.
    static func blocks(fromHTML html: String) -> [Block] {
        // #/…/#: a bare /regex/ literal needs -enable-bare-slash-regex under Swift 5.
        let pattern = #/<(li|p)>(.*?)<\/\1>/#.dotMatchesNewlines()
        let blocks = html.matches(of: pattern).map { match -> Block in
            let text = plainText(String(match.output.2))
            return match.output.1 == "li" ? .bullet(text) : .paragraph(text)
        }
        return blocks.isEmpty ? [.paragraph(plainText(html))] : blocks
    }

    /// The fragment's text: tags dropped, entities decoded by hand. Not through
    /// NSAttributedString's HTML importer, which runs WebKit (and can fetch remote
    /// resources) on notes that come from the appcast, which isn't signed; only the
    /// zip is. release-mac-update.sh writes nothing but html.escape'd text, so
    /// these few entities are all a genuine note contains.
    private static func plainText(_ html: String) -> String {
        var text = html.replacing(#/<[^>]*>/#, with: "")
        text = text.replacing(#/&#(x[0-9A-Fa-f]+|[0-9]+);/#) { match in
            let code = String(match.output.1)
            let value = code.hasPrefix("x") ? UInt32(code.dropFirst(), radix: 16) : UInt32(code)
            return value.flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? ""
        }
        for (entity, character) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&apos;", "'"), ("&nbsp;", " ")] {
            text = text.replacingOccurrences(of: entity, with: character)
        }
        text = text.replacingOccurrences(of: "&amp;", with: "&")    // last, so "&amp;lt;" stays "&lt;"
        return String(text.prefix(2_000)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// The window WhatsNewSheet sits in. `onClose` runs once, whether it's
/// closed with Continue or the close button.
@MainActor
enum WhatsNewWindow {
    private static var window: NSWindow?
    private static var closeObserver: NSObjectProtocol?

    static func show(_ notes: UpdateNotes, onClose: @escaping () -> Void) {
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable],
                              backing: .buffered, defer: false)
        window.title = "What's New"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: WhatsNewSheet(notes: notes) { window.close() })
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { _ in
            // Delivered on the main queue; hop onto the main actor explicitly, since
            // MainActor.assumeIsolated isn't available back to macOS 13.
            Task { @MainActor in
                if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
                closeObserver = nil
                Self.window = nil
                onClose()
            }
        }
        self.window = window
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
