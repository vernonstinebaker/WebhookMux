import SwiftUI

struct DestinationEditor: View {
    @Bindable var store: MuxStore
    let routeIndex: Int
    let destinationIndex: Int
    let onBack: () -> Void

    @State private var sheetState: EntrySheetState?
    @State private var entryToDelete: EntryRemoval?

    private var destination: Destination {
        store.config.routes[routeIndex].destinations[destinationIndex]
    }

    private var bodyMode: Binding<BodyMode> {
        Binding(
            get: { destination.body.mode },
            set: { newValue in
                store.config.routes[routeIndex].destinations[destinationIndex].body.mode = newValue
                store.save()
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsHeader(
                title: destination.name,
                description: "Delivery settings and payload values.",
                onBack: onBack
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SettingsSection(title: "Destination", icon: "paperplane.fill") {
                        SettingsField(label: "Name") {
                            StyledSettingsTextField(
                                text: $store.config.routes[routeIndex].destinations[destinationIndex].name,
                                placeholder: "Pushover"
                            )
                            .onChange(of: destination.name) { _, _ in store.save() }
                        }
                        SettingsToggle(
                            title: "Enabled",
                            description: "Deliver when the parent route matches.",
                            isOn: $store.config.routes[routeIndex].destinations[destinationIndex].enabled
                        )
                        .onChange(of: destination.enabled) { _, _ in store.save() }
                        SettingsField(label: "URL") {
                            StyledSettingsTextField(
                                text: $store.config.routes[routeIndex].destinations[destinationIndex].url,
                                placeholder: "https://example.invalid/webhook"
                            )
                            .onChange(of: destination.url) { _, _ in store.save() }
                        }
                        SettingsField(label: "Method") {
                            StyledSettingsTextField(
                                text: $store.config.routes[routeIndex].destinations[destinationIndex].method,
                                placeholder: "POST"
                            )
                            .onChange(of: destination.method) { _, _ in store.save() }
                        }
                        SettingsField(label: "Content type") {
                            StyledSettingsTextField(
                                text: $store.config.routes[routeIndex].destinations[destinationIndex].contentType,
                                placeholder: "application/json"
                            )
                            .onChange(of: destination.contentType) { _, _ in store.save() }
                        }
                        SettingsField(label: "Retries") {
                            StyledSettingsControl {
                                Stepper(
                                    "Retries: \(destination.retries)",
                                    value: $store.config.routes[routeIndex].destinations[destinationIndex].retries,
                                    in: 0...5
                                )
                                .onChange(of: destination.retries) { _, _ in store.save() }
                            }
                        }
                        SettingsField(label: "Body mode") {
                            StyledSettingsControl {
                                Picker("", selection: bodyMode) {
                                    ForEach(BodyMode.allCases, id: \.self) { mode in
                                        Text(mode.rawValue.capitalized).tag(mode)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                            }
                        }
                    }

                    EntrySection(
                        store: store,
                        container: .fields,
                        entries: destination.body.fields,
                        routeIndex: routeIndex,
                        destinationIndex: destinationIndex,
                        sheetState: $sheetState,
                        entryToDelete: $entryToDelete
                    )

                    EntrySection(
                        store: store,
                        container: .headers,
                        entries: destination.headers,
                        routeIndex: routeIndex,
                        destinationIndex: destinationIndex,
                        sheetState: $sheetState,
                        entryToDelete: $entryToDelete
                    )
                }
                .settingsPageInsets()
            }
            .cardListSwipeContainer()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .sheet(item: $sheetState) { state in
            EntrySheet(
                store: store,
                routeIndex: routeIndex,
                destinationIndex: destinationIndex,
                container: state.container,
                draft: state.draft
            )
        }
        .itemConfirmation(
            item: $entryToDelete,
            title: "Delete entry?",
            actionTitle: { "Delete \($0.key)" },
            message: { "\($0.key) will be removed from \($0.container.sectionTitle.lowercased())." }
        ) { removal in
            store.removeEntry(
                key: removal.key,
                container: removal.container,
                routeIndex: routeIndex,
                destinationIndex: destinationIndex
            )
        }
    }
}

/// A separate view per container keeps the parent's invalidation boundary small.
/// Rows use the shared card row with compact pencil/trash controls, a context
/// menu and non-full-swipe extras so removal always confirms.
private struct EntrySection: View {
    let store: MuxStore
    let container: EntryContainer
    let entries: [String: ValueSpec]
    let routeIndex: Int
    let destinationIndex: Int
    @Binding var sheetState: EntrySheetState?
    @Binding var entryToDelete: EntryRemoval?

    var body: some View {
        SettingsSection(
            title: container.sectionTitle,
            icon: container == .fields ? "curlybraces" : "number"
        ) {
            if entries.isEmpty {
                SettingsEmptyState(
                    title: "No \(container.itemName)s yet",
                    subtitle: "Add a \(container.itemName) to include it in this destination.",
                    systemImage: container == .fields ? "curlybraces" : "number"
                )
            } else {
                VStack(spacing: 8) {
                    ForEach(entries.keys.sorted(), id: \.self) { key in
                        SettingsCardRow(
                            icon: container == .fields ? "curlybraces" : "number",
                            title: key,
                            detail: kindLabel(entries[key]!),
                            onEdit: { edit(key) },
                            onRemove: { entryToDelete = EntryRemoval(key: key, container: container) }
                        )
                    }
                }
            }

            SettingsAddRow(title: "Add \(container.itemName)") {
                sheetState = EntrySheetState(container: container, draft: EntryDraft())
            }
        }
    }

    /// Reads the entry from the store at tap time so a row always edits the
    /// current value, even after an earlier rename.
    private func edit(_ key: String) {
        guard let spec = entries[key] else { return }
        sheetState = EntrySheetState(container: container, draft: EntryDraft(key: key, spec: spec))
    }

    private func kindLabel(_ spec: ValueSpec) -> String {
        switch spec {
        case .literal: return "literal"
        case .variable(let name): return "$\(name)"
        case .secret(let alias): return "secret: \(alias)"
        }
    }
}

private struct EntrySheetState: Identifiable {
    let id = UUID()
    let container: EntryContainer
    let draft: EntryDraft
}

private struct EntrySheet: View {
    @Bindable var store: MuxStore
    let routeIndex: Int
    let destinationIndex: Int
    let container: EntryContainer
    let draft: EntryDraft
    @Environment(\.dismiss) private var dismiss
    @State private var key: String
    @State private var kind: EntryKind
    @State private var value: String
    @State private var errorMessage: String?

    init(
        store: MuxStore,
        routeIndex: Int,
        destinationIndex: Int,
        container: EntryContainer,
        draft: EntryDraft
    ) {
        self.store = store
        self.routeIndex = routeIndex
        self.destinationIndex = destinationIndex
        self.container = container
        self.draft = draft
        _key = State(initialValue: draft.key)
        _kind = State(initialValue: draft.kind)
        _value = State(initialValue: draft.value)
        _errorMessage = State(initialValue: nil)
    }

    private var canSave: Bool {
        !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (kind != .secret || !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    var body: some View {
        EditorSheet(
            title: draft.originalKey == nil
                ? "Add \(container.itemName)"
                : "Edit \(container.itemName)",
            saveTitle: draft.originalKey == nil ? "Add" : "Save",
            canSave: canSave,
            errorMessage: errorMessage,
            cancel: { dismiss() },
            save: {
                var updated = draft
                updated.key = key
                updated.kind = kind
                updated.value = value
                if store.upsertEntry(
                    updated,
                    container: container,
                    routeIndex: routeIndex,
                    destinationIndex: destinationIndex
                ) {
                    dismiss()
                } else {
                    errorMessage = store.editError
                }
            }
        ) {
            SettingsField(label: container.itemName.capitalized) {
                StyledSettingsTextField(text: $key, placeholder: "Name")
            }
            SettingsField(label: "Kind") {
                StyledSettingsControl {
                    Picker("", selection: $kind) {
                        ForEach(EntryKind.allCases, id: \.self) { entryKind in
                            Text(entryKind.label).tag(entryKind)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                }
            }
            SettingsField(
                label: kind == .secret ? "Alias" : "Value",
                hint: kind == .secret ? "The Keychain alias is stored, never a value." : nil
            ) {
                StyledSettingsTextField(
                    text: $value,
                    placeholder: kind == .secret ? "Alias (stored, value never shown)" : "Value"
                )
            }
            Text("Known aliases: \(SecretAlias.all.joined(separator: ", "))")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
    }
}
