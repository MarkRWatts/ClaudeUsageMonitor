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

    /// A percentage as a whole number for display. `Int(Double)` traps on a value that's
    /// infinite, NaN or out of Int's range, and these come from an undocumented endpoint, so
    /// clamp first. Over 100 stays visible (being past a limit is real); nonsense becomes 0.
    public static func wholePercent(_ value: Double) -> Int {
        guard value.isFinite else { return 0 }
        return Int(min(max(value, -1_000), 1_000).rounded())
    }

    /// "Up to 50% of your weekly limit · Resets Mon at 10:00 PM", as claude.ai words Fable's row.
    public static func fableSubtitle(allowancePercent: Double?, resetsAt: Date?) -> String {
        guard let allowancePercent else { return resetsSubtitle(resetsAt) }
        return "Up to \(wholePercent(allowancePercent))% of your weekly limit · "
            + resetsSubtitle(resetsAt)
    }

    /// "2 available · expire 9 Mar 2027" for the limit resets the account holds.
    public static func limitResetsSubtitle(_ summary: LimitResetSummary) -> String {
        let count = "\(summary.available) available"
        guard let expiresAt = summary.expiresAt else { return count }
        let verb = summary.available == 1 ? "expires" : "expire"
        return "\(count) · \(verb) \(expiresAt.formatted(date: .abbreviated, time: .omitted))"
    }

    /// "$84.29 left of $100.00 · expires 23 Dec 2026"
    public static func promotionalCreditSubtitle(_ credit: PromotionalCredit) -> String {
        let amounts = "\(credit.remainingFormatted) left of \(credit.grantedFormatted)"
        guard let expiresAt = credit.expiresAt else { return amounts }
        return "\(amounts) · expires \(expiresAt.formatted(date: .abbreviated, time: .omitted))"
    }

    public static func resetsSubtitle(_ date: Date?) -> String {
        guard let date else { return "—" }
        let formatter = DateFormatter()
        let isToday = Calendar.current.isDateInToday(date)
        formatter.dateFormat = isToday ? "'at' h:mm a" : "EEE 'at' h:mm a"
        return "Resets " + formatter.string(from: date)
    }
}
