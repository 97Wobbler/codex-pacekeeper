import XCTest
@testable import CodexPacekeeperCore

final class ForecastTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func reading(_ used: Double, hours: Double = 39.23, duration: Double = 168) -> PaceReading {
        UsageWindow(label: "limit", usedPercent: used, resetAt: now.addingTimeInterval(hours * 3600),
                    limitWindowSeconds: duration * 3600).pace(at: now)
    }

    func testWeeklyForecastUsesDailyBudgetDespiteBurst() throws {
        var history = WindowHistory()
        let limit = reading(70)
        for minute in 0...1440 {
            let used = minute <= 1380 ? 54 + Double(minute) * 14 / 1380 : 68 + Double(minute - 1380) / 30
            history.append(.init(time: now.addingTimeInterval(Double(minute - 1440) * 60),
                                 used: used, reset: limit.resetAt))
        }
        let result = history.forecast(limit, at: now)
        XCTAssertEqual(try XCTUnwrap(result.projected), 96.15, accuracy: 0.02)
        XCTAssertEqual(result.level, 0)
    }

    func testGapInterpolationExcludedFromBurstAndTraining() throws {
        var history = WindowHistory()
        let reset = reading(70).resetAt
        for h in [-26, -16] + Array(-15...0) {
            let usage = h == -26 ? 40.0 : 55.0
            history.append(.init(time: now.addingTimeInterval(Double(h)*3600), used: usage, reset: reset))
        }
        XCTAssertNil(history.rate(over: 3600, directOnly: true))
        XCTAssertNil(history.rate(over: 86400, directOnly: false))
        XCTAssertEqual(history.hours.values.reduce(0) { $0 + $1.estimatedUsage }, 15, accuracy: 0.001)
        XCTAssertEqual(history.hours.values.reduce(0) { $0 + $1.seconds }, 0)
        var mixed = WindowHistory()
        for m in [-1560] + Array(stride(from: -960, through: 0, by: 5)) {
            mixed.append(.init(time: now.addingTimeInterval(Double(m)*60),
                               used: m == -1560 ? 40 : 55, reset: reset))
        }
        XCTAssertEqual(try XCTUnwrap(mixed.rate(over: 86400, directOnly: false)), 12.0/24, accuracy: 0.001)
    }

    func testResetBreaksInterpolationAndHistory() {
        var history = WindowHistory()
        history.append(.init(time: now.addingTimeInterval(-4000), used: 80, reset: now))
        history.append(.init(time: now, used: 1, reset: reading(1).resetAt))
        XCTAssertTrue(history.hours.isEmpty)
        XCTAssertNil(history.rate(over: 3600, directOnly: true))
    }

    func testRiskAndHysteresis() {
        XCTAssertEqual(PaceForecast.evaluate(reading(90, hours: 1), projected: 93, recentRate: 3).level, -1)
        XCTAssertEqual(PaceForecast.evaluate(reading(98), projected: 99, recentRate: 3).level, 3)
        XCTAssertEqual(PaceForecast.evaluate(reading(95), projected: 95, recentRate: 2).level, 1)
        XCTAssertEqual(PaceForecast.evaluate(reading(70), projected: 106, recentRate: 2, previous: 0).level, 0)
        XCTAssertEqual(PaceForecast.evaluate(reading(70), projected: 108, recentRate: 2, previous: 0).level, 1)
    }

    func testMostRestrictiveOfThreeWindowsWins() {
        let snapshot = UsageSnapshot(readings: [reading(5, hours: 1, duration: 4),
            reading(99, hours: 6, duration: 12), reading(70)], lastRefreshedAt: now, state: .fresh, message: nil)
        XCTAssertEqual(snapshot.paceRecommendation.direction, .slowDown)
        XCTAssertEqual(snapshot.withPaused(true).paceRecommendation.action, "Paused")
    }

    func testProfileRequiresObservedCoverageAndBlendsByStage() throws {
        for days in [6, 7, 14, 28] {
            var history = WindowHistory()
            let end = Int(now.timeIntervalSince1970 / 3600)
            for key in (end - days * 24)..<end {
                history.hours[key] = .init(seconds: 3600, usage: 2)
            }
            let result = history.profile(now: now, horizon: 24, baseline: 1)
            if days == 6 { XCTAssertNil(result); continue }
            XCTAssertEqual(result?.days, days)
            let weight = days == 28 ? 0.65 : (days == 14 ? 0.45 : 0.25)
            XCTAssertEqual(try XCTUnwrap(result?.usage), 24 * (1 + weight), accuracy: 0.001)
        }
    }

    func testFourWeeksOfSamplesAcrossResets() {
        var history = WindowHistory()
        let start = now.addingTimeInterval(-28 * 86400)
        for step in 0...8064 {
            let date = start.addingTimeInterval(Double(step) * 300)
            let weeklyStep = step % 2016
            let reset = date.addingTimeInterval(Double(2016 - weeklyStep) * 300)
            history.append(.init(time: date, used: Double(weeklyStep) / 25, reset: reset))
        }
        XCTAssertNil(history.rate(over: 86400, directOnly: false))
        XCTAssertEqual(history.profile(now: now, horizon: 20, baseline: 1)?.days, 28)
    }

    func testShortWindowAndColdStart() {
        var history = WindowHistory()
        let short = reading(40, hours: 3, duration: 5)
        XCTAssertNil(history.forecast(short, at: now).projected)
        for minute in 0...75 {
            history.append(.init(time: now.addingTimeInterval(Double(minute - 75) * 60),
                                 used: 15 + Double(minute) / 3, reset: short.resetAt))
        }
        let result = history.forecast(short, at: now)
        XCTAssertEqual(result.projected, 100)
        XCTAssertEqual(result.level, 0)
    }

    func testStoreReloadAndLegacyBootstrap() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("samples.json")
        let reading = reading(70)
        let samples = (0...288).map { i in
            UsageSample(timestamp: now.addingTimeInterval(Double(i - 288) * 300),
                primaryUsedPercent: 54 + Double(i)/18, primaryResetAt: reading.resetAt,
                weeklyUsedPercent: 54 + Double(i)/18, weeklyResetAt: reading.resetAt)
        }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(samples).write(to: url)
        let snapshot = UsageSnapshot(readings: [reading], lastRefreshedAt: now, state: .fresh, message: nil)
        let first = try UsageHistoryStore(fileURL: url).analyze(snapshot)
        XCTAssertEqual(first.forecasts.count, 1)
        XCTAssertNotNil(first.forecasts.first?.projected)
        XCTAssertEqual(first, try UsageHistoryStore(fileURL: url).analyze(snapshot))
        XCTAssertEqual(try UsageHistoryStore(fileURL: url).loadSamples(), samples)
    }
}
