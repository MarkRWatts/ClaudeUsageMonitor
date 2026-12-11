import ClaudeUsageKit
import SwiftUI

struct UsageDashboardView: View {
    @ObservedObject var store: UsageStore
    let organizationName: String
    let organizationId: String
    let loggedInAt: Date?
    let onRefresh: () async -> Void
    let onSignOut: () -> Void

    var body: some View {
        List {
            if let planName = store.planName {
                Section {
                    HStack {
                        Text("Plan")
                        Spacer()
                        Text(planName).foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                UsageBarRow(
                    title: "5-Hour Session",
                    percent: store.fiveHourPercent,
                    subtitle: UsageFormatting.resetsSubtitle(store.fiveHourResetsAt))
                VStack(alignment: .leading, spacing: 8) {
                    UsageBarRow(
                        title: "Weekly (All Models)",
                        percent: store.sevenDayPercent,
                        subtitle: UsageFormatting.resetsSubtitle(store.sevenDayResetsAt))
                    ForEach(store.weeklyBreakdown) { item in
                        UsageSubRow(title: item.name, percent: item.percentOfLimit)
                    }
                }
                if let fablePercent = store.fableWeeklyPercent {
                    UsageBarRow(
                        title: "Weekly (Fable)",
                        percent: fablePercent,
                        subtitle: UsageFormatting.fableSubtitle(
                            allowancePercent: store.fableAllowancePercent,
                            resetsAt: store.fableWeeklyResetsAt))
                }
                if let limitResets = store.limitResets {
                    // Display only: spending a reset is done on claude.ai.
                    LabeledContent("Limit Resets") {
                        Text(UsageFormatting.limitResetsSubtitle(limitResets))
                    }
                }
                UsageBarRow(
                    title: "Usage Credits",
                    percent: store.spendPercent,
                    subtitle: "\(store.spendUsedFormatted) of \(store.spendLimitFormatted)")
            } header: {
                Text("Current Limits")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if let paceTitle = store.paceTitle {
                        Text(paceTitle)
                    }
                    if let lastUpdated = store.lastUpdated {
                        Text("Updated \(lastUpdated, style: .relative) ago")
                    }
                }
            }

            Section {
                NavigationLink {
                    HistoryView(organizationId: organizationId)
                } label: {
                    Label("History", systemImage: "chart.bar.xaxis")
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Claude Usage")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    SettingsView(
                        organizationName: organizationName,
                        organizationId: organizationId,
                        loggedInAt: loggedInAt,
                        onSignOut: onSignOut)
                } label: {
                    Image(systemName: "gearshape")
                }
            }
        }
        .refreshable {
            await onRefresh()
        }
    }
}
