import SwiftUI

struct ContentView: View {
    var body: some View {
        NavigationSplitView {
            List {
                NavigationLink("About", value: Pane.about)
            }
            .navigationTitle("WebhookMux")
        } detail: {
            AboutView()
        }
    }
}

private enum Pane: Hashable {
    case about
}
