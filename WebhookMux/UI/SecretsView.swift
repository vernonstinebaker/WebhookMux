import SwiftUI

struct SecretsView: View {
    @Bindable var store: MuxStore
    @State private var draft: SecretDraft?
    @State private var aliasToDelete: SecretRemoval?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsHeader(
                title: "Secrets",
                description: "Keychain-backed values referenced by alias. Values stay masked."
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SettingsSection(
                        title: "Configured Secrets",
                        icon: "key.fill",
                        description: "Only alias names are stored in the configuration file."
                    ) {
                        if store.aliases.isEmpty {
                            SettingsEmptyState(
                                title: "No secrets saved yet",
                                subtitle: "Add a secret to store its value in the Keychain.",
                                systemImage: "key.slash"
                            )
                        } else {
                            VStack(spacing: 8) {
                                ForEach(store.aliases, id: \.self) { alias in
                                    SettingsCardRow(
                                        icon: "key.fill",
                                        title: alias,
                                        footnote: "Stored in the Keychain",
                                        onEdit: { draft = SecretDraft(alias: alias) },
                                        onRemove: { aliasToDelete = SecretRemoval(alias: alias) }
                                    )
                                }
                            }
                        }

                        SettingsAddRow(title: "Add Secret", action: { draft = SecretDraft(alias: "") })
                    }

                    SettingsSection(title: "Known aliases", icon: "info.circle") {
                        Text(SecretAlias.all.joined(separator: ", "))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    SettingsSection(title: "Status", icon: "dot.radiowaves.left.and.right") {
                        SettingsStatusLine(message: store.status)
                    }
                }
                .settingsPageInsets()
            }
            .cardListSwipeContainer()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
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
        EditorSheet(
            title: draft.alias.isEmpty ? "Add Secret" : "Edit Secret",
            saveTitle: draft.alias.isEmpty ? "Save" : "Replace",
            canSave: canSave,
            cancel: { dismiss() },
            save: {
                guard canSave else { return }
                if store.setSecret(value, alias: alias) {
                    dismiss()
                }
            }
        ) {
            SettingsField(label: "Alias") {
                StyledSettingsTextField(text: $alias, placeholder: "pushover-token")
                    .textContentType(nil)
                    .autocorrectionDisabled()
            }
            SettingsField(
                label: "Value",
                hint: draft.alias.isEmpty
                    ? "Masked after entry."
                    : "Enter a new value to replace the stored one."
            ) {
                StyledSecureSettingsTextField(
                    text: $value,
                    placeholder: draft.alias.isEmpty ? "Value (masked after entry)" : "Enter a new value to replace"
                )
                .textContentType(nil)
                .autocorrectionDisabled()
            }
            Text("Known aliases: \(SecretAlias.all.joined(separator: ", "))")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }
}
