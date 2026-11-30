import SwiftUI

struct DestinationEditor: View {
    @Bindable var store: MuxStore
    let routeIndex: Int
    let destinationIndex: Int

    @State private var sheetState: EntrySheetState?
    @State private var entryToDelete: EntryRemoval?

    private var destination: Destination {
        store.config.routes[routeIndex].destinations[destinationIndex]
    }

    var body: some View {
        Form {
            Section("Destination") {
                TextField("Name", text: $store.config.routes[routeIndex].destinations[destinationIndex].name)
                    .onChange(of: destination.name) { _, _ in store.save() }
                Toggle("Enabled", isOn: $store.config.routes[routeIndex].destinations[destinationIndex].enabled)
                    .onChange(of: destination.enabled) { _, _ in store.save() }
                TextField("URL", text: $store.config.routes[routeIndex].destinations[destinationIndex].url)
                    .onChange(of: destination.url) { _, _ in store.save() }
                TextField("Method", text: $store.config.routes[routeIndex].destinations[destinationIndex].method)
                    .onChange(of: destination.method) { _, _ in store.save() }
                TextField("Content type", text: $store.config.routes[routeIndex].destinations[destinationIndex].contentType)
                    .onChange(of: destination.contentType) { _, _ in store.save() }
                Stepper("Retries: \(destination.retries)", value: $store.config.routes[routeIndex].destinations[destinationIndex].retries, in: 0...5)
                    .onChange(of: destination.retries) { _, _ in store.save() }
                Picker("Body mode", selection: Binding(
                    get: { destination.body.mode },
                    set: { newValue in
                        store.config.routes[routeIndex].destinations[destinationIndex].body.mode = newValue
                        store.save()
                    }
                )) {
                    ForEach(BodyMode.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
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
        .formStyle(.grouped)
        .navigationTitle(destination.name)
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
/// Each row is a unary view with compact pencil/trash controls, a context menu and
/// a swipe gesture; full-swipe delete is disabled so removal always confirms.
private struct EntrySection: View {
    let store: MuxStore
    let container: EntryContainer
    let entries: [String: ValueSpec]
    let routeIndex: Int
    let destinationIndex: Int
    @Binding var sheetState: EntrySheetState?
    @Binding var entryToDelete: EntryRemoval?

    var body: some View {
        Section {
            ForEach(entries.keys.sorted(), id: \.self) { key in
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(key)
                        Text(kindLabel(entries[key]!))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Button {
                        edit(key)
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
                        entryToDelete = EntryRemoval(key: key, container: container)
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
                        edit(key)
                    } label: {
                        Label("Edit", systemImage: "pencil")
                    }
                    Button(role: .destructive) {
                        entryToDelete = EntryRemoval(key: key, container: container)
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button {
                        edit(key)
                    } label: {
                        Label("Edit", systemImage: "pencil")
                    }
                    .tint(.blue)
                    Button(role: .destructive) {
                        entryToDelete = EntryRemoval(key: key, container: container)
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
            if entries.isEmpty {
                Text("No entries yet.").foregroundStyle(.secondary)
            }
            HStack {
                Button {
                    sheetState = EntrySheetState(container: container, draft: EntryDraft())
                } label: {
                    Label("Add \(container.itemName)", systemImage: "plus")
                }
                Spacer()
            }
            .padding(.top, 10)
        } header: {
            Text(container.sectionTitle)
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
            TextField(container.itemName.capitalized, text: $key)
            Picker("Kind", selection: $kind) {
                ForEach(EntryKind.allCases, id: \.self) { entryKind in
                    Text(entryKind.label).tag(entryKind)
                }
            }
            TextField(
                kind == .secret ? "Alias (stored, value never shown)" : "Value",
                text: $value
            )
            Text("Known aliases: \(SecretAlias.all.joined(separator: ", "))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
