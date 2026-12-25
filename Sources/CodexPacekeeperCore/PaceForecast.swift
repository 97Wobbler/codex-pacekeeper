import Foundation

public struct PaceForecast: Equatable {
    public let projected: Double?
    public let level: Int
    public let profileDays: Int

    public var recommendation: PaceRecommendation { PaceRecommendation(level: level) }

    static func evaluate(_ reading: PaceReading, projected: Double?, recentRate: Double?,
                         previous: Int? = nil, profileDays: Int = 0) -> Self {
        let remaining = 100 - reading.actualPercent
        let durationHours = reading.limitWindowSeconds / 3600
        let hours = max(0, 1 - reading.recommendedPercent / 100) * durationHours
        let imminent = hours <= min(6, durationHours * 0.1)
        let score = projected ?? (100 + reading.deltaPercentagePoints)
        let cuts = projected == nil ? [65.0, 80, 90, 110, 120, 135] : [65.0, 80, 90, 105, 115, 130]
        var level = cuts.enumerated().filter { i, cut in i < 3 ? score >= cut : score > cut }.count - 3

        // A two-point dead band avoids toggling on small changes near a boundary.
        if let previous, abs(level - previous) == 1,
           abs(score - cuts[min(level, previous) + 3]) < 2 {
            level = previous
        }
        if imminent && remaining >= 5 && score <= 100 {
            level = min(level, -1)
        }
        if let rate = recentRate, rate > 0 {
            let runway = remaining / rate
            if runway < hours && runway <= 3 {
                level = max(level, runway <= 1 ? 3 : 1)
            }
        }
        if remaining <= 0 || (projected == nil && !imminent && reading.actualPercent >= 90) {
            level = 3
        }
        return Self(projected: projected, level: level, profileDays: profileDays)
    }
}

// A separate archive per provider. Only measured intervals train the local profile.
struct WindowHistory: Codable {
    struct Point: Codable {
        let time: Date
        let used: Double
        let reset: Date
    }
    struct Hour: Codable {
        var seconds = 0.0
        var usage = 0.0
        var estimatedSeconds = 0.0
        var estimatedUsage = 0.0
    }
    var hours: [Int: Hour] = [:]
    var points: [Point] = []
    var previous: Int?

    mutating func append(_ point: Point) {
        guard let last = points.last else { points = [point]; return }
        let dt = point.time.timeIntervalSince(last.time)
        guard dt > 0 else { return }
        let delta = point.used - last.used
        guard abs(point.reset.timeIntervalSince(last.reset)) <= 60, delta >= 0,
              dt <= 86400 else {
            points = [point]
            previous = nil
            return
        }
        var cursor = last.time.timeIntervalSince1970
        let end = point.time.timeIntervalSince1970
        while cursor < end {
            let key = Int(cursor / 3600)
            let next = min(end, Double(key + 1) * 3600)
            let span = next - cursor
            if dt > 300 {
                hours[key, default: Hour()].estimatedSeconds += span
                hours[key, default: Hour()].estimatedUsage += delta * span / dt
            } else {
                hours[key, default: Hour()].seconds += span
                hours[key, default: Hour()].usage += delta * span / dt
            }
            cursor = next
        }
        points.append(point)
    }

    // Interpolate the boundary only, preserving the total increase over each gap.
    func rate(over seconds: Double, directOnly: Bool) -> Double? {
        guard let last = points.last else { return nil }
        let start = last.time.addingTimeInterval(-seconds)
        var newer = last
        var estimated = 0.0
        for older in points.dropLast().reversed() {
            let dt = newer.time.timeIntervalSince(older.time)
            let span = newer.time.timeIntervalSince(max(start, older.time))
            if dt > 300 {
                if directOnly { break }
                estimated += span
            }
            if older.time <= start {
                guard estimated <= seconds * 0.6 else { return nil }
                let used = newer.used - (newer.used - older.used) * span / dt
                return (last.used - used) * 3600 / seconds
            }
            newer = older
        }
        let observed = last.time.timeIntervalSince(newer.time)
        guard directOnly, observed >= 1800 else { return nil }
        return (last.used - newer.used) * 3600 / observed
    }

    mutating func forecast(_ reading: PaceReading, at now: Date) -> PaceForecast {
        if let i = points.lastIndex(where: { now.timeIntervalSince($0.time) >= 86400 }), i > 0 {
            points.removeFirst(i)
        }
        let hour = Int(now.timeIntervalSince1970 / 3600)
        hours = hours.filter { $0.key >= hour - 56 * 24 }
        let horizon = max(0, reading.resetAt.timeIntervalSince(now) / 3600)
        // A full day for long windows, a quarter of the period for shorter ones.
        let span = min(86400, reading.limitWindowSeconds / 4)
        var projection: Double?
        var days = 0
        if span >= 300, let base = rate(over: span, directOnly: false) {
            var expected = base * horizon
            if let personal = profile(now: now, horizon: horizon, baseline: base) {
                days = personal.days
                expected = personal.usage
            }
            projection = reading.actualPercent + expected
        }
        let result = PaceForecast.evaluate(reading, projected: projection,
            recentRate: rate(over: 3600, directOnly: true), previous: previous, profileDays: days)
        previous = result.level
        return result
    }

    func profile(now: Date, horizon: Double, baseline: Double) -> (usage: Double, days: Int)? {
        guard hours.count >= 7 * 16, horizon > 0, horizon <= 24 * 56 else { return nil }
        let calendar = Calendar.current
        let complete = hours.filter { $0.value.seconds >= 2700 && $0.value.estimatedSeconds == 0 }
        let dates = Set(complete.keys.map { calendar.startOfDay(for: Date(timeIntervalSince1970: Double($0) * 3600)) })
        guard let firstHour = complete.keys.min() else { return nil }
        let first = Date(timeIntervalSince1970: Double(firstHour) * 3600)
        for days in [28, 14, 7] {
            guard now.timeIntervalSince(first) >= Double(days * 86400),
                  complete.count >= days * 16, dates.count >= days else { continue }
            func bucket(_ date: Date) -> Int {
                let group = days == 28 ? calendar.component(.weekday, from: date)
                    : (days == 14 && calendar.isDateInWeekend(date) ? 1 : 0)
                return group * 24 + calendar.component(.hour, from: date)
            }
            var groups: [Int: [Double]] = [:]
            for (key, cell) in complete {
                let date = Date(timeIntervalSince1970: Double(key) * 3600)
                groups[bucket(date), default: []].append(cell.usage * 3600 / cell.seconds)
            }
            let weight = days == 28 ? 0.65 : (days == 14 ? 0.45 : 0.25)
            var total = 0.0
            var matched = 0.0
            let start = now.timeIntervalSince1970
            let end = start + horizon * 3600
            for hour in Int(start / 3600)...Int(end / 3600) {
                let boundary = Double(hour) * 3600
                let date = Date(timeIntervalSince1970: boundary)
                let portion = (min(end, boundary + 3600) - max(start, boundary)) / 3600
                let values = groups[bucket(date)] ?? []
                if values.count >= 3 {
                    matched += portion
                    total += portion * values.reduce(0, +) / Double(values.count)
                } else {
                    total += portion * baseline
                }
            }
            if matched >= horizon * 0.6 {
                return (total * weight + baseline * horizon * (1 - weight), days)
            }
        }
        return nil
    }
}
