import SwiftUI

/// Shared presentation shell for add/edit dialogs. Every management list uses
/// the same layout: title, form fields, an optional validation message, and
/// Cancel/Save buttons.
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
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)

            Form {
                content
            }
            .formStyle(.grouped)
            .frame(minWidth: 420, minHeight: 180)

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel", action: cancel)
                    .keyboardShortcut(.cancelAction)
                Button(saveTitle, action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
        }
        .padding()
    }
}
