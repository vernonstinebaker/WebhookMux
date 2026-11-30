import SwiftUI

struct RoutesView: View {
    @Bindable var store: MuxStore

    var body: some View {
        List {
            Section {
                ForEach(store.config.routes) { route in
                    NavigationLink(value: route.id) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(route.name)
                                .font(.headline)
                            Text("\(route.path) · \(route.destinations.filter { $0.enabled }.count) of \(route.destinations.count) enabled")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .contextMenu {
                        Button("Delete Route", role: .destructive) {
                            store.removeRoute(id: route.id)
                        }
                    }
                }
            } header: {
                HStack {
                    Text("Named routes")
                    Spacer()
                    Button("Add Route") { store.addRoute() }
                    Button("Reload") { store.load() }
                }
            }
        }
        .navigationDestination(for: String.self) { routeID in
            if let index = store.config.routes.firstIndex(where: { $0.id == routeID }) {
                RouteEditorView(store: store, routeIndex: index)
            }
        }
        .navigationTitle("Routes")
    }
}

private struct DestinationLinkValue: Hashable {
    let routeID: String
    let destinationID: String
}

struct RouteEditorView: View {
    @Bindable var store: MuxStore
    let routeIndex: Int
    @State private var methodsText: String = ""

    private var route: Route { store.config.routes[routeIndex] }

    var body: some View {
        Form {
            Section("Route") {
                TextField("Name", text: $store.config.routes[routeIndex].name)
                    .onChange(of: store.config.routes[routeIndex].name) { _, _ in store.save() }
                TextField("Listen path", text: $store.config.routes[routeIndex].path)
                    .onChange(of: store.config.routes[routeIndex].path) { _, _ in store.save() }
                TextField("Methods (comma separated)", text: $methodsText)
                    .onAppear { methodsText = route.methods.joined(separator: ", ") }
                    .onChange(of: methodsText) { _, newValue in
                        store.config.routes[routeIndex].methods = newValue
                            .split(separator: ",")
                            .map { String($0).trimmingCharacters(in: .whitespaces).uppercased() }
                            .filter { !$0.isEmpty }
                        store.save()
                    }
                Toggle("Allow GET (all routes)", isOn: $store.config.listen.allowGET)
                    .onChange(of: store.config.listen.allowGET) { _, _ in store.save() }
            }

            Section("Destinations") {
                ForEach(route.destinations) { destination in
                    NavigationLink(value: DestinationLinkValue(
                        routeID: route.id,
                        destinationID: destination.id
                    )) {
                        HStack {
                            Image(systemName: destination.enabled ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(destination.enabled ? .green : .secondary)
                            VStack(alignment: .leading) {
                                Text(destination.name)
                                Text(destination.url)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .contextMenu {
                        Button("Delete Destination", role: .destructive) {
                            store.removeDestination(routeID: route.id, destinationID: destination.id)
                        }
                    }
                }
                Button("Add Destination") { store.addDestination(to: route.id) }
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
        .navigationDestination(for: DestinationLinkValue.self) { value in
            if let routeIndex = store.config.routes.firstIndex(where: { $0.id == value.routeID }),
               let destinationIndex = store.config.routes[routeIndex].destinations.firstIndex(where: { $0.id == value.destinationID }) {
                DestinationEditor(store: store, routeIndex: routeIndex, destinationIndex: destinationIndex)
            }
        }
    }
}
