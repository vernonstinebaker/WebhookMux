import SwiftUI

struct SecretsView: View {
    @Bindable var store: MuxStore
    @State private var draft: SecretDraft?
    @State private var aliasToDelete: SecretRemoval?

    var body: some View {
        List {
            Section("Saved aliases") {
                ForEach(store.aliases, id: \.self) { saved in
                    HStack(spacing: 6) {
                        Image(systemName: "key.fill").foregroundStyle(.secondary)
                        Text(saved)
                        Spacer(minLength: 4)
                        Button {
                            draft = SecretDraft(alias: saved)
                        } label: {
                            Image(systemName: "pencil")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .frame(width: 28, height: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Edit")
                        Button {
                            aliasToDelete = SecretRemoval(alias: saved)
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .frame(width: 28, height: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Remove")
                    }
                    .contextMenu {
                        Button {
                            draft = SecretDraft(alias: saved)
                        } label: {
                            Label("Edit", systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            aliasToDelete = SecretRemoval(alias: saved)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button {
                            draft = SecretDraft(alias: saved)
                        } label: {
                            Label("Edit", systemImage: "pencil")
                        }
                        .tint(.blue)
                        Button(role: .destructive) {
                            aliasToDelete = SecretRemoval(alias: saved)
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
                if store.aliases.isEmpty {
                    Text("No secrets saved yet.").foregroundStyle(.secondary)
                }
                HStack {
                    Button {
                        draft = SecretDraft(alias: "")
                    } label: {
                        Label("Add Secret", systemImage: "plus")
                    }
                    Spacer()
                }
                .padding(.top, 10)
            }

            Section("Known aliases") {
                Text(SecretAlias.all.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Status") {
                Text(store.status).font(.caption)
            }
        }
        .navigationTitle("Secrets")
        .sheet(item: $draft) { draft in
            SecretEditor(store: store, draft: draft)
        }
        .itemConfirmation(
            item: $aliasToDelete,
            title: "Delete secret?",
            actionTitle: { "Delete \($0.alias)" },
            message: { "The secret for \($0.alias) will be removed from the Keychain." }
        ) { removal in
            store.deleteSecret(alias: removal.alias)
        }
    }
}

/// A fresh draft for each sheet presentation: add starts empty, edit prefills the
/// alias. The value is always empty, and dismissing discards the draft entirely.
private struct SecretDraft: Identifiable {
    let id = UUID()
    let alias: String
}

private struct SecretEditor: View {
    @Bindable var store: MuxStore
    let draft: SecretDraft
    @Environment(\.dismiss) private var dismiss
    @State private var alias: String
    @State private var value: String

    init(store: MuxStore, draft: SecretDraft) {
        self.store = store
        self.draft = draft
        self._alias = State(initialValue: draft.alias)
        self._value = State(initialValue: "")
    }

    private var canSave: Bool {
        !alias.isEmpty && !value.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(draft.alias.isEmpty ? "Add Secret" : "Edit Secret")
                .font(.headline)

            Form {
                TextField("Alias", text: $alias)
                    // Keep macOS Passwords from attaching to the adjacent secure field.
                    .textContentType(nil)
                    .autocorrectionDisabled()
                SecureField(
                    draft.alias.isEmpty ? "Value (masked after entry)" : "Enter a new value to replace",
                    text: $value
                )
                .textContentType(nil)
                Text("Known aliases: \(SecretAlias.all.joined(separator: ", "))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            .frame(minWidth: 380, minHeight: 140)

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(draft.alias.isEmpty ? "Save" : "Replace") {
                    guard canSave else { return }
                    if store.setSecret(value, alias: alias) {
                        dismiss()
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
        }
        .padding()
    }
}
