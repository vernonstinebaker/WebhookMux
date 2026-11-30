import SwiftUI

struct AgentView: View {
    @Bindable var store: MuxStore

    var body: some View {
        Form {
            Section("Listener") {
                TextField("Host", text: $store.config.listen.host)
                    .onChange(of: store.config.listen.host) { _, _ in store.save() }
                TextField("Port", value: $store.config.listen.port, format: .number)
                    .onChange(of: store.config.listen.port) { _, _ in store.save() }
                Toggle("Allow GET", isOn: $store.config.listen.allowGET)
                    .onChange(of: store.config.listen.allowGET) { _, _ in store.save() }
                Text("Binds \(store.config.listen.host):\(store.config.listen.port). Non-loopback hosts are an explicit opt-in.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Recent deliveries") {
                ForEach(Array(store.logEntries.suffix(20).enumerated()), id: \.offset) { _, entry in
                    let code = entry.status.map(String.init) ?? "error"
                    let summary = entry.route + " → " + entry.destination + " · " + code
                    let detail = entry.timestamp + " · " + String(entry.attempts) + " attempt(s) · " + String(entry.durationMs) + " ms"
                    VStack(alignment: .leading) {
                        Text(summary)
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if store.logEntries.isEmpty {
                    Text("No deliveries recorded yet.").foregroundStyle(.secondary)
                }
                Button("Refresh Log") { store.refreshLog() }
            }

            Section("Agent controls (dry-run only)") {
                HStack {
                    Button("Dry-run Install") { store.dryRunInstallAgent() }
                    Button("Refresh Status") { store.refreshAgentStatus() }
                }
                Text(store.agentMessage).font(.caption)
                ForEach(store.agentCommandPreview(), id: \.self) { command in
                    Text(command).font(.system(size: 11, design: .monospaced))
                }
                Text("Preview only. This build does not install a permanent agent or bootstrap launchd.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Status") {
                Text(store.status).font(.caption)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Agent")
    }
}
