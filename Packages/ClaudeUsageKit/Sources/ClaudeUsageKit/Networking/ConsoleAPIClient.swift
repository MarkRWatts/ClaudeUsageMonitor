import Foundation

/// `GET /api/organizations/{id}/prepaid/credits` on platform.claude.com: the API organization's
/// credit balance. Only `promo_tranches` is read: promotional credits such as the $100 "API
/// credit (Max)" that comes with a Max plan.
public struct PrepaidCredits: Codable {
    public struct PromoTranche: Codable {
        public struct Amount: Codable {
            public struct Credits: Codable {
                public let amountMinor: Int?
                public let exponent: Int?

                enum CodingKeys: String, CodingKey {
                    case amountMinor = "amount_minor"
                    case exponent
                }
            }

            public let credits: Credits?
        }

        public let id: String?
        public let name: String?
        public let currency: String?
        public let remaining: Amount?
        public let granted: Amount?
        public let expiresAt: Date?

        enum CodingKeys: String, CodingKey {
            case id, name, currency, remaining, granted
            case expiresAt = "expires_at"
        }
    }

    public let promoTranches: [PromoTranche]?

    enum CodingKeys: String, CodingKey {
        case promoTranches = "promo_tranches"
    }
}

/// One promotional credit grant, ready to show: "API credit (Max) · $84.29 left of $100.00".
public struct PromotionalCredit: Identifiable, Equatable {
    public let id: String
    public let name: String
    public let remaining: Double
    public let granted: Double
    public let currency: String
    public let expiresAt: Date?

    /// How much of the grant is spent, as the usage bars show it (they fill as you use up).
    public var usedPercent: Double {
        guard granted > 0 else { return 0 }
        return min(max((granted - remaining) / granted * 100, 0), 100)
    }

    public var remainingFormatted: String { Self.format(remaining, currency) }
    public var grantedFormatted: String { Self.format(granted, currency) }

    static func format(_ value: Double, _ currency: String) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currency
        return formatter.string(from: NSNumber(value: value)) ?? "\(value) \(currency)"
    }

    public init?(_ tranche: PrepaidCredits.PromoTranche) {
        guard let remaining = Self.value(tranche.remaining), let granted = Self.value(tranche.granted),
            remaining.isFinite, granted.isFinite
        else { return nil }
        id = tranche.id ?? tranche.name ?? UUID().uuidString
        name = tranche.name ?? "Promotional credit"
        self.remaining = remaining
        self.granted = granted
        currency = tranche.currency ?? "USD"
        expiresAt = tranche.expiresAt
    }

    private static func value(_ amount: PrepaidCredits.PromoTranche.Amount?) -> Double? {
        guard let minor = amount?.credits?.amountMinor else { return nil }
        // Bounded: the exponent comes from an undocumented endpoint, and pow on nonsense
        // gives infinity or zero.
        let exponent = min(max(amount?.credits?.exponent ?? 2, 0), 6)
        return Double(minor) / pow(10, Double(exponent))
    }
}

/// The Claude Console's own API (platform.claude.com/api), for the API organization's
/// promotional credits. Same request shape as claude.ai's, with its own session cookie.
public enum ConsoleAPIClient {
    private static let baseURL = URL(string: "https://platform.claude.com/api")!

    /// The account's API organization: the one whose capabilities include "api". The same
    /// account's claude.ai organization is listed here too and has no prepaid credits.
    public static func fetchAPIOrganization(cookieHeader: String) async throws -> Organization {
        let data = try await UsageAPIClient.send(
            UsageAPIClient.request(path: "organizations", cookieHeader: cookieHeader, base: baseURL))
        let organizations = try UsageAPIClient.jsonDecoder.decode([Organization].self, from: data)
        guard let api = organizations.first(where: { $0.capabilities.contains("api") }) else {
            throw UsageAPIError.noOrganization
        }
        return api
    }

    public static func fetchPromotionalCredits(_ credential: StoredCredential) async throws
        -> [PromotionalCredit]
    {
        let data = try await UsageAPIClient.send(
            UsageAPIClient.request(
                path: "organizations/\(credential.organizationId)/prepaid/credits",
                cookieHeader: credential.cookieHeader, base: baseURL))
        let credits = try UsageAPIClient.jsonDecoder.decode(PrepaidCredits.self, from: data)
        return (credits.promoTranches ?? []).compactMap(PromotionalCredit.init)
    }
}
