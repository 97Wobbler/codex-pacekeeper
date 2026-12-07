import Foundation
import XCTest
@testable import CodexPacekeeperCore

final class ResetCreditTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 2_000_000)

    private func credit(_ seconds: Double?, id: String = "test", status: String = "available") throws -> ResetCredit {
        let expiry: Any = seconds.map { now.addingTimeInterval($0).timeIntervalSince1970 as Any } ?? NSNull()
        let data = try JSONSerialization.data(withJSONObject: ["id": id, "status": status, "expires_at": expiry])
        return try JSONDecoder().decode(ResetCredit.self, from: data)
    }

    func testExpirationBoundaries() throws {
        for (seconds, expected) in [
            (172801.0, "Expires in 3 days"),
            (172800, "Expires in 48 hours"),
            (3601, "Expires in 2 hours"),
            (3600, "Expires in 60 minutes"),
            (60, "Expires in 1 minute"),
            (59, "Expires in less than a minute"),
            (0, "Expired")
        ] {
            XCTAssertEqual(try credit(seconds).expirationText(at: now), expected)
        }
        XCTAssertEqual(try credit(nil).expirationText(at: now), "Expiration unavailable")
    }

    func testAvailableCreditsSortedByExpiryWithUnknownLast() throws {
        let credits = try [credit(nil, id: "unknown"), credit(300, id: "later"), credit(-1, id: "expired"), credit(100, id: "first"), credit(50, id: "used", status: "redeemed")]
        XCTAssertEqual(ResetCredit.available(credits, at: now).map(\.id), ["first", "later", "unknown"])
    }

    func testFractionalISODateAndSnapshotCopies() throws {
        let data = Data(#"{"credits":[{"id":"a","status":"available","expires_at":"2026-12-12T22:50:35.496086Z"}]}"#.utf8)
        let response = try JSONDecoder().decode(ResetCreditsResponse.self, from: data)
        XCTAssertNotNil(response.credits[0].expiresAt)
        var snapshot = UsageSnapshot.placeholder
        snapshot.resetCredits = response.credits
        XCTAssertEqual(snapshot.withPaused(true).resetCredits, response.credits)
        XCTAssertEqual(snapshot.withTrend(nil).resetCredits, response.credits)
        XCTAssertEqual(snapshot.markingStale(message: "offline").resetCredits, response.credits)
    }
}
