import Foundation

public enum UsageAPIError: Error {
    case unauthorized
    case unexpectedStatus(Int)
    case noOrganization
}

public enum UsageAPIClient {
    private static let baseURL = URL(string: "https://claude.ai/api")!

    static var jsonDecoder: JSONDecoder = {
        let decoder = JSONDecoder()
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let whole = ISO8601DateFormatter()
        whole.formatOptions = [.withInternetDateTime]

        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            if let date = fractional.date(from: string) ?? whole.date(from: string) {
                return date
            }
            throw DecodingError.dataCorruptedError(
                in: container, debugDescription: "Unrecognized date format: \(string)")
        }
        return decoder
    }()

    /// `base` is claude.ai's API unless given; ConsoleAPIClient passes platform.claude.com's.
    static func request(
        path: String, query: [URLQueryItem] = [], cookieHeader: String, base: URL? = nil
    ) -> URLRequest {
        var components = URLComponents(
            url: (base ?? baseURL).appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { components.queryItems = query }
        var request = URLRequest(url: components.url!)
        request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        // The default 60s timeout can outlast the widget extension's background execution
        // budget on a slow connection (e.g. a locked phone on cellular), so the process gets
        // killed before it ever reaches the caller's catch-and-fall-back-to-cache logic.
        request.timeoutInterval = 10
        return request
    }

    static func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UsageAPIError.unexpectedStatus(-1)
        }
        if http.statusCode == 401 || http.statusCode == 403 {
            DebugLog.write("\(request.url?.path ?? "") -> \(http.statusCode) (unauthorized)")
            throw UsageAPIError.unauthorized
        }
        guard (200..<300).contains(http.statusCode) else {
            DebugLog.write(
                "\(request.url?.path ?? "") -> \(http.statusCode), body: \(String(data: data.prefix(500), encoding: .utf8) ?? "<binary>")"
            )
            throw UsageAPIError.unexpectedStatus(http.statusCode)
        }
        return data
    }

    public static func fetchOrganization(cookieHeader: String) async throws -> Organization {
        let data = try await send(request(path: "organizations", cookieHeader: cookieHeader))
        let organizations = try jsonDecoder.decode([Organization].self, from: data)
        guard let first = organizations.first else { throw UsageAPIError.noOrganization }
        return first
    }

    public static func fetchUsage(_ credential: StoredCredential) async throws -> UsageResponse {
        let data = try await send(
            request(
                path: "organizations/\(credential.organizationId)/usage",
                // As claude.ai's Usage page asks: `pace` adds the on-track headline and
                // `cedar_ember` the limit resets; both are null without them.
                query: [
                    URLQueryItem(name: "pace", value: "1"),
                    URLQueryItem(name: "cedar_ember", value: "1"),
                ],
                cookieHeader: credential.cookieHeader))
        do {
            return try jsonDecoder.decode(UsageResponse.self, from: data)
        } catch {
            DebugLog.write("fetchUsage decode failed: \(error)")
            throw error
        }
    }
}
