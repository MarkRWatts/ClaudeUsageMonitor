import ClaudeUsageKit
import SwiftUI

struct UsageBarRow: View {
    let title: String
    let percent: Double
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.system(size: 15, weight: .semibold))
                Spacer()
                Text("\(UsageFormatting.wholePercent(percent))%")
                    .font(.system(size: 15))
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
            .frame(height: 8)
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 4)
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
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 14))
                .frame(width: 96, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.secondary.opacity(0.2))
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.accentColor.opacity(0.8))
                        .frame(width: geo.size.width * CGFloat(min(max(percent, 0), 100)) / 100)
                }
            }
            .frame(height: 5)
            Text("\(UsageFormatting.wholePercent(percent))%")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
                .frame(width: 40, alignment: .trailing)
        }
        .padding(.leading, 12)
    }
}
