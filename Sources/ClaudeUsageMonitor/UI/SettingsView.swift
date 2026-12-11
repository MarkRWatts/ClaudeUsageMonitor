import ClaudeUsageKit
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var updater: MacUpdater
    let organizationName: String
    let organizationId: String
    let loggedInAt: Date?
    let onSignOut: () -> Void
    let onQuit: () -> Void
    let onClose: () -> Void
    let onOpenHistory: () -> Void
    let onConnectConsole: () -> Void
    let onDisconnectConsole: () -> Void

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
                    if let paceTitle = store.paceTitle {
                        Text(paceTitle)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    WeeklyUsageRows(store: store)
                    if let fablePercent = store.fableWeeklyPercent {
                        UsageBarRow(
                            title: "Weekly (Fable)",
                            percent: fablePercent,
                            subtitle: UsageFormatting.fableSubtitle(
                                allowancePercent: store.fableAllowancePercent,
                                resetsAt: store.fableWeeklyResetsAt))
                    }
                    if let limitResets = store.limitResets {
                        LimitResetsRow(summary: limitResets)
                    }
                    UsageBarRow(
                        title: "Usage Credits",
                        percent: store.spendPercent,
                        subtitle: "\(store.spendUsedFormatted) of \(store.spendLimitFormatted)")
                }
                .padding(.vertical, 4)
            }

            GroupBox("API Credits (Claude Console)") {
                VStack(alignment: .leading, spacing: 8) {
                    if let consoleOrganization = store.consoleOrganizationName {
                        ForEach(store.promotionalCredits) { credit in
                            PromotionalCreditRow(credit: credit)
                        }
                        if store.promotionalCredits.isEmpty {
                            Text("No promotional credits on this organization.")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                        HStack {
                            Text(consoleOrganization)
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Button("Disconnect", action: onDisconnectConsole)
                        }
                    } else {
                        Text(
                            "Shows your API organization's promotional credits, such as the "
                                + "API credit that comes with a Max plan. Needs its own sign-in "
                                + "at platform.claude.com.")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Connect Claude Console…", action: onConnectConsole)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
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

            UpdateSettingsSection(updater: updater)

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
