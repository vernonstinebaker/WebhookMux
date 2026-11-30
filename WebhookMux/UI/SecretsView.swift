import SwiftUI

struct SecretsView: View {
    @Bindable var store: MuxStore
    @State private var alias = ""
    @State private var value = ""

    var body: some View {
        Form {
            Section("Saved aliases") {
                ForEach(store.aliases, id: \.self) { saved in
                    HStack {
                        Image(systemName: "key.fill").foregroundStyle(.secondary)
                        Text(saved)
                        Spacer()
                        Text("set")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button("Delete", role: .destructive) {
                            store.deleteSecret(alias: saved)
                        }
                    }
                }
                if store.aliases.isEmpty {
                    Text("No secrets saved yet.").foregroundStyle(.secondary)
                }
            }

            Section("Set or replace") {
                TextField("Alias", text: $alias)
                SecureField("Value (masked after entry)", text: $value)
                Button("Save Secret") {
                    guard !alias.isEmpty else { return }
                    store.setSecret(value, alias: alias)
                    value = ""
                }
                Text("Known aliases: \(SecretAlias.all.joined(separator: ", "))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Status") {
                Text(store.status).font(.caption)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Secrets")
    }
}
