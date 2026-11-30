import SwiftUI

struct AboutView: View {
    private let version = AppVersion.current

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsHeader(
                title: "About",
                description: "Local webhook fan-out for the desktop."
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SettingsSection(title: "WebhookMux", icon: "info.circle") {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Image(systemName: "arrow.triangle.branch")
                                    .font(.system(size: 13))
                                    .foregroundStyle(Color.accentColor)
                                    .frame(width: 20)
                                Text("Local webhook fan-out")
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                Spacer(minLength: 0)
                            }

                            SettingsField(label: "Version") {
                                Text(version.display)
                                    .font(.system(size: 12, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 11)
                                    .background { InputSurface(cornerRadius: 12) }
                            }
                        }
                    }
                }
                .settingsPageInsets()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
