import SwiftUI

/// A 30 by 30 point symbol button for toolbars and card headers.
public struct IconButton: View {
    public enum Style { case rounded, circular }

    private let systemImage: String
    private let label: String
    private let style: Style
    private let tint: Color
    private let isActive: Bool
    private let action: () -> Void

    public init(_ systemImage: String, label: String, style: Style = .rounded, tint: Color = ReadleTheme.secondary, isActive: Bool = false, action: @escaping () -> Void) {
        self.systemImage = systemImage
        self.label = label
        self.style = style
        self.tint = isActive ? ReadleTheme.accent : tint
        self.isActive = isActive
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 30, height: 30)
                .background {
                    if isActive { shape.fill(ReadleTheme.accentSoft) }
                }
        }
        .buttonStyle(ReadlePressStyle(
            shape: shape,
            feedback: .fill(tint: isActive ? ReadleTheme.accent : ReadleTheme.ink, hover: isActive ? 0.1 : 0.06, pressed: 0.14)
        ))
        .accessibilityLabel(label)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private var shape: AnyShape {
        switch style {
        case .rounded: AnyShape(RoundedRectangle(cornerRadius: ReadleRadius.small))
        case .circular: AnyShape(Circle())
        }
    }
}

/// The one filled action of a card or dialog, such as 加入复习 or 继续阅读.
///
/// `isEmphasized: false` gives the quiet "already done" look: a surface fill with secondary text.
public struct PrimaryPillButton: View {
    private let title: String
    private let systemImage: String?
    private let isEmphasized: Bool
    private let fillsWidth: Bool
    private let action: () -> Void

    public init(_ title: String, systemImage: String? = nil, isEmphasized: Bool = true, fillsWidth: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.isEmphasized = isEmphasized
        self.fillsWidth = fillsWidth
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 10, weight: .semibold))
                }
                Text(title).lineLimit(1)
            }
            .font(.callout.weight(.medium))
            .foregroundStyle(isEmphasized ? Color.white : ReadleTheme.secondary)
            .padding(.horizontal, 15)
            .frame(minHeight: 32)
            .frame(maxWidth: fillsWidth ? .infinity : nil)
            .background {
                if isEmphasized {
                    Capsule().fill(ReadleTheme.accent)
                } else {
                    Capsule()
                        .fill(ReadleTheme.surface)
                        .overlay(Capsule().strokeBorder(ReadleTheme.separator, lineWidth: 1))
                }
            }
        }
        .buttonStyle(ReadlePressStyle(
            shape: AnyShape(Capsule()),
            feedback: .fill(tint: isEmphasized ? .black : ReadleTheme.ink, hover: 0.04, pressed: 0.08)
        ))
    }
}

/// A glass capsule for the second action, such as 开始复习 or 回去继续读.
public struct SecondaryPillButton: View {
    private let title: String
    private let systemImage: String?
    private let action: () -> Void

    public init(_ title: String, systemImage: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 10, weight: .semibold))
                }
                Text(title).lineLimit(1)
            }
            .font(.callout)
            .foregroundStyle(ReadleTheme.ink)
            .padding(.horizontal, 13)
            .frame(minHeight: 32)
            .readleGlass()
        }
        .buttonStyle(ReadlePressStyle(shape: AnyShape(Capsule())))
    }
}

/// Accent text with an optional leading symbol and no fill, such as 看翻译 or 听这句.
public struct TextLinkButton: View {
    private let title: String
    private let systemImage: String?
    private let tint: Color
    private let action: () -> Void

    public init(_ title: String, systemImage: String? = nil, tint: Color = ReadleTheme.accent, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.tint = tint
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage).font(.system(size: 13, weight: .medium))
                }
                Text(title).lineLimit(1)
            }
            .font(.callout)
            .foregroundStyle(tint)
            .padding(.vertical, 5)
            .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(ReadlePressStyle(shape: AnyShape(Rectangle()), feedback: .opacity(hover: 0.25, pressed: 0.4)))
    }
}

/// A glass pill that switches between a few labeled options. The selected option rises onto an opaque thumb.
public struct PillSegmentedControl<Option: Hashable>: View {
    private let options: [Option]
    @Binding private var selection: Option
    private let label: (Option) -> String

    public init(_ options: [Option], selection: Binding<Option>, label: @escaping (Option) -> String) {
        self.options = options
        _selection = selection
        self.label = label
    }

    public var body: some View {
        HStack(spacing: 1) {
            ForEach(options, id: \.self) { option in
                segment(option)
            }
        }
        .padding(3)
        .readleGlass()
    }

    private func segment(_ option: Option) -> some View {
        let isSelected = option == selection
        return Button {
            selection = option
        } label: {
            Text(label(option))
                .font(.subheadline)
                .lineLimit(1)
                .foregroundStyle(isSelected ? ReadleTheme.ink : ReadleTheme.secondary)
                .padding(.horizontal, 16)
                .padding(.vertical, 7)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(ReadleTheme.surface)
                            .shadow(color: ReadleTheme.ink.opacity(0.1), radius: 2.5, y: 1)
                    }
                }
        }
        .buttonStyle(ReadlePressStyle(
            shape: AnyShape(Capsule()),
            feedback: .fill(tint: ReadleTheme.ink, hover: isSelected ? 0 : 0.06, pressed: 0.1)
        ))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension PillSegmentedControl where Option == String {
    public init(_ options: [String], selection: Binding<String>) {
        self.init(options, selection: selection, label: { $0 })
    }
}

/// A small inline tag.
public struct Badge: View {
    public enum Style {
        /// Secondary text with no fill, for article metadata.
        case plain
        case neutral
        case accent
        case success
    }

    private let text: String
    private let systemImage: String?
    private let style: Style

    public init(_ text: String, systemImage: String? = nil, style: Style = .neutral) {
        self.text = text
        self.systemImage = systemImage
        self.style = style
    }

    public var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage).font(.system(size: 9, weight: .semibold))
            }
            Text(text).lineLimit(1)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(foreground)
        .padding(.horizontal, style == .plain ? 0 : 6)
        .padding(.vertical, style == .plain ? 0 : 4)
        .background {
            if style != .plain {
                RoundedRectangle(cornerRadius: ReadleRadius.chip).fill(background)
            }
        }
    }

    private var foreground: Color {
        switch style {
        case .plain, .neutral: ReadleTheme.secondary
        case .accent: ReadleTheme.accent
        case .success: ReadleTheme.success
        }
    }

    private var background: Color {
        switch style {
        case .plain: .clear
        case .neutral: ReadleTheme.ink.opacity(0.08)
        case .accent: ReadleTheme.accentSoft
        case .success: ReadleTheme.success.opacity(0.14)
        }
    }
}
