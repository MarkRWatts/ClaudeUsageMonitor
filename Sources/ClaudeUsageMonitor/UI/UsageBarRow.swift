import ClaudeUsageKit
import SwiftUI

struct UsageBarRow: View {
    let title: String
    let percent: Double
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.system(size: 12, weight: .semibold))
                Spacer()
                Text("\(UsageFormatting.wholePercent(percent))%")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.secondary.opacity(0.25))
                    RoundedRectangle(cornerRadius: 3)
                        .fill(barColor)
                        .frame(width: geo.size.width * CGFloat(min(max(percent, 0), 100)) / 100)
                }
            }
            .frame(height: 6)
            Text(subtitle)
                .font(.system(size: 10))
                .foregroundColor(.secondary)
        }
    }

    private var barColor: Color {
        switch percent {
        case ..<70: return .green
        case ..<90: return .orange
        default: return .red
        }
    }
}

/// One product's share of the weekly limit, indented under the weekly bar as claude.ai's
/// Usage page lays it out (Claude Code, Chats, Cowork).
struct UsageSubRow: View {
    let title: String
    let percent: Double

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 11))
                .frame(width: 80, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.secondary.opacity(0.2))
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.accentColor.opacity(0.8))
                        .frame(width: geo.size.width * CGFloat(min(max(percent, 0), 100)) / 100)
                }
            }
            .frame(height: 4)
            Text("\(UsageFormatting.wholePercent(percent))%")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .frame(width: 32, alignment: .trailing)
        }
        .padding(.leading, 10)
    }
}

/// The weekly bar with its per-product rows beneath, shared by the popover and Settings.
struct WeeklyUsageRows: View {
    @ObservedObject var store: UsageStore

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            UsageBarRow(
                title: "Weekly (All Models)",
                percent: store.sevenDayPercent,
                subtitle: UsageFormatting.resetsSubtitle(store.sevenDayResetsAt))
            ForEach(store.weeklyBreakdown) { item in
                UsageSubRow(title: item.name, percent: item.percentOfLimit)
            }
        }
    }
}

/// "Limit Resets · 2 available · expire 9 Mar 2027". Display only: spending a reset is done
/// on claude.ai, where its terms are shown.
struct LimitResetsRow: View {
    let summary: LimitResetSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Limit Resets").font(.system(size: 12, weight: .semibold))
                Spacer()
                Image(systemName: "arrow.counterclockwise.circle")
                    .foregroundColor(.secondary)
            }
            Text(UsageFormatting.limitResetsSubtitle(summary))
                .font(.system(size: 10))
                .foregroundColor(.secondary)
        }
    }
}

/// A Console promotional credit: "API credit (Max)", the bar filling as it's spent, and
/// "$84.29 left of $100.00 · expires 23 Dec 2026".
struct PromotionalCreditRow: View {
    let credit: PromotionalCredit

    var body: some View {
        UsageBarRow(
            title: credit.name,
            percent: credit.usedPercent,
            subtitle: UsageFormatting.promotionalCreditSubtitle(credit))
    }
}
