import Combine
import Foundation

/// One product's share of the weekly limit (claude.ai: "Claude Code 17%").
public struct WeeklyBreakdownItem: Identifiable, Equatable {
    public let id: String
    public let name: String
    public let percentOfLimit: Double
}

/// Limit resets the account holds, summed over its grants (claude.ai: "Fable reset · 2").
public struct LimitResetSummary: Equatable {
    public let available: Int
    /// The soonest any of them expires.
    public let expiresAt: Date?
}

public final class UsageStore: ObservableObject {
    @Published public var fiveHourPercent: Double = 0
    @Published public var fiveHourResetsAt: Date?
    @Published public var sevenDayPercent: Double = 0
    @Published public var sevenDayResetsAt: Date?
    /// `nil` when the account's plan doesn't meter Fable separately — the UI hides the row.
    @Published public var fableWeeklyPercent: Double?
    @Published public var fableWeeklyResetsAt: Date?
    /// The share of the weekly limit Fable may use, when the plan caps it.
    @Published public var fableAllowancePercent: Double?
    /// The weekly limit split by product; empty when the response has no breakdown.
    @Published public var weeklyBreakdown: [WeeklyBreakdownItem] = []
    /// claude.ai's pace headline, e.g. "On track. You have room to spare this week."
    @Published public var paceTitle: String?
    /// `nil` when the account has no limit resets left.
    @Published public var limitResets: LimitResetSummary?
    /// Promotional API credits from the Claude Console; empty when it isn't connected.
    @Published public var promotionalCredits: [PromotionalCredit] = []
    /// The Console's API organization, while the Console is connected.
    @Published public var consoleOrganizationName: String?
    @Published public var spendPercent: Double = 0
    @Published public var spendUsedFormatted: String = "—"
    @Published public var spendLimitFormatted: String = "—"
    @Published public var lastUpdated: Date?
    @Published public var planName: String?

    public init() {}

    public func apply(_ response: UsageResponse) {
        fiveHourPercent = Double(response.fiveHour?.utilization ?? 0)
        fiveHourResetsAt = response.fiveHour?.resetsAt
        sevenDayPercent = Double(response.sevenDay?.utilization ?? 0)
        sevenDayResetsAt = response.sevenDay?.resetsAt
        fableWeeklyPercent = response.fableWeekly?.utilization
        fableWeeklyResetsAt = response.fableWeekly?.resetsAt
        fableAllowancePercent = response.fableAllowancePercentOfWeekly
        weeklyBreakdown = (response.weeklyBreakdown?.rows ?? []).compactMap { row in
            guard let name = row.displayName, let percent = row.percentOfLimit, percent.isFinite
            else { return nil }
            // claude.ai leaves out a catch-all "Other" row that has nothing in it.
            if row.key == "other" && percent == 0 { return nil }
            return WeeklyBreakdownItem(id: row.key ?? name, name: name, percentOfLimit: percent)
        }
        paceTitle = response.pace?.notice?.title
        let grants = (response.limitResets?.grants ?? []).filter { ($0.resetsLeft ?? 0) > 0 }
        // Each grant's count bounded, so a nonsense value can't overflow the sum (a trap).
        let available = grants.reduce(0) { $0 + min($1.resetsLeft ?? 0, 1_000) }
        limitResets = available > 0
            ? LimitResetSummary(available: available, expiresAt: grants.compactMap(\.endsAt).min())
            : nil
        spendPercent = Double(response.spend?.percent ?? 0)
        spendUsedFormatted = response.spend?.used?.formatted ?? "—"
        spendLimitFormatted = response.spend?.limit?.formatted ?? "—"
        lastUpdated = Date()
    }

    public func reset() {
        fiveHourPercent = 0
        fiveHourResetsAt = nil
        sevenDayPercent = 0
        sevenDayResetsAt = nil
        fableWeeklyPercent = nil
        fableWeeklyResetsAt = nil
        fableAllowancePercent = nil
        weeklyBreakdown = []
        paceTitle = nil
        limitResets = nil
        promotionalCredits = []
        consoleOrganizationName = nil
        spendPercent = 0
        spendUsedFormatted = "—"
        spendLimitFormatted = "—"
        lastUpdated = nil
        planName = nil
    }
}
