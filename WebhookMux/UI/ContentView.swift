import SwiftUI

enum Pane: String, CaseIterable, Identifiable, Hashable {
    case routes, secrets, agent, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .routes: "Routes"
        case .secrets: "Secrets"
        case .agent: "Agent"
        case .about: "About"
        }
    }

    var icon: String {
        switch self {
        case .routes: "arrow.triangle.branch"
        case .secrets: "key.fill"
        case .agent: "server.rack"
        case .about: "info.circle"
        }
    }
}

struct ContentView: View {
    @State private var store = MuxStore()
    @State private var selection: Pane = .routes
    @Namespace private var sidebarSelection

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            divider
            contentArea
        }
        .frame(minWidth: 900, minHeight: 680)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("WebhookMux")
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(.secondary)
                .padding(.bottom, 14)

            VStack(spacing: 2) {
                ForEach(Pane.allCases) { pane in
                    SettingsSidebarItem(
                        title: pane.title,
                        icon: pane.icon,
                        isSelected: selection == pane,
                        namespace: sidebarSelection
                    ) {
                        withAnimation(.easeOut(duration: 0.2)) { selection = pane }
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.top, 20)
        .padding(.bottom, 16)
        .padding(.horizontal, 12)
        .frame(width: 210)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var divider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.08))
            .frame(width: 1)
    }

    @ViewBuilder
    private var contentArea: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch selection {
            case .routes: RoutesView(store: store)
            case .secrets: SecretsView(store: store)
            case .agent: AgentView(store: store)
            case .about: AboutView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
