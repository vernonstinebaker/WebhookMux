import SwiftUI

struct RoutesView: View {
    @Bindable var store: MuxStore
    @State private var draft: RouteDraft?
    @State private var routeToDelete: Route?
    @State private var selectedRouteID: String?

    private var selectedRoute: Route? {
        store.config.routes.first { $0.id == selectedRouteID }
    }

    var body: some View {
        if let route = selectedRoute,
           let index = store.config.routes.firstIndex(where: { $0.id == route.id }) {
            RouteEditorView(
                store: store,
                routeIndex: index,
                onBack: { withAnimation(.easeOut(duration: 0.2)) { selectedRouteID = nil } }
            )
            .id(route.id)
        } else {
            routesPage
        }
    }

    private var routesPage: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsHeader(
                title: "Routes",
                description: "Match inbound webhooks and fan them out to named destinations."
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SettingsSection(
                        title: "Routes",
                        icon: "arrow.triangle.branch",
                        description: "Each route matches a path and a set of HTTP methods."
                    ) {
                        if store.config.routes.isEmpty {
                            SettingsEmptyState(
                                title: "No routes yet",
                                subtitle: "Add a route to start matching inbound webhooks.",
                                systemImage: "arrow.triangle.branch"
                            )
                        } else {
                            VStack(spacing: 8) {
                                ForEach(store.config.routes) { route in
                                    SettingsCardRow(
                                        icon: "arrow.triangle.branch",
                                        title: route.name,
                                        detail: route.path,
                                        footnote: "\(route.destinations.filter { $0.enabled }.count) of \(route.destinations.count) destinations enabled",
                                        badges: [route.methods.first ?? "ANY"],
                                        onOpen: { selectedRouteID = route.id },
                                        onEdit: { draft = RouteDraft(route: route) },
                                        onRemove: { routeToDelete = route }
                                    )
                                }
                            }
                        }

                        SettingsAddRow(title: "Add Route", action: { draft = RouteDraft() }) {
                            Button("Reload") { store.load() }
                                .buttonStyle(SettingsButtonStyle())
                        }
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
            SettingsField(label: "Name") {
                StyledSettingsTextField(text: $name, placeholder: "Ping alerts")
            }
            SettingsField(label: "Listen path", hint: "For example, /ping") {
                StyledSettingsTextField(text: $path, placeholder: "/ping")
            }
            SettingsField(
                label: "Methods",
                hint: "Allowed methods: GET, POST, PUT, PATCH, DELETE."
            ) {
                StyledSettingsTextField(text: $methods, placeholder: "POST")
            }
        }
    }
}

struct RouteEditorView: View {
    @Bindable var store: MuxStore
    let routeIndex: Int
    let onBack: () -> Void

    @State private var draft: DestinationDraft?
    @State private var destinationToDelete: Destination?
    @State private var selectedDestinationID: String?

    private var route: Route { store.config.routes[routeIndex] }

    private var selectedDestination: Destination? {
        route.destinations.first { $0.id == selectedDestinationID }
    }

    var body: some View {
        if let destination = selectedDestination,
           let index = route.destinations.firstIndex(where: { $0.id == destination.id }) {
            DestinationEditor(
                store: store,
                routeIndex: routeIndex,
                destinationIndex: index,
                onBack: { withAnimation(.easeOut(duration: 0.2)) { selectedDestinationID = nil } }
            )
            .id(destination.id)
        } else {
            routePage
        }
    }

    private var routePage: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsHeader(
                title: route.name,
                description: "Destinations, verification and listener options for this route.",
                onBack: onBack
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SettingsSection(
                        title: "Destinations",
                        icon: "paperplane.fill",
                        description: "Each matching request is delivered to every enabled destination."
                    ) {
                        if route.destinations.isEmpty {
                            SettingsEmptyState(
                                title: "No destinations yet",
                                subtitle: "Add a destination to fan out this route.",
                                systemImage: "paperplane"
                            )
                        } else {
                            VStack(spacing: 8) {
                                ForEach(route.destinations) { destination in
                                    SettingsCardRow(
                                        icon: destination.enabled ? "checkmark.circle.fill" : "circle",
                                        title: destination.name,
                                        detail: urlHost(destination.url),
                                        footnote: "\(destination.body.fields.count) fields · \(destination.headers.count) headers",
                                        badges: badges(for: destination),
                                        dimmed: !destination.enabled,
                                        onOpen: { selectedDestinationID = destination.id },
                                        onIconTap: {
                                            store.toggleDestinationEnabled(
                                                routeID: route.id,
                                                destinationID: destination.id
                                            )
                                        },
                                        iconHelp: destination.enabled
                                            ? "Disable \(destination.name)"
                                            : "Enable \(destination.name)",
                                        iconIsOn: destination.enabled,
                                        onEdit: { draft = DestinationDraft(destination: destination) },
                                        onRemove: { destinationToDelete = destination }
                                    )
                                }
                            }
                        }

                        SettingsAddRow(title: "Add Destination", action: { draft = DestinationDraft() })
                    }

                    SettingsSection(title: "Listener", icon: "gearshape.fill") {
                        SettingsToggle(
                            title: "Allow GET",
                            description: "Accept GET requests on all routes.",
                            isOn: $store.config.listen.allowGET
                        )
                        .onChange(of: store.config.listen.allowGET) { _, _ in store.save() }
                    }

                    SettingsSection(title: "Verification", icon: "bolt.fill") {
                        Button {
                            Task { await store.sendTestEvent(for: route.id) }
                        } label: {
                            Label("Send Test Event", systemImage: "bolt.fill")
                        }
                        .buttonStyle(SettingsButtonStyle(isPrimary: true))
                        Text("Posts to \(route.path)?wait=true on the local listener. Never add ?wait=true to the real Ping webhook.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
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
    }

    private func badges(for destination: Destination) -> [String] {
        var result = [destination.enabled ? "enabled" : "disabled"]
        if !destination.method.isEmpty {
            result.append(destination.method)
        }
        return result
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
            SettingsField(label: "Name") {
                StyledSettingsTextField(text: $name, placeholder: "Pushover")
            }
            SettingsToggle(
                title: "Enabled",
                description: "Deliver to this destination when the route matches.",
                isOn: $enabled
            )
            SettingsField(label: "URL") {
                StyledSettingsTextField(text: $url, placeholder: "https://example.invalid/webhook")
            }
            SettingsField(label: "Method") {
                StyledSettingsTextField(text: $method, placeholder: "POST")
            }
            SettingsField(label: "Content type") {
                StyledSettingsTextField(text: $contentType, placeholder: "application/json")
            }
            SettingsField(label: "Retries") {
                StyledSettingsControl {
                    Stepper("Retries: \(retries)", value: $retries, in: 0...5)
                }
            }
            SettingsField(label: "Body mode") {
                StyledSettingsControl {
                    Picker("", selection: $bodyMode) {
                        ForEach(BodyMode.allCases, id: \.self) { mode in
                            Text(mode.rawValue.capitalized).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
            }
        }
    }
}
