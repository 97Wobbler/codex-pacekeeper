import XCTest
@testable import CodexPacekeeperCore

final class ForecastJournalTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func sample(_ seconds: Double, used: Double, reset: Double = 18000) -> UsageSnapshot {
        let now = start.addingTimeInterval(seconds)
        let window = UsageWindow(label: "5h", usedPercent: used,
                                 resetAt: start.addingTimeInterval(reset), limitWindowSeconds: 18000)
        return UsageSnapshot(readings: [window.pace(at: now)], lastRefreshedAt: now, state: .fresh, message: nil)
    }

    func testHourlyCadenceAcrossRestartAndLastObservedPoint() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("samples.json")
        let journalURL = dir.appendingPathComponent("samples.predictions-v1.json")
        let store = UsageHistoryStore(fileURL: url)
        for i in 0...27 {
            _ = try store.analyze(sample(Double(i * 300), used: Double(i)))
        }
        let restarted = UsageHistoryStore(fileURL: url)
        _ = try restarted.analyze(sample(8200, used: 28, reset: 18001))
        _ = try restarted.analyze(sample(17940, used: 89))
        _ = try restarted.analyze(sample(17990, used: 99).markingStale(message: "stale"))
        _ = try restarted.analyze(sample(18060, used: 1, reset: 36000))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let journal = try decoder.decode(ForecastJournal.self, from: Data(contentsOf: journalURL))
        let entries = try XCTUnwrap(journal.predictions["5h:18000.0"])
        XCTAssertEqual(entries.map { $0.timestamp.timeIntervalSince(start) }, [4500, 8100])
        XCTAssertEqual(entries.first?.algorithmVersion, 1)
        let final = try XCTUnwrap(journal.finalObservations["5h:18000.0"])
        XCTAssertEqual(final.count, 1)
        XCTAssertEqual(final.first?.used, 89)
        XCTAssertEqual(final.first?.time, start.addingTimeInterval(17940))
    }

    func testEarlyResetAndRetention() throws {
        var journal = ForecastJournal()
        var snapshot = sample(0, used: 12)
        snapshot.forecasts = [.init(projected: 110, level: 1, profileDays: 0)]
        XCTAssertTrue(journal.record(snapshot, endings: [:]))
        let last = WindowHistory.Point(time: start, used: 12, reset: start.addingTimeInterval(18000))
        var next = sample(600, used: 1, reset: 18600)
        next.forecasts = [.init(projected: 80, level: -1, profileDays: 0)]
        XCTAssertTrue(journal.record(next, endings: ["5h:18000.0": last]))
        XCTAssertEqual(journal.predictions.values.first?.count, 2)
        XCTAssertFalse(journal.record(next, endings: ["5h:18000.0": last]))
        XCTAssertTrue(journal.record(sample(91 * 86400, used: 0, reset: 92 * 86400), endings: [:]))
        XCTAssertTrue(journal.predictions.values.allSatisfy(\.isEmpty))
        XCTAssertTrue(journal.finalObservations.values.allSatisfy(\.isEmpty))
    }
}
