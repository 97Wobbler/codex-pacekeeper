import SwiftUI

struct PacekeeperSettings: View {
    @ObservedObject var app: AppDelegate

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Providers").font(.headline)
            List {
                ForEach(app.providerLayout.order) { provider in
                    HStack(spacing: 8) {
                        Image(systemName: "line.3.horizontal")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        Text(provider.displayName)
                        Spacer()
                        Toggle(provider.displayName, isOn: Binding(
                            get: { app.providerLayout.visible.contains(provider) },
                            set: { show in
                                app.editProviderLayout { $0.setVisible(provider, show) }
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    }
                    .frame(height: 24)
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .contentShape(Rectangle())
                }
                .onMove { offsets, destination in
                    app.editProviderLayout { $0.move(from: offsets, to: destination) }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 24)
            .frame(height: CGFloat(min(5, app.providerLayout.order.count)) * 24 + 10)

            Text(app.providerLayout.visible.isEmpty
                 ? "Turn on a provider to show the HUD."
                 : "Drag to reorder. Hiding a service keeps refreshes and alerts on.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider().padding(.vertical, 4)
            Text("HUD").font(.headline)
            HStack {
                Text("Style")
                Spacer()
                Picker("Style", selection: Binding(get: { app.hudDisplayMode }, set: app.setHUDDisplayMode)) {
                    ForEach(HUDDisplayMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }
            if app.hudDisplayMode == .floating {
                HStack {
                    Text("Collapse HUD")
                    Spacer()
                    Toggle("Collapse HUD", isOn: Binding(get: { app.isHUDCollapsed }, set: app.setHUDCollapsed))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
            } else if !app.providerLayout.visible.isEmpty {
                HStack {
                    Text("Compact Provider")
                    Spacer()
                    Picker("Compact Provider", selection: Binding(
                        get: { app.providerLayout.compactProvider(preferred: app.notchCompactProvider) },
                        set: app.setNotchCompactProvider
                    )) {
                        ForEach(app.providerLayout.visible) { provider in
                            Text(provider.displayName).tag(provider)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
            }

            Divider().padding(.vertical, 4)
            Text("Claude").font(.headline)
            Text("Usage Source")
            Picker("Usage Source", selection: Binding(
                get: { app.claudeUsageSourceMode }, set: app.setClaudeUsageSourceMode
            )) {
                ForEach(ClaudeUsageSourceMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .labelsHidden()
            .pickerStyle(.radioGroup)
            .padding(.leading, 12)

            if app.claudeUsageSourceMode.usesDirectFallback {
                Group {
                    HStack {
                        Text("Direct Access")
                        Spacer()
                        Button(app.claudeDirectAccessAuthorized ? "Reauthorize…" : "Authorize…",
                               action: app.authorizeClaudeDirectAccess)
                    }
                    if app.claudeDirectAccessAuthorized {
                        HStack {
                            Text("Saved Credentials")
                            Spacer()
                            Button("Forget", action: app.forgetClaudeDirectAccess)
                        }
                        HStack {
                            Text("Usage Data")
                            Spacer()
                            Button("Refresh", action: app.refreshClaudeDirectUsage)
                        }
                    }
                }
                .controlSize(.small)
            }
        }
        .padding(20)
        .frame(width: 400)
        .background(Color(nsColor: .windowBackgroundColor))
        .fixedSize(horizontal: false, vertical: true)
    }
}
