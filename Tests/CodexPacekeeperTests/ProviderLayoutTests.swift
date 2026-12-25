import XCTest
@testable import CodexPacekeeper

final class ProviderLayoutTests: XCTestCase {
    func testDisplayChangesKeepSourceAndCompactPreference() {
        let source = DemoUsageSnapshots.make()[3]
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var layout = ProviderLayout(defaults: defaults)
        XCTAssertEqual(layout.visible, UsageProvider.allCases)
        layout.move(from: IndexSet(integer: 1), to: 0)
        XCTAssertEqual(layout.dashboard(from: source).providers.map(\.provider), [.claudeCode, .codex])
        layout.setVisible(.claudeCode, false)
        XCTAssertEqual(layout.dashboard(from: source).staleProviderCount, 0)
        XCTAssertEqual(layout.compactProvider(preferred: .claudeCode), .codex)
        layout.save(to: defaults)
        XCTAssertEqual(ProviderLayout(defaults: defaults), layout)
        layout.move(from: IndexSet(integer: 0), to: 2)
        XCTAssertEqual(layout.order, [.codex, .claudeCode])
        XCTAssertEqual(layout.visible, [.codex])
        layout.setVisible(.codex, false)
        XCTAssertTrue(layout.dashboard(from: source).providers.isEmpty)
        layout.setVisible(.claudeCode, true)
        XCTAssertEqual(layout.compactProvider(preferred: .claudeCode), .claudeCode)
        XCTAssertEqual(layout.dashboard(from: source).providers, [source.providers[1]])
    }

    func testIncompleteOrderAppendsMissingProvidersOnce() {
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(["unknown", "claudeCode", "claudeCode"], forKey: "providerOrder")
        XCTAssertEqual(ProviderLayout(defaults: defaults).order, [.claudeCode, .codex])
    }
}
