import SwiftUI

/// Setup's page for the coding agents, whose switches choose where the plugin goes.
extension SetupPage {
    var agents: some View {
        VStack(spacing: 14) {
            HStack(spacing: 18) {
                ForEach(model.agents) { row in
                    if let image = Agent.logo(for: row.logoKey) {
                        Image(nsImage: image).renderingMode(image.isTemplate ? .template : .original)
                            .resizable().aspectRatio(contentMode: .fit).frame(width: 44, height: 44)
                    }
                }
            }
            .padding(.top, 60).padding(.bottom, 6)
            .accessibilityHidden(true)
            Self.heading("Your coding agents", SettingsView.agentsLine)
            Self.form {
                Section {
                    ForEach(model.agents) { row in
                        // Setup only adds. Removing stays in the Settings window's Agents tab.
                        if row.installed {
                            LabeledContent {
                                Label("Installed", systemImage: "checkmark.circle.fill").foregroundStyle(Color.installed)
                            } label: {
                                AgentName(row: row)
                            }
                        } else {
                            Toggle(isOn: chosen(row.root)) { AgentName(row: row) }
                                .disabled(!row.hasTool)
                        }
                    }
                } footer: {
                    if model.claudeOn {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(ClaudeReadRule.setupNote)
                            if model.installsIntoClaude {
                                Text("Claude Code sessions already open need `/reload-plugins` to use it.")
                            }
                        }
                        .font(.caption).foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    private func chosen(_ root: URL) -> Binding<Bool> {
        Binding(get: { model.chosen.contains(root) },
                set: { on in if on { model.chosen.insert(root) } else { model.chosen.remove(root) } })
    }
}
