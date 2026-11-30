import SwiftUI

/// Shared presentation shell for add/edit dialogs. Uses the same typography,
/// glass fields and button style as the management panes so a sheet never drops
/// back into a system form.
struct EditorSheet<Content: View>: View {
    let title: String
    let saveTitle: String
    let canSave: Bool
    let errorMessage: String?
    let cancel: () -> Void
    let save: () -> Void
    let content: Content

    init(
        title: String,
        saveTitle: String = "Save",
        canSave: Bool,
        errorMessage: String? = nil,
        cancel: @escaping () -> Void,
        save: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.saveTitle = saveTitle
        self.canSave = canSave
        self.errorMessage = errorMessage
        self.cancel = cancel
        self.save = save
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsHeader(title: title, description: "")

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    content
                }
                .padding(.horizontal, 22)
                .padding(.vertical, 18)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, minHeight: 160)

            if let errorMessage {
                InlineErrorView(message: errorMessage)
                    .padding(.horizontal, 22)
                    .padding(.bottom, 12)
            }

            HStack(spacing: 10) {
                Spacer(minLength: 0)
                Button("Cancel", action: cancel)
                    .buttonStyle(SettingsButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button(saveTitle, action: save)
                    .buttonStyle(SettingsButtonStyle(isPrimary: true))
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            .background {
                Rectangle()
                    .fill(Color.primary.opacity(0.08))
                    .frame(height: 1)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .frame(minWidth: 480, minHeight: 320)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
