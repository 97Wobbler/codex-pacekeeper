import Foundation

public struct UsageSample: Codable, Equatable {
    public let timestamp: Date
    public let primaryUsedPercent: Double
    public let primaryResetAt: Date
    public let weeklyUsedPercent: Double
    public let weeklyResetAt: Date

    public init(
        timestamp: Date,
        primaryUsedPercent: Double,
        primaryResetAt: Date,
        weeklyUsedPercent: Double,
        weeklyResetAt: Date
    ) {
        self.timestamp = timestamp
        self.primaryUsedPercent = primaryUsedPercent
        self.primaryResetAt = primaryResetAt
        self.weeklyUsedPercent = weeklyUsedPercent
        self.weeklyResetAt = weeklyResetAt
    }

    public init(snapshot: UsageSnapshot) {
        self.init(
            timestamp: snapshot.lastRefreshedAt,
            primaryUsedPercent: snapshot.primary.actualPercent,
            primaryResetAt: snapshot.primary.resetAt,
            weeklyUsedPercent: snapshot.weekly.actualPercent,
            weeklyResetAt: snapshot.weekly.resetAt
        )
    }
}

public struct UsageTrend: Equatable {
    public let primaryPercentPointsPerHour: Double
    public let weeklyPercentPointsPerHour: Double
    public let sampleCount: Int
    public let interval: TimeInterval
}

public final class UsageHistoryStore {
    public static let defaultMaxAge: TimeInterval = 7 * 24 * 60 * 60
    public static let defaultMaxSamples = 2_000

    private let fileURL: URL
    private let maxAge: TimeInterval
    private let maxSamples: Int
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private var journal: ForecastJournal?

    public init(
        fileURL: URL = UsageHistoryStore.defaultFileURL(),
        maxAge: TimeInterval = UsageHistoryStore.defaultMaxAge,
        maxSamples: Int = UsageHistoryStore.defaultMaxSamples
    ) {
        self.fileURL = fileURL
        self.maxAge = maxAge
        self.maxSamples = maxSamples

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    public static func defaultFileURL() -> URL {
        let baseURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return baseURL
            .appendingPathComponent("Codex Pacekeeper", isDirectory: true)
            .appendingPathComponent("usage-samples.json", isDirectory: false)
    }

    public func record(_ sample: UsageSample) throws {
        var samples = try loadSamples()
        samples.append(sample)
        samples = Self.pruned(samples, now: sample.timestamp, maxAge: maxAge, maxSamples: maxSamples)
        try save(samples)
    }

    public func loadSamples() throws -> [UsageSample] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return []
        }

        let data = try Data(contentsOf: fileURL)
        return try decoder.decode([UsageSample].self, from: data)
    }

    public func recentTrend(now: Date = Date()) throws -> UsageTrend? {
        try Self.recentTrend(samples: loadSamples(), now: now)
    }

    public static func recentTrend(
        samples: [UsageSample],
        now: Date,
        preferredWindow: TimeInterval = 60 * 60,
        minimumInterval: TimeInterval = 5 * 60,
        resetTolerance: TimeInterval = 60
    ) -> UsageTrend? {
        let candidates = samples.filter { $0.timestamp <= now }
        guard let latest = candidates.max(by: { $0.timestamp < $1.timestamp }) else {
            return nil
        }

        let windowStart = now.addingTimeInterval(-preferredWindow)
        let filtered = candidates
            .filter { $0.timestamp >= windowStart && $0.timestamp <= now }
            .filter {
                abs($0.primaryResetAt.timeIntervalSince(latest.primaryResetAt)) <= resetTolerance
                    && abs($0.weeklyResetAt.timeIntervalSince(latest.weeklyResetAt)) <= resetTolerance
            }
            .sorted { $0.timestamp < $1.timestamp }

        guard let first = filtered.first, let last = filtered.last, first.timestamp < last.timestamp else {
            return nil
        }

        let interval = last.timestamp.timeIntervalSince(first.timestamp)
        guard interval >= minimumInterval else {
            return nil
        }

        let hours = interval / 3_600
        return UsageTrend(
            primaryPercentPointsPerHour: (last.primaryUsedPercent - first.primaryUsedPercent) / hours,
            weeklyPercentPointsPerHour: (last.weeklyUsedPercent - first.weeklyUsedPercent) / hours,
            sampleCount: filtered.count,
            interval: interval
        )
    }

    static func pruned(
        _ samples: [UsageSample],
        now: Date,
        maxAge: TimeInterval,
        maxSamples: Int
    ) -> [UsageSample] {
        let cutoff = now.addingTimeInterval(-maxAge)
        let recent = samples
            .filter { $0.timestamp >= cutoff }
            .sorted { $0.timestamp < $1.timestamp }

        guard recent.count > maxSamples else {
            return recent
        }

        return Array(recent.suffix(maxSamples))
    }

    private func save(_ samples: [UsageSample]) throws {
        let directoryURL = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        try encoder.encode(samples).write(to: fileURL, options: [.atomic])
    }
}

extension UsageHistoryStore {
    public func analyze(_ snapshot: UsageSnapshot) throws -> UsageSnapshot {
        guard snapshot.state == .fresh else { return snapshot }
        let url = fileURL.deletingPathExtension().appendingPathExtension("forecast-v1.json")
        let exists = FileManager.default.fileExists(atPath: url.path)
        var archive = exists ? try decoder.decode([String: WindowHistory].self, from: Data(contentsOf: url)) : [:]
        let legacy = exists ? [] : try loadSamples()
        let now = snapshot.lastRefreshedAt
        var copy = snapshot
        var endings: [String: WindowHistory.Point] = [:]
        for (key, history) in archive {
            if let last = history.points.last, last.time < last.reset, last.reset <= now {
                endings[key] = last
            }
        }
        archive = archive.filter { _, history in
            guard let last = history.points.last else { return false }
            return now.timeIntervalSince(last.time) <= 56 * 86400
        }
        var changed = false
        copy.forecasts = snapshot.readings.map { reading in
            let key = "\(reading.label):\(reading.limitWindowSeconds)"
            var history = archive[key] ?? WindowHistory()
            for sample in legacy where sample.timestamp < now {
                let used: Double
                if abs(sample.primaryResetAt.timeIntervalSince(reading.resetAt)) <= 60 {
                    used = sample.primaryUsedPercent
                } else if abs(sample.weeklyResetAt.timeIntervalSince(reading.resetAt)) <= 60 {
                    used = sample.weeklyUsedPercent
                } else { continue }
                history.append(.init(time: sample.timestamp, used: used, reset: reading.resetAt))
            }
            if let last = history.points.last, last.time > now {
                return PaceForecast.evaluate(reading, projected: nil, recentRate: nil)
            }
            if let last = history.points.last, last.time < now,
               last.time < last.reset, abs(last.reset.timeIntervalSince(reading.resetAt)) > 60 {
                endings[key] = last
            }
            if history.points.last?.time != now { changed = true }
            history.append(.init(time: now, used: reading.actualPercent, reset: reading.resetAt))
            let result = history.forecast(reading, at: now)
            archive[key] = history
            return result
        }
        if changed {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            do {
                try recordForecasts(copy, endings: endings)
            } catch {
                NSLog("Pacekeeper could not save the forecast journal: %@", error.localizedDescription)
            }
            try encoder.encode(archive).write(to: url, options: .atomic)
        }
        return copy
    }

    private func recordForecasts(_ snapshot: UsageSnapshot, endings: [String: WindowHistory.Point]) throws {
        let url = fileURL.deletingPathExtension().appendingPathExtension("predictions-v1.json")
        if journal == nil {
            journal = FileManager.default.fileExists(atPath: url.path)
                ? try decoder.decode(ForecastJournal.self, from: Data(contentsOf: url))
                : ForecastJournal()
        }
        guard var updated = journal, updated.record(snapshot, endings: endings) else { return }
        let compact = JSONEncoder()
        compact.dateEncodingStrategy = .iso8601
        try compact.encode(updated).write(to: url, options: .atomic)
        journal = updated
    }
}

struct ForecastJournal: Codable {
    struct Entry: Codable {
        let timestamp: Date
        let resetAt: Date
        let usedPercent: Double
        let projectedPercent: Double
        let recommendation: String
        let algorithmVersion: Int
    }

    var predictions: [String: [Entry]] = [:]
    var finalObservations: [String: [WindowHistory.Point]] = [:]

    // The existing history already persists the latest point while a limit is active.
    mutating func record(_ snapshot: UsageSnapshot, endings: [String: WindowHistory.Point]) -> Bool {
        let now = snapshot.lastRefreshedAt
        let cutoff = now.addingTimeInterval(-90 * 86400)
        var changed = false
        for (key, point) in endings where point.time >= cutoff {
            if let last = finalObservations[key]?.last, last.time >= point.time { continue }
            finalObservations[key, default: []].append(point)
            changed = true
        }
        for (index, reading) in snapshot.readings.enumerated() {
            guard now < reading.resetAt, let projected = snapshot.forecast(at: index).projected else { continue }
            let key = "\(reading.label):\(reading.limitWindowSeconds)"
            if let last = predictions[key]?.last {
                guard now > last.timestamp else { continue }
                if abs(last.resetAt.timeIntervalSince(reading.resetAt)) <= 60,
                   now.timeIntervalSince(last.timestamp) < 3600 { continue }
            }
            predictions[key, default: []].append(Entry(
                timestamp: now, resetAt: reading.resetAt, usedPercent: reading.actualPercent,
                projectedPercent: projected, recommendation: snapshot.paceRecommendation.action,
                algorithmVersion: 1
            ))
            changed = true
        }
        for key in predictions.keys where predictions[key]?.first?.timestamp ?? now < cutoff {
            predictions[key]?.removeAll { $0.timestamp < cutoff }
            changed = true
        }
        for key in finalObservations.keys where finalObservations[key]?.first?.time ?? now < cutoff {
            finalObservations[key]?.removeAll { $0.time < cutoff }
            changed = true
        }
        return changed
    }
}
