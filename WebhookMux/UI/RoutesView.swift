import SwiftUI

struct RoutesView: View {
    @Bindable var store: MuxStore
    @State private var draft: RouteDraft?
    @State private var routeToDelete: Route?

    var body: some View {
        List {
            Section {
                ForEach(store.config.routes) { route in
                    HStack(spacing: 6) {
                        NavigationLink(value: route.id) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(route.name)
                                    .font(.headline)
                                Text("\(route.path) · \(route.destinations.filter { $0.enabled }.count) of \(route.destinations.count) enabled")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 4)
                        Button {
                            draft = RouteDraft(route: route)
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
                            routeToDelete = route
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
                            draft = RouteDraft(route: route)
                        } label: {
                            Label("Edit", systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            routeToDelete = route
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button {
                            draft = RouteDraft(route: route)
                        } label: {
                            Label("Edit", systemImage: "pencil")
                        }
                        .tint(.blue)
                        Button(role: .destructive) {
                            routeToDelete = route
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            } header: {
                HStack {
                    Text("Named routes")
                    Spacer()
                    Button("Reload") { store.load() }
                }
            }
        }
        HStack {
            Button {
                draft = RouteDraft()
            } label: {
                Label("Add Route", systemImage: "plus")
            }
            Spacer()
        }
        .padding(.top, 10)
        .navigationTitle("Routes")
        .sheet(item: $draft) { draft in
            RouteSheet(store: store, draft: draft)
        }
        .itemConfirmation(
            item: $routeToDelete,
            title: "Delete route?",
            actionTitle: { "Delete \($0.name)" },
            message: { "The route '\($0.name)' and its destinations will be removed." }
        ) { route in
            store.removeRoute(id: route.id)
        }
        .navigationDestination(for: String.self) { routeID in
            if let index = store.config.routes.firstIndex(where: { $0.id == routeID }) {
                RouteEditorView(store: store, routeIndex: index)
            }
        }
    }
}

private struct RouteSheet: View {
    @Bindable var store: MuxStore
    let draft: RouteDraft
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var path: String
    @State private var methods: String
    @State private var errorMessage: String?

    init(store: MuxStore, draft: RouteDraft) {
        self.store = store
        self.draft = draft
        _name = State(initialValue: draft.name)
        _path = State(initialValue: draft.path)
        _methods = State(initialValue: draft.methods)
        _errorMessage = State(initialValue: nil)
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !RouteDraft.parseMethods(methods).isEmpty
    }

    var body: some View {
        EditorSheet(
            title: draft.originalID == nil ? "Add Route" : "Edit Route",
            saveTitle: draft.originalID == nil ? "Add" : "Save",
            canSave: canSave,
            errorMessage: errorMessage,
            cancel: { dismiss() },
            save: {
                var updated = draft
                updated.name = name
                updated.path = path
                updated.methods = methods
                if store.upsertRoute(updated) {
                    dismiss()
                } else {
                    errorMessage = store.editError
                }
            }
        ) {
            TextField("Name", text: $name)
            TextField("Listen path (e.g. /ping)", text: $path)
            TextField("Methods (comma separated)", text: $methods)
            Text("Allowed methods: GET, POST, PUT, PATCH, DELETE.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

private struct DestinationLinkValue: Hashable {
    let routeID: String
    let destinationID: String
}

struct RouteEditorView: View {
    @Bindable var store: MuxStore
    let routeIndex: Int
    @State private var draft: DestinationDraft?
    @State private var destinationToDelete: Destination?

    private var route: Route { store.config.routes[routeIndex] }

    var body: some View {
        Form {
            Section("Destinations") {
                ForEach(route.destinations) { destination in
                    HStack(spacing: 6) {
                        NavigationLink(value: DestinationLinkValue(
                            routeID: route.id,
                            destinationID: destination.id
                        )) {
                            HStack {
                                Image(systemName: destination.enabled ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(destination.enabled ? .green : .secondary)
                                VStack(alignment: .leading) {
                                    Text(destination.name)
                                    Text("\(destination.enabled ? "Enabled" : "Disabled") · \(urlHost(destination.url))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                        Spacer(minLength: 4)
                        Button {
                            draft = DestinationDraft(destination: destination)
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
                            destinationToDelete = destination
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
                            draft = DestinationDraft(destination: destination)
                        } label: {
                            Label("Edit", systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            destinationToDelete = destination
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button {
                            draft = DestinationDraft(destination: destination)
                        } label: {
                            Label("Edit", systemImage: "pencil")
                        }
                        .tint(.blue)
                        Button(role: .destructive) {
                            destinationToDelete = destination
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
                if route.destinations.isEmpty {
                    Text("No destinations yet.").foregroundStyle(.secondary)
                }
                HStack {
                    Button {
                        draft = DestinationDraft()
                    } label: {
                        Label("Add Destination", systemImage: "plus")
                    }
                    Spacer()
                }
                .padding(.top, 10)
            }

            Section("Allow GET") {
                Toggle("Allow GET (all routes)", isOn: $store.config.listen.allowGET)
                    .onChange(of: store.config.listen.allowGET) { _, _ in store.save() }
            }

            Section("Verification") {
                Button("Send Test Event") {
                    Task { await store.sendTestEvent(for: route.id) }
                }
                Text("Posts to \(route.path)?wait=true on the local listener. Never add ?wait=true to the real Ping webhook.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Status") {
                Text(store.status).font(.caption)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(route.name)
        .sheet(item: $draft) { draft in
            DestinationSheet(store: store, routeID: route.id, draft: draft)
        }
        .itemConfirmation(
            item: $destinationToDelete,
            title: "Delete destination?",
            actionTitle: { "Delete \($0.name)" },
            message: { "The destination '\($0.name)' will be removed from this route." }
        ) { destination in
            store.removeDestination(routeID: route.id, destinationID: destination.id)
        }
        .navigationDestination(for: DestinationLinkValue.self) { value in
            if let routeIndex = store.config.routes.firstIndex(where: { $0.id == value.routeID }),
               let destinationIndex = store.config.routes[routeIndex].destinations.firstIndex(where: { $0.id == value.destinationID }) {
                DestinationEditor(store: store, routeIndex: routeIndex, destinationIndex: destinationIndex)
            }
        }
    }
}

private struct DestinationSheet: View {
    @Bindable var store: MuxStore
    let routeID: String
    let draft: DestinationDraft
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var enabled: Bool
    @State private var url: String
    @State private var method: String
    @State private var contentType: String
    @State private var retries: Int
    @State private var bodyMode: BodyMode
    @State private var errorMessage: String?

    init(store: MuxStore, routeID: String, draft: DestinationDraft) {
        self.store = store
        self.routeID = routeID
        self.draft = draft
        _name = State(initialValue: draft.name)
        _enabled = State(initialValue: draft.enabled)
        _url = State(initialValue: draft.url)
        _method = State(initialValue: draft.method)
        _contentType = State(initialValue: draft.contentType)
        _retries = State(initialValue: draft.retries)
        _bodyMode = State(initialValue: draft.bodyMode)
        _errorMessage = State(initialValue: nil)
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        EditorSheet(
            title: draft.originalID == nil ? "Add Destination" : "Edit Destination",
            saveTitle: draft.originalID == nil ? "Add" : "Save",
            canSave: canSave,
            errorMessage: errorMessage,
            cancel: { dismiss() },
            save: {
                var updated = draft
                updated.name = name
                updated.enabled = enabled
                updated.url = url
                updated.method = method
                updated.contentType = contentType
                updated.retries = retries
                updated.bodyMode = bodyMode
                if store.upsertDestination(updated, to: routeID) {
                    dismiss()
                } else {
                    errorMessage = store.editError
                }
            }
        ) {
            TextField("Name", text: $name)
            Toggle("Enabled", isOn: $enabled)
            TextField("URL", text: $url)
            TextField("Method", text: $method)
            TextField("Content type", text: $contentType)
            Stepper("Retries: \(retries)", value: $retries, in: 0...5)
            Picker("Body mode", selection: $bodyMode) {
                ForEach(BodyMode.allCases, id: \.self) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
        }
    }
}
