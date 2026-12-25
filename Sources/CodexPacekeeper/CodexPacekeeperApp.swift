import CodexPacekeeperCore
import SwiftUI

@MainActor
final class MenuBarState: ObservableObject {
    @Published var dashboard = UsageDashboardSnapshot.placeholder
}

@main
struct CodexPacekeeperApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var menuBarState = MenuBarState()

    var body: some Scene {
        let _ = appDelegate.setMenuBarState(menuBarState)

        MenuBarExtra(menuBarTitle, systemImage: menuBarIcon) {
            Toggle("Show HUD", isOn: Binding(
                get: { appDelegate.isHUDVisible },
                set: appDelegate.setHUDVisible
            ))
            Button("Refresh Now", action: appDelegate.refreshUsage)
                .keyboardShortcut("r")

            Divider()

            SettingsButton()
            Divider()

            Button("Quit") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
        .menuBarExtraStyle(.menu)

        Settings {
            PacekeeperSettings(app: appDelegate)
                .onAppear { NSApp.activate(ignoringOtherApps: true) }
        }
    }

    private var menuBarTitle: String {
        appDelegate.providerLayout.visible.isEmpty ? "PK" : menuBarState.dashboard.menuBarTitle
    }

    private var menuBarIcon: String {
        appDelegate.providerLayout.visible.isEmpty ? "eye.slash" : menuBarState.dashboard.stateSystemImageName
    }
}

private struct SettingsButton: View {
    var body: some View {
        if #available(macOS 14, *) {
            OpenSettingsButton()
        } else {
            Button("Settings…") {
                NSApp.activate(ignoringOtherApps: true)
                NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
            }
            .keyboardShortcut(",")
        }
    }
}

@available(macOS 14, *)
private struct OpenSettingsButton: View {
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button("Settings…") {
            NSApp.activate()
            openSettings()
        }
        .keyboardShortcut(",")
    }
}
