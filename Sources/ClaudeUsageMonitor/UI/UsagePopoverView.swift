import ClaudeUsageKit
import SwiftUI

struct UsagePopoverView: View {
    @ObservedObject var store: UsageStore
    let onOpenSettings: () -> Void

    @StateObject private var history = UsageHistoryViewModel()

    private let sparklineWindowCount = 10

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Claude Usage")
                    .font(.system(size: 13, weight: .bold))
                if let planName = store.planName {
                    Text(planName)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.15))
                        .clipShape(Capsule())
                }
                Spacer()
                Button(action: onOpenSettings) {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(.plain)
                .foregroundColor(.secondary)
            }

            if let paceTitle = store.paceTitle {
                Text(paceTitle)
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 6) {
                UsageBarRow(
                    title: "5-Hour Session",
                    percent: store.fiveHourPercent,
                    subtitle: UsageFormatting.resetsSubtitle(store.fiveHourResetsAt))

                if !recentSessions.isEmpty {
                    UsageSparkline(windows: recentSessions)
                    Text("Last \(recentSessions.count) sessions")
                        .font(.system(size: 9))
                        .foregroundColor(.secondary)
                }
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

            ForEach(store.promotionalCredits) { credit in
                PromotionalCreditRow(credit: credit)
            }

            if let lastUpdated = store.lastUpdated {
                Text("Updated \(lastUpdated, style: .relative) ago")
                    .font(.system(size: 9))
                    .foregroundColor(.secondary)
            }
        }
        .padding(16)
        .frame(width: 260)
        .task { await loadHistory() }
        // `lastUpdated` moving means a refresh just landed and was recorded, which is exactly
        // when the sparkline has something new to show.
        .onChange(of: store.lastUpdated) { _ in
            Task { await loadHistory() }
        }
    }

    /// The most recent windows from the current plan only — a sparkline is too small to carry
    /// the caveat that bars either side of a plan change measure against different limits.
    private var recentSessions: [HistoryWindow] {
        history.summary.groupedWindows(.fiveHour, limit: sparklineWindowCount).last?.windows ?? []
    }

    private func loadHistory() async {
        guard let organizationId = CredentialStore.load()?.organizationId else { return }
        await history.load(organizationId: organizationId, sampleWindow: nil)
    }
}
