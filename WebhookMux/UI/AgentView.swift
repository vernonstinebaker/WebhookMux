import SwiftUI

struct AgentView: View {
    @Bindable var store: MuxStore

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsHeader(
                title: "Agent",
                description: "Listener settings, recent deliveries and dry-run launchd controls."
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SettingsSection(
                        title: "Listener",
                        icon: "network",
                        description: "The local endpoint the launcher will bind."
                    ) {
                        SettingsField(label: "Host") {
                            StyledSettingsTextField(text: $store.config.listen.host, placeholder: "127.0.0.1")
                                .onChange(of: store.config.listen.host) { _, _ in store.save() }
                        }
                        SettingsField(label: "Port") {
                            TextField("Port", value: $store.config.listen.port, format: .number)
                                .textFieldStyle(.plain)
                                .font(.system(size: 13, weight: .regular))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 11)
                                .background { InputSurface(cornerRadius: 12) }
                                .onChange(of: store.config.listen.port) { _, _ in store.save() }
                        }
                        SettingsToggle(
                            title: "Allow GET",
                            description: "Accept GET requests on all routes.",
                            isOn: $store.config.listen.allowGET
                        )
                        .onChange(of: store.config.listen.allowGET) { _, _ in store.save() }
                        Text("Binds \(store.config.listen.host):\(store.config.listen.port). Non-loopback hosts are an explicit opt-in.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }

                    SettingsSection(
                        title: "Recent Deliveries",
                        icon: "clock.arrow.circlepath",
                        description: "Redacted results from the capped delivery ring."
                    ) {
                        if store.logEntries.isEmpty {
                            SettingsEmptyState(
                                title: "No deliveries recorded yet",
                                subtitle: "Send a test event to see results here.",
                                systemImage: "clock.arrow.circlepath"
                            )
                        } else {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(Array(store.logEntries.suffix(20).enumerated()), id: \.offset) { _, entry in
                                    let code = entry.status.map(String.init) ?? "error"
                                    let summary = entry.route + " → " + entry.destination + " · " + code
                                    let detail = entry.timestamp + " · " + String(entry.attempts) + " attempt(s) · " + String(entry.durationMs) + " ms"
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(summary)
                                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                                        Text(detail)
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .textSelection(.enabled)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 9)
                                    .background { InputSurface(cornerRadius: 10) }
                                }
                            }
                        }

                        HStack(spacing: 10) {
                            Button("Refresh Log") { store.refreshLog() }
                                .buttonStyle(SettingsButtonStyle())
                            Spacer(minLength: 0)
                        }
                    }

                    SettingsSection(
                        title: "Agent Controls (Dry-Run Only)",
                        icon: "server.rack",
                        description: "Nothing is installed or bootstrapped in this build."
                    ) {
                        HStack(spacing: 10) {
                            Button("Dry-run Install") { store.dryRunInstallAgent() }
                                .buttonStyle(SettingsButtonStyle(isPrimary: true))
                            Button("Refresh Status") { store.refreshAgentStatus() }
                                .buttonStyle(SettingsButtonStyle())
                            Spacer(minLength: 0)
                        }

                        Text(store.agentMessage)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(store.agentCommandPreview(), id: \.self) { command in
                                Text(command)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(12)
                        .background { InputSurface(cornerRadius: 12) }

                        Text("Preview only. This build does not install a permanent agent or bootstrap launchd.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }

                    SettingsSection(title: "Status", icon: "dot.radiowaves.left.and.right") {
                        SettingsStatusLine(message: store.status)
                    }
                }
                .settingsPageInsets()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
