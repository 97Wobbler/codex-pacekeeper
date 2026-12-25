import Foundation

public struct UsageWindow: Equatable {
    public let label: String
    public let usedPercent: Double
    public let resetAt: Date
    public let limitWindowSeconds: TimeInterval

    public init(label: String, usedPercent: Double, resetAt: Date, limitWindowSeconds: TimeInterval) {
        self.label = label
        self.usedPercent = usedPercent
        self.resetAt = resetAt
        self.limitWindowSeconds = limitWindowSeconds
    }

    public func pace(at now: Date) -> PaceReading {
        let windowStart = resetAt.addingTimeInterval(-limitWindowSeconds)
        let elapsed = now.timeIntervalSince(windowStart)
        let recommended = (elapsed / limitWindowSeconds * 100).clamped(to: 0...100)
        let actual = usedPercent.clamped(to: 0...100)
        let delta = actual - recommended

        return PaceReading(
            label: label,
            actualPercent: actual,
            recommendedPercent: recommended,
            deltaPercentagePoints: delta,
            resetAt: resetAt,
            limitWindowSeconds: limitWindowSeconds,
            status: PaceStatus.status(forActualPercent: actual, deltaPercentagePoints: delta),
            isPaused: false
        )
    }
}

public struct PaceReading: Equatable {
    public let label: String
    public let actualPercent: Double
    public let recommendedPercent: Double
    public let deltaPercentagePoints: Double
    public let resetAt: Date
    public let limitWindowSeconds: TimeInterval
    public let status: PaceStatus
    public let isPaused: Bool

    public init(
        label: String,
        actualPercent: Double,
        recommendedPercent: Double,
        deltaPercentagePoints: Double,
        resetAt: Date,
        limitWindowSeconds: TimeInterval = 5 * 60 * 60,
        status: PaceStatus,
        isPaused: Bool
    ) {
        self.label = label
        self.actualPercent = actualPercent
        self.recommendedPercent = recommendedPercent
        self.deltaPercentagePoints = deltaPercentagePoints
        self.resetAt = resetAt
        self.limitWindowSeconds = limitWindowSeconds
        self.status = status
        self.isPaused = isPaused
    }

    public var menuBarTitle: String {
        if isPaused {
            return "PK paused"
        }

        return "PK \(deltaPercentagePoints.signedRounded)"
    }

    public var guidance: String {
        if isPaused {
            return "Paused"
        }

        if status == .steady {
            return "Hold this pace"
        }

        if deltaPercentagePoints < 0 {
            switch status {
            case .easy, .tempo:
                return "Pick up pace"
            case .threshold:
                return "Push harder"
            case .redline:
                return "Use more now"
            case .steady:
                return "Hold this pace"
            }
        }

        switch status {
        case .easy:
            return "Pick up pace"
        case .steady:
            return "Hold this pace"
        case .tempo:
            return "Ease up soon"
        case .threshold:
            return "Taper recommended"
        case .redline:
            return "Short efforts only"
        }
    }

    public func withPaused(_ paused: Bool) -> PaceReading {
        PaceReading(
            label: label,
            actualPercent: actualPercent,
            recommendedPercent: recommendedPercent,
            deltaPercentagePoints: deltaPercentagePoints,
            resetAt: resetAt,
            limitWindowSeconds: limitWindowSeconds,
            status: status,
            isPaused: paused
        )
    }
}

public struct PaceRecommendation: Equatable {
    public enum Direction: Equatable {
        case speedUp
        case hold
        case slowDown

        public var systemImageName: String {
            switch self {
            case .speedUp:
                return "flame.fill"
            case .hold:
                return "figure.run"
            case .slowDown:
                return "snowflake"
            }
        }
    }

    public let action: String
    public let guidance: String
    public let status: PaceStatus
    public let direction: Direction

    public init(primary: PaceReading, weekly: PaceReading, trend: UsageTrend? = nil) {
        let first = PaceForecast.evaluate(primary, projected: nil, recentRate: trend?.primaryPercentPointsPerHour)
        let second = PaceForecast.evaluate(weekly, projected: nil, recentRate: trend?.weeklyPercentPointsPerHour)
        self.init(level: max(first.level, second.level), paused: primary.isPaused || weekly.isPaused)
    }

    init(level: Int, paused: Bool = false) {
        if paused {
            self.init(action: "Paused", status: .steady, direction: .hold)
            return
        }
        let actions = ["Use more now", "Push harder", "Pick up pace", "Hold this pace",
                       "Ease up soon", "Taper recommended", "Short efforts only"]
        let statuses: [PaceStatus] = [.steady, .tempo, .threshold, .redline]
        self.init(action: actions[level + 3], status: statuses[abs(level)],
                  direction: level == 0 ? .hold : (level < 0 ? .speedUp : .slowDown))
    }

    private init(action: String, status: PaceStatus, direction: Direction) {
        self.action = action
        self.guidance = action
        self.status = status
        self.direction = direction
    }

}

public enum UsageSnapshotState: String, Equatable {
    case loading
    case fresh
    case stale
    case error
}

public enum PaceStatus: String, Equatable {
    case easy
    case steady
    case tempo
    case threshold
    case redline

    public static func status(forActualPercent actualPercent: Double, deltaPercentagePoints delta: Double) -> PaceStatus {
        let distance = abs(delta)

        if distance > 35 || actualPercent >= 90 {
            return .redline
        }

        if distance > 20 {
            return .threshold
        }

        if distance > 10 {
            return .tempo
        }

        return .steady
    }

    public var systemImageName: String {
        switch self {
        case .easy:
            return "figure.run"
        case .steady:
            return "flag.checkered"
        case .tempo:
            return "speedometer"
        case .threshold:
            return "exclamationmark.triangle"
        case .redline:
            return "flame"
        }
    }
}

public struct UsageSnapshot: Equatable {
    public var resetCredits: [ResetCredit]? = nil
    // Compatibility accessors for existing clients. Analysis uses the actual list.
    public var primary: PaceReading { readings[0] }
    public var weekly: PaceReading { readings[readings.count - 1] }
    public internal(set) var forecasts: [PaceForecast] = []
    public let readings: [PaceReading]
    public let lastRefreshedAt: Date
    public let state: UsageSnapshotState
    public let message: String?
    public let trend: UsageTrend?

    public init(
        primary: PaceReading,
        weekly: PaceReading,
        lastRefreshedAt: Date,
        state: UsageSnapshotState,
        message: String?,
        trend: UsageTrend? = nil
    ) {
        self.init(
            readings: [primary, weekly],
            lastRefreshedAt: lastRefreshedAt,
            state: state,
            message: message,
            trend: trend
        )
    }

    public init(
        readings: [PaceReading],
        lastRefreshedAt: Date,
        state: UsageSnapshotState,
        message: String?,
        trend: UsageTrend? = nil
    ) {
        precondition(!readings.isEmpty, "UsageSnapshot requires at least one reading")

        self.readings = readings
        self.lastRefreshedAt = lastRefreshedAt
        self.state = state
        self.message = message
        self.trend = trend
    }

    public var isStale: Bool {
        state == .stale
    }

    public var hasUsageData: Bool {
        state == .fresh || state == .stale
    }

    public var paceRecommendation: PaceRecommendation {
        let level = readings.indices.map { forecast(at: $0).level }.max() ?? 0
        return PaceRecommendation(level: level, paused: primary.isPaused)
    }

    public func forecast(at index: Int) -> PaceForecast {
        if forecasts.indices.contains(index) { return forecasts[index] }
        let rate = index == 0 ? trend?.primaryPercentPointsPerHour : trend?.weeklyPercentPointsPerHour
        return PaceForecast.evaluate(readings[index], projected: nil, recentRate: rate)
    }

    public var menuBarTitle: String {
        switch state {
        case .loading:
            return "PK ..."
        case .error:
            return "PK ?"
        case .fresh, .stale:
            return primary.menuBarTitle
        }
    }

    public var stateLabel: String {
        switch state {
        case .loading:
            return "loading"
        case .fresh:
            return "fresh"
        case .stale:
            return "stale"
        case .error:
            return "error"
        }
    }

    public var stateSystemImageName: String {
        switch state {
        case .loading:
            return "hourglass"
        case .error:
            return "questionmark.circle"
        case .fresh, .stale:
            return paceRecommendation.direction.systemImageName
        }
    }

    public static var placeholder: UsageSnapshot {
        let now = Date()
        let fiveHours: TimeInterval = 5 * 60 * 60
        let week: TimeInterval = 7 * 24 * 60 * 60

        return UsageSnapshot(
            primary: UsageWindow(
                label: "5h",
                usedPercent: 0,
                resetAt: now.addingTimeInterval(fiveHours),
                limitWindowSeconds: fiveHours
            ).pace(at: now),
            weekly: UsageWindow(
                label: "week",
                usedPercent: 0,
                resetAt: now.addingTimeInterval(week),
                limitWindowSeconds: week
            ).pace(at: now),
            lastRefreshedAt: now,
            state: .loading,
            message: "Fetching usage",
            trend: nil
        )
    }

    public static func unavailable(now: Date = Date(), message: String) -> UsageSnapshot {
        let fiveHours: TimeInterval = 5 * 60 * 60
        let week: TimeInterval = 7 * 24 * 60 * 60

        return UsageSnapshot(
            primary: UsageWindow(
                label: "5h",
                usedPercent: 0,
                resetAt: now.addingTimeInterval(fiveHours),
                limitWindowSeconds: fiveHours
            ).pace(at: now),
            weekly: UsageWindow(
                label: "week",
                usedPercent: 0,
                resetAt: now.addingTimeInterval(week),
                limitWindowSeconds: week
            ).pace(at: now),
            lastRefreshedAt: now,
            state: .error,
            message: message,
            trend: nil
        )
    }

    public func withPaused(_ paused: Bool) -> UsageSnapshot {
        var copy = UsageSnapshot(
            readings: readings.map { $0.withPaused(paused) },
            lastRefreshedAt: lastRefreshedAt,
            state: state,
            message: message,
            trend: trend
        )
        copy.forecasts = forecasts
        copy.resetCredits = resetCredits
        return copy
    }

    public func markingStale(message: String) -> UsageSnapshot {
        var copy = UsageSnapshot(
            readings: readings,
            lastRefreshedAt: lastRefreshedAt,
            state: .stale,
            message: message,
            trend: trend
        )
        copy.forecasts = forecasts
        copy.resetCredits = resetCredits
        return copy
    }

    public func withTrend(_ trend: UsageTrend?) -> UsageSnapshot {
        var copy = UsageSnapshot(
            readings: readings,
            lastRefreshedAt: lastRefreshedAt,
            state: state,
            message: message,
            trend: trend
        )
        copy.forecasts = forecasts
        copy.resetCredits = resetCredits
        return copy
    }
}

private extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        min(max(self, range.lowerBound), range.upperBound)
    }

    var signedRounded: String {
        let roundedValue = Int(rounded())
        return roundedValue >= 0 ? "+\(roundedValue)" : "\(roundedValue)"
    }
}
