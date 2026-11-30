import SwiftUI

enum Pane: Hashable {
    case routes, secrets, agent, about
}

struct ContentView: View {
    @State private var store = MuxStore()
    @State private var selection: Pane = .routes

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                NavigationLink(value: Pane.routes) {
                    Label("Routes", systemImage: "arrow.triangle.branch")
                }
                NavigationLink(value: Pane.secrets) {
                    Label("Secrets", systemImage: "key.fill")
                }
                NavigationLink(value: Pane.agent) {
                    Label("Agent", systemImage: "server.rack")
                }
                NavigationLink(value: Pane.about) {
                    Label("About", systemImage: "info.circle")
                }
            }
            .navigationTitle("WebhookMux")
        } detail: {
            switch selection {
            case .routes: RoutesView(store: store)
            case .secrets: SecretsView(store: store)
            case .agent: AgentView(store: store)
            case .about: AboutView()
            }
        }
        .frame(minWidth: 760, minHeight: 500)
    }
}
