import SwiftUI

struct DestinationEditor: View {
    @Bindable var store: MuxStore
    let routeIndex: Int
    let destinationIndex: Int

    @State private var fieldKey = ""
    @State private var fieldValue = ""
    @State private var fieldKind = 0
    @State private var headerName = ""
    @State private var headerValue = ""
    @State private var headerKind = 0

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

            Section("Body fields") {
                ForEach(destination.body.fields.keys.sorted(), id: \.self) { key in
                    HStack {
                        Text(key)
                        Spacer()
                        Text(kindLabel(destination.body.fields[key]!))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button("Remove") { removeField(key) }
                    }
                }
                HStack {
                    TextField("Key", text: $fieldKey)
                    TextField("Value or alias", text: $fieldValue)
                    Picker("Kind", selection: $fieldKind) {
                        Text("literal").tag(0)
                        Text("$VAR").tag(1)
                        Text("secret").tag(2)
                    }
                    .frame(width: 90)
                    Button("Add") { addField() }
                }
            }

            Section("Headers") {
                ForEach(destination.headers.keys.sorted(), id: \.self) { name in
                    HStack {
                        Text(name)
                        Spacer()
                        Text(kindLabel(destination.headers[name]!))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button("Remove") { removeHeader(name) }
                    }
                }
                HStack {
                    TextField("Header name", text: $headerName)
                    TextField("Value or alias", text: $headerValue)
                    Picker("Kind", selection: $headerKind) {
                        Text("literal").tag(0)
                        Text("$VAR").tag(1)
                        Text("secret").tag(2)
                    }
                    .frame(width: 90)
                    Button("Add") { addHeader() }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(destination.name)
    }

    private func spec(value: String, kind: Int) -> ValueSpec {
        switch kind {
        case 1: return .variable(value)
        case 2: return .secret(value)
        default: return .literal(value)
        }
    }

    private func kindLabel(_ spec: ValueSpec) -> String {
        switch spec {
        case .literal: return "literal"
        case .variable(let name): return "$\(name)"
        case .secret(let alias): return "secret: \(alias)"
        }
    }

    private func addField() {
        guard !fieldKey.isEmpty else { return }
        store.config.routes[routeIndex].destinations[destinationIndex].body.fields[fieldKey] = spec(value: fieldValue, kind: fieldKind)
        fieldKey = ""
        fieldValue = ""
        store.save()
    }

    private func removeField(_ key: String) {
        store.config.routes[routeIndex].destinations[destinationIndex].body.fields.removeValue(forKey: key)
        store.save()
    }

    private func addHeader() {
        guard !headerName.isEmpty else { return }
        store.config.routes[routeIndex].destinations[destinationIndex].headers[headerName] = spec(value: headerValue, kind: headerKind)
        headerName = ""
        headerValue = ""
        store.save()
    }

    private func removeHeader(_ name: String) {
        store.config.routes[routeIndex].destinations[destinationIndex].headers.removeValue(forKey: name)
        store.save()
    }
}
