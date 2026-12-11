import ClaudeUsageKit
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var updateController: UpdateController
    let organizationName: String
    let organizationId: String
    let loggedInAt: Date?
    let onSignOut: () -> Void
    let onQuit: () -> Void
    let onClose: () -> Void
    let onOpenHistory: () -> Void

    @State private var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled
    @State private var launchAtLoginError: String?
    @AppStorage(MenuBarDisplayStyle.defaultsKey) private var menuBarDisplayStyle = MenuBarDisplayStyle.ringAndPercent

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Settings")
                .font(.system(size: 15, weight: .bold))

            GroupBox("Account") {
                VStack(alignment: .leading, spacing: 6) {
                    LabeledRow(label: "Organization", value: organizationName)
                    LabeledRow(label: "Organization ID", value: organizationId)
                    if let loggedInAt {
                        LabeledRow(
                            label: "Logged in",
                            value: loggedInAt.formatted(date: .abbreviated, time: .shortened))
                    }
                }
                .padding(.vertical, 4)
            }

            GroupBox("Current Limits") {
                VStack(alignment: .leading, spacing: 10) {
                    UsageBarRow(
                        title: "5-Hour Session",
                        percent: store.fiveHourPercent,
                        subtitle: UsageFormatting.resetsSubtitle(store.fiveHourResetsAt))
                    UsageBarRow(
                        title: "Weekly (All Models)",
                        percent: store.sevenDayPercent,
                        subtitle: UsageFormatting.resetsSubtitle(store.sevenDayResetsAt))
                    if let fablePercent = store.fableWeeklyPercent {
                        UsageBarRow(
                            title: "Weekly (Fable)",
                            percent: fablePercent,
                            subtitle: UsageFormatting.resetsSubtitle(store.fableWeeklyResetsAt))
                    }
                    UsageBarRow(
                        title: "Usage Credits",
                        percent: store.spendPercent,
                        subtitle: "\(store.spendUsedFormatted) of \(store.spendLimitFormatted)")
                }
                .padding(.vertical, 4)
            }

            GroupBox("Menu Bar") {
                Picker("Display", selection: $menuBarDisplayStyle) {
                    ForEach(MenuBarDisplayStyle.allCases) { style in
                        Text(style.label).tag(style)
                    }
                }
                .labelsHidden()
                .padding(.vertical, 4)
            }

            Button("Usage History…", action: onOpenHistory)

            Toggle("Launch at Login", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { newValue in
                    setLaunchAtLogin(newValue)
                }

            if let launchAtLoginError {
                Text(launchAtLoginError)
                    .font(.system(size: 10))
                    .foregroundColor(.red)
            }

            HStack {
                Toggle(
                    "Check for Updates Automatically",
                    isOn: Binding(
                        get: { updateController.automaticallyChecksForUpdates },
                        set: { updateController.automaticallyChecksForUpdates = $0 }))
                Spacer()
                Button("Check Now…") {
                    updateController.checkForUpdates()
                }
                .disabled(!updateController.canCheckForUpdates)
            }

            Divider()

            HStack {
                Button("Sign Out", role: .destructive) {
                    onSignOut()
                }
                Button("Quit App") {
                    onQuit()
                }
                Spacer()
                Button("Close") {
                    onClose()
                }
            }

            Text(versionString)
                .font(.system(size: 9))
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .padding(20)
        .frame(width: 320)
    }

    private var versionString: String {
        let info = Bundle.main.infoDictionary
        let shortVersion = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        if let revision = info?["GitRevision"] as? String {
            return "Version \(shortVersion) (\(build), \(revision))"
        }
        return "Version \(shortVersion) (\(build))"
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLoginError = nil
        } catch {
            launchAtLoginError = "Couldn't update: \(error.localizedDescription)"
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

private struct LabeledRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label)
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .font(.system(size: 11))
    }
}
