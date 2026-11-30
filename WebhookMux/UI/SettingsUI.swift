import SwiftUI

/// Small, WebhookMux-sized port of the LLMServerPlus / LLMChat macOS settings
/// vocabulary: glass section cards, uppercase micro-labels, styled inputs and
/// compact management rows. Only the pieces this app uses live here.

// MARK: - Window shell pieces

/// Full-bleed page title. Drill-in pages can supply a back action; the content
/// column never sets its own navigation title.
struct SettingsHeader<Trailing: View>: View {
    let title: String
    let description: String
    var onBack: (() -> Void)?
    let trailing: Trailing

    init(
        title: String,
        description: String,
        onBack: (() -> Void)? = nil,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.title = title
        self.description = description
        self.onBack = onBack
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let onBack {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Back")
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 21, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .truncationMode(.tail)
                if !description.isEmpty {
                    Text(description)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 0)
            trailing
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 18)
        .background {
            Rectangle()
                .fill(Color(nsColor: .windowBackgroundColor))
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(Color.primary.opacity(0.08))
                        .frame(height: 1)
                }
        }
    }
}

/// Plain sidebar button with an accent fill that slides between selections.
struct SettingsSidebarItem: View {
    let title: String
    let icon: String
    let isSelected: Bool
    let namespace: Namespace.ID
    let action: () -> Void

    @State private var isHovering = false

    init(
        title: String,
        icon: String,
        isSelected: Bool,
        namespace: Namespace.ID,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.icon = icon
        self.isSelected = isSelected
        self.namespace = namespace
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    .frame(width: 24)

                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular, design: .rounded))
                    .foregroundStyle(isSelected ? .primary : .secondary)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                ZStack {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.accentColor.opacity(0.12))
                            .matchedGeometryEffect(id: "webhookmux.sidebar.selection", in: namespace)
                    } else if isHovering {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.primary.opacity(0.04))
                    }
                }
            )
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.15)) { isHovering = hovering }
        }
    }
}

// MARK: - Surfaces

struct GlassSurface: View {
    let cornerRadius: CGFloat
    var emphasis = false

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(emphasis ? AnyShapeStyle(.regularMaterial) : AnyShapeStyle(.thinMaterial))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.white.opacity(emphasis ? 0.16 : 0.1), lineWidth: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.primary.opacity(0.06), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.08), radius: emphasis ? 16 : 10, x: 0, y: emphasis ? 8 : 4)
    }
}

struct InputSurface: View {
    let cornerRadius: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(.thinMaterial)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )
    }
}

/// Uppercase tracked section label on a glass card. Used instead of `Form`.
struct SettingsSection<Content: View>: View {
    let title: String
    let icon: String
    var description: String?
    @ViewBuilder let content: () -> Content

    init(
        title: String,
        icon: String,
        description: String? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.icon = icon
        self.description = description
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                Text(title.uppercased())
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.secondary)
                    .tracking(0.5)
            }

            if let description {
                Text(description)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            content()
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { GlassSurface(cornerRadius: 16) }
    }
}

/// Accent capsule + micro-label, for grouping controls inside a section card.
struct SettingsSubsection<Content: View>: View {
    let label: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: 4, height: 14)
                Text(label.uppercased())
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.tertiary)
                    .tracking(0.55)
            }

            content()
                .padding(.leading, 11)
        }
    }
}

struct SettingsField<Content: View>: View {
    let label: String
    var hint: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            content()
            if let hint {
                Text(hint)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
        }
    }
}

struct SettingsToggle: View {
    let title: String
    let description: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                Text(description)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }

            Spacer(minLength: 0)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
        }
        .padding(12)
        .background { InputSurface(cornerRadius: 12) }
    }
}

struct SettingsEmptyState: View {
    let title: String
    let subtitle: String
    let systemImage: String

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            Text(subtitle)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background { InputSurface(cornerRadius: 14) }
    }
}

struct SettingsStatusLine: View {
    let message: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { InputSurface(cornerRadius: 12) }
    }
}

struct InlineErrorView: View {
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.orange.opacity(0.12))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.orange.opacity(0.18), lineWidth: 1)
                )
        }
    }
}

struct TagBadge: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(.secondary)
            .tracking(0.5)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background { Capsule().fill(Color.primary.opacity(0.06)) }
    }
}

// MARK: - Buttons and fields

struct SettingsButtonStyle: ButtonStyle {
    let isPrimary: Bool

    init(isPrimary: Bool = false) { self.isPrimary = isPrimary }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(isPrimary ? Color.white : Color.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isPrimary ? AnyShapeStyle(Color.accentColor.gradient) : AnyShapeStyle(.thinMaterial))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(
                                isPrimary ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.08),
                                lineWidth: 1
                            )
                    )
            }
            .opacity(configuration.isPressed ? 0.82 : 1)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.snappy(duration: 0.16), value: configuration.isPressed)
    }
}

/// Leading primary Add button with an optional trailing action (e.g. Reload).
struct SettingsAddRow<Trailing: View>: View {
    let title: String
    let action: () -> Void
    let trailing: Trailing

    init(
        title: String,
        action: @escaping () -> Void,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.title = title
        self.action = action
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: action) {
                Label(title, systemImage: "plus")
            }
            .buttonStyle(SettingsButtonStyle(isPrimary: true))
            Spacer(minLength: 8)
            trailing
        }
    }
}

struct StyledSettingsTextField: View {
    @Binding var text: String
    let placeholder: String

    var body: some View {
        TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(.tertiary))
            .textFieldStyle(.plain)
            .font(.system(size: 13, weight: .regular))
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .background { InputSurface(cornerRadius: 12) }
    }
}

/// Value is masked by default; the reveal control only affects this editor.
struct StyledSecureSettingsTextField: View {
    @Binding var text: String
    let placeholder: String
    @State private var revealText = false

    init(text: Binding<String>, placeholder: String) {
        self._text = text
        self.placeholder = placeholder
    }

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if revealText {
                    TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(.tertiary))
                } else {
                    SecureField("", text: $text, prompt: Text(placeholder).foregroundStyle(.tertiary))
                }
            }
            .textFieldStyle(.plain)
            .font(.system(size: 13, weight: .regular))

            Button { revealText.toggle() } label: {
                Image(systemName: revealText ? "eye.slash" : "eye")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(revealText ? "Hide value" : "Show value")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background { InputSurface(cornerRadius: 12) }
    }
}

/// Styled container for a picker or stepper that is not a plain text field.
struct StyledSettingsControl<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { InputSurface(cornerRadius: 12) }
    }
}

// MARK: - Management rows

/// One card row shared by routes, destinations, secrets and entry lists.
/// Compact pencil/trash buttons, context menu and non-full-swipe extras stay
/// identical everywhere; `onOpen` adds the drill-in chevron where needed.
struct SettingsCardRow: View {
    let icon: String
    let title: String
    var detail: String? = nil
    var footnote: String? = nil
    var badges: [String] = []
    var dimmed = false
    var onOpen: (() -> Void)? = nil
    /// When set, the leading icon becomes its own control instead of decoration.
    var onIconTap: (() -> Void)? = nil
    var iconHelp: String? = nil
    var iconIsOn: Bool? = nil
    let onEdit: (() -> Void)?
    let onRemove: () -> Void

    @State private var isHovering = false

    init(
        icon: String,
        title: String,
        detail: String? = nil,
        footnote: String? = nil,
        badges: [String] = [],
        dimmed: Bool = false,
        onOpen: (() -> Void)? = nil,
        onIconTap: (() -> Void)? = nil,
        iconHelp: String? = nil,
        iconIsOn: Bool? = nil,
        onEdit: (() -> Void)?,
        onRemove: @escaping () -> Void
    ) {
        self.icon = icon
        self.title = title
        self.detail = detail
        self.footnote = footnote
        self.badges = badges
        self.dimmed = dimmed
        self.onOpen = onOpen
        self.onIconTap = onIconTap
        self.iconHelp = iconHelp
        self.iconIsOn = iconIsOn
        self.onEdit = onEdit
        self.onRemove = onRemove
    }

    var body: some View {
        HStack(spacing: 6) {
            if let onIconTap {
                Button(action: onIconTap) {
                    leadingIcon
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(iconHelp ?? "Toggle")
                .accessibilityLabel(iconHelp ?? "Toggle")
                .accessibilityAddTraits(.isToggle)
                .accessibilityValue(iconIsOn.map { $0 ? "On" : "Off" } ?? "")
            }

            if let onOpen {
                Button(action: onOpen) { content }
                    .buttonStyle(.plain)
            } else {
                content
            }

            Spacer(minLength: 4)
            iconButton("pencil", help: "Edit", action: onEdit)
            iconButton("trash", help: "Remove", action: onRemove)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(isHovering ? 0.04 : 0))
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { isHovering = hovering }
        }
        .opacity(dimmed ? 0.65 : 1)
        .contextMenu {
            if let onEdit {
                Button { onEdit() } label: { Label("Edit", systemImage: "pencil") }
            }
            Button(role: .destructive) {
                onRemove()
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if let onEdit {
                Button {
                    onEdit()
                } label: {
                    Label("Edit", systemImage: "pencil")
                }
                .tint(.blue)
            }
            Button(role: .destructive) {
                onRemove()
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    @ViewBuilder
    private var leadingIcon: some View {
        Image(systemName: icon)
            .font(.system(size: 13))
            .foregroundStyle(Color.accentColor)
            .frame(width: 20, alignment: .center)
    }

    @ViewBuilder
    private var content: some View {
        HStack(spacing: 10) {
            if onIconTap == nil {
                leadingIcon
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                    ForEach(badges, id: \.self) { badge in
                        TagBadge(text: badge)
                    }
                }
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if let footnote, !footnote.isEmpty {
                    Text(footnote)
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if onOpen != nil {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    @ViewBuilder
    private func iconButton(_ image: String, help: String, action: (() -> Void)?) -> some View {
        if let action {
            Button(action: action) {
                Image(systemName: image)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(help)
        }
    }
}

// MARK: - Layout helpers

extension View {
    /// Content inset under a `SettingsHeader`.
    func settingsPageInsets() -> some View {
        self.padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Enables SDK 27 swipe actions on SwiftUI stacks inside a ScrollView; on older
/// systems the row context menus and pencil/trash buttons remain available.
private struct CardListSwipeContainer: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 27, *) {
            content.swipeActionsContainer()
        } else {
            content
        }
    }
}

extension View {
    func cardListSwipeContainer() -> some View {
        modifier(CardListSwipeContainer())
    }
}
