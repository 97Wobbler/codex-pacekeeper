import Foundation

public struct ResetCredit: Decodable, Equatable, Identifiable {
    public let id: String
    public let status: String
    public let expiresAt: Date?

    enum CodingKeys: String, CodingKey {
        case id, status
        case expiresAt = "expires_at"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        status = try container.decode(String.self, forKey: .status)
        expiresAt = try container.decodeIfPresent(FlexibleDate.self, forKey: .expiresAt)?.date
    }

    public func expirationText(at now: Date) -> String {
        guard let expiresAt else { return "Expiration unavailable" }
        let seconds = expiresAt.timeIntervalSince(now)
        guard seconds > 0 else { return "Expired" }
        guard seconds >= 60 else { return "Expires in less than a minute" }
        let unit: String
        let count: Int
        if seconds > 172800 {
            unit = "day"
            count = Int(ceil(seconds / 86400))
        } else if seconds > 3600 {
            unit = "hour"
            count = Int(ceil(seconds / 3600))
        } else {
            unit = "minute"
            count = Int(ceil(seconds / 60))
        }
        return "Expires in \(count) \(unit)\(count == 1 ? "" : "s")"
    }

    public static func available(_ credits: [ResetCredit], at now: Date) -> [ResetCredit] {
        credits.filter { $0.status == "available" && ($0.expiresAt.map { $0 > now } ?? true) }
            .sorted {
                let lhs = $0.expiresAt ?? .distantFuture
                let rhs = $1.expiresAt ?? .distantFuture
                return lhs == rhs ? $0.id < $1.id : lhs < rhs
            }
    }
}

struct ResetCreditsResponse: Decodable {
    let credits: [ResetCredit]
}
