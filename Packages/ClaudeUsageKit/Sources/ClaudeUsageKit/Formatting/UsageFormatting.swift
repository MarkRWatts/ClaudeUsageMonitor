import Foundation

public enum UsageFormatting {
    /// e.g. "14 Aug – 20 Aug", or just the one date when a range lands inside a single day.
    public static func rangeCaption(from start: Date?, to end: Date?) -> String? {
        guard let start, let end else { return nil }
        let formatter = DateFormatter()
        formatter.dateFormat = "d MMM"
        let first = formatter.string(from: start)
        let last = formatter.string(from: end)
        return first == last ? first : "\(first) – \(last)"
    }

    /// "Up to 50% of your weekly limit · Resets Mon at 10:00 PM", as claude.ai words Fable's row.
    public static func fableSubtitle(allowancePercent: Double?, resetsAt: Date?) -> String {
        guard let allowancePercent else { return resetsSubtitle(resetsAt) }
        return "Up to \(Int(allowancePercent.rounded()))% of your weekly limit · "
            + resetsSubtitle(resetsAt)
    }

    /// "2 available · expire 9 Mar 2027" for the limit resets the account holds.
    public static func limitResetsSubtitle(_ summary: LimitResetSummary) -> String {
        let count = "\(summary.available) available"
        guard let expiresAt = summary.expiresAt else { return count }
        let verb = summary.available == 1 ? "expires" : "expire"
        return "\(count) · \(verb) \(expiresAt.formatted(date: .abbreviated, time: .omitted))"
    }

    public static func resetsSubtitle(_ date: Date?) -> String {
        guard let date else { return "—" }
        let formatter = DateFormatter()
        let isToday = Calendar.current.isDateInToday(date)
        formatter.dateFormat = isToday ? "'at' h:mm a" : "EEE 'at' h:mm a"
        return "Resets " + formatter.string(from: date)
    }
}
