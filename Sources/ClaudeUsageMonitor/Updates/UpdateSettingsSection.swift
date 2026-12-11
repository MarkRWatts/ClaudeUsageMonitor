// Settings' Updates section (MacUpdater): Check for Updates… and Sparkle's two
// preferences. SMB Mounter keeps these in its menu bar menu (UpdateCommands.swift
// there); this app's menu bar item opens a popover, so they live in Settings.
// Not there at all in a build that doesn't update itself (Debug, or no key).

import SwiftUI

struct UpdateSettingsSection: View {
    @ObservedObject var updater: MacUpdater

    var body: some View {
        if updater.updater != nil {
            GroupBox("Updates") {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Check for Updates Automatically", isOn: Binding(
                        get: { updater.checksAutomatically },
                        set: { updater.checksAutomatically = $0 }))
                    Toggle("Install Updates Automatically", isOn: Binding(
                        get: { updater.installsAutomatically },
                        set: { updater.installsAutomatically = $0 }))
                        .disabled(!updater.checksAutomatically)
                    Button("Check for Updates…") { updater.checkForUpdates() }
                        .disabled(!updater.canCheckForUpdates)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 4)
            }
        }
    }
}
