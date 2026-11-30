import SwiftUI

struct AboutView: View {
    private let version = AppVersion.current

    var body: some View {
        Form {
            Section {
                LabeledContent("WebhookMux", value: "Local webhook fan-out")
                LabeledContent("Version", value: version.display)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("About")
    }
}
