import SwiftUI

/// One delete-confirmation shape for every management list. macOS 27 adds an
/// `item:` overload of `confirmationDialog`; the deployment target is 26.2, so
/// fall back to `isPresented` + `presenting` on older systems.
struct ItemConfirmation<Item: Identifiable>: ViewModifier {
    let item: Binding<Item?>
    let title: LocalizedStringKey
    let actionTitle: (Item) -> String
    let message: (Item) -> String
    let confirm: (Item) -> Void

    func body(content: Content) -> some View {
        if #available(macOS 27, *) {
            content.confirmationDialog(title, item: item) { value in
                Button(role: .destructive) {
                    confirm(value)
                } label: {
                    Text(actionTitle(value))
                }
                Button("Cancel", role: .cancel) {}
            } message: { value in
                Text(message(value))
            }
        } else {
            content.confirmationDialog(
                title,
                isPresented: Binding(
                    get: { item.wrappedValue != nil },
                    set: { presented in
                        if !presented { item.wrappedValue = nil }
                    }
                ),
                presenting: item.wrappedValue
            ) { value in
                Button(role: .destructive) {
                    confirm(value)
                } label: {
                    Text(actionTitle(value))
                }
                Button("Cancel", role: .cancel) {}
            } message: { value in
                Text(message(value))
            }
        }
    }
}

extension View {
    func itemConfirmation<Item: Identifiable>(
        item: Binding<Item?>,
        title: LocalizedStringKey,
        actionTitle: @escaping (Item) -> String,
        message: @escaping (Item) -> String,
        confirm: @escaping (Item) -> Void
    ) -> some View {
        modifier(ItemConfirmation(
            item: item,
            title: title,
            actionTitle: actionTitle,
            message: message,
            confirm: confirm
        ))
    }
}
