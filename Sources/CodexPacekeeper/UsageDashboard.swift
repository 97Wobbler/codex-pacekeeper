import CodexPacekeeperCore
import Foundation
import SwiftUI

enum UsageProvider: String, CaseIterable, Hashable, Identifiable {
    case codex
    case claudeCode

    static let notchCompactDefaultsKey = "notchCompactProvider"

    var id: String {
        rawValue
    }

    var displayName: String {
        switch self {
        case .codex:
            return "Codex"
        case .claudeCode:
            return "Claude"
        }
    }

    var menuBarCode: String {
        switch self {
        case .codex:
            return "CX"
        case .claudeCode:
            return "CL"
        }
    }
}

struct ProviderLayout: Equatable {
    private(set) var order: [UsageProvider]
    private var hidden: Set<UsageProvider>

    init(defaults: UserDefaults = .standard) {
        let saved = defaults.stringArray(forKey: "providerOrder") ?? []
        var seen = Set<UsageProvider>()
        order = (saved.compactMap(UsageProvider.init(rawValue:)) + UsageProvider.allCases)
            .filter { seen.insert($0).inserted }
        hidden = Set((defaults.stringArray(forKey: "hiddenProviders") ?? []).compactMap(UsageProvider.init(rawValue:)))
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(order.map(\.rawValue), forKey: "providerOrder")
        defaults.set(hidden.map(\.rawValue), forKey: "hiddenProviders")
    }

    var visible: [UsageProvider] {
        order.filter { !hidden.contains($0) }
    }

    mutating func setVisible(_ provider: UsageProvider, _ show: Bool) {
        if show {
            hidden.remove(provider)
        } else {
            hidden.insert(provider)
        }
    }

    mutating func move(from offsets: IndexSet, to destination: Int) {
        order.move(fromOffsets: offsets, toOffset: destination)
    }

    func compactProvider(preferred: UsageProvider) -> UsageProvider {
        visible.contains(preferred) ? preferred : visible.first ?? preferred
    }

    func dashboard(from source: UsageDashboardSnapshot) -> UsageDashboardSnapshot {
        let rows = visible.compactMap { source.providerSnapshot(for: $0) }
        return UsageDashboardSnapshot(providers: rows, fallback: rows.first?.snapshot ?? .placeholder)
    }
}

enum ClaudeUsageSourceMode: String, CaseIterable, Hashable, Identifiable {
    case statuslineOnly
    case statuslineWithDirectFallback

    static let defaultsKey = "claudeUsageSourceMode"
    static let directAccessAuthorizedDefaultsKey = "claudeDirectAccessAuthorized"

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .statuslineOnly:
            return "Statusline Only"
        case .statuslineWithDirectFallback:
            return "Statusline + Experimental Fallback"
        }
    }

    var usesDirectFallback: Bool {
        self == .statuslineWithDirectFallback
    }
}

struct ProviderUsageSnapshot: Equatable, Identifiable {
    let provider: UsageProvider
    let snapshot: UsageSnapshot

    var id: UsageProvider {
        provider
    }
}

struct UsageDashboardSnapshot: Equatable {
    let providers: [ProviderUsageSnapshot]
    let fallback: UsageSnapshot

    var extraContentHeight: CGFloat {
        let projections = providers.reduce(0) { count, provider in
            count + provider.snapshot.forecasts.filter { $0.projected != nil }.count
        }
        return resetCreditsHeight + CGFloat(projections * 18)
    }

    private var resetCreditsHeight: CGFloat {
        guard let snapshot = providerSnapshot(for: .codex)?.snapshot, snapshot.hasUsageData else { return 0 }
        let count = snapshot.resetCredits.map { ResetCredit.available($0, at: Date()).count } ?? 0
        return CGFloat(26 + count * 20)
    }

    var hasUsageData: Bool {
        !providers.isEmpty
    }

    var menuBarTitle: String {
        guard let mostUrgentProvider else {
            return fallback.menuBarTitle
        }

        if providers.count == 1 {
            return mostUrgentProvider.snapshot.menuBarTitle
        }

        return "PK \(mostUrgentProvider.provider.menuBarCode) \(mostUrgentProvider.snapshot.primary.deltaPercentagePoints.signedRounded)"
    }

    var stateSystemImageName: String {
        mostUrgentProvider?.snapshot.stateSystemImageName ?? fallback.stateSystemImageName
    }

    var primarySnapshot: UsageSnapshot {
        mostUrgentProvider?.snapshot ?? fallback
    }

    var primaryProviderSnapshot: ProviderUsageSnapshot? {
        mostUrgentProvider
    }

    func providerSnapshot(for provider: UsageProvider) -> ProviderUsageSnapshot? {
        providers.first { $0.provider == provider }
    }

    var staleProviderCount: Int {
        providers.filter { $0.snapshot.state != .fresh }.count
    }

    static var placeholder: UsageDashboardSnapshot {
        UsageDashboardSnapshot(
            providers: [ProviderUsageSnapshot(provider: .codex, snapshot: .placeholder)],
            fallback: .placeholder
        )
    }

    func withPaused(_ paused: Bool) -> UsageDashboardSnapshot {
        UsageDashboardSnapshot(
            providers: providers.map {
                ProviderUsageSnapshot(provider: $0.provider, snapshot: $0.snapshot.withPaused(paused))
            },
            fallback: fallback.withPaused(paused)
        )
    }

    private var mostUrgentProvider: ProviderUsageSnapshot? {
        let candidates = providers.filter { $0.snapshot.hasUsageData }
        let rankedProviders = candidates.isEmpty ? providers : candidates

        return rankedProviders.max { lhs, rhs in
            lhs.snapshot.paceRecommendation.status.urgencyRank < rhs.snapshot.paceRecommendation.status.urgencyRank
        }
    }
}

private extension PaceStatus {
    var urgencyRank: Int {
        switch self {
        case .easy:
            return 0
        case .steady:
            return 1
        case .tempo:
            return 2
        case .threshold:
            return 3
        case .redline:
            return 4
        }
    }
}

private extension Double {
    var signedRounded: String {
        let roundedValue = Int(rounded())
        return roundedValue >= 0 ? "+\(roundedValue)" : "\(roundedValue)"
    }
}
