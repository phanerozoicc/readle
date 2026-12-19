import SwiftUI

/// One navigation row of the sidebar. The selected row sits on glass.
public struct SidebarItem: View {
    private let title: String
    private let systemImage: String
    private let count: Int?
    private let isSelected: Bool
    private let action: () -> Void

    public init(_ title: String, systemImage: String, count: Int? = nil, isSelected: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.count = count
        self.isSelected = isSelected
        self.action = action
    }

    public var body: some View {
        let row = Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(ReadleTheme.accent)
                    .frame(width: 17, height: 17)
                Text(title)
                    .font(.body.weight(isSelected ? .medium : .regular))
                    .foregroundStyle(ReadleTheme.ink)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let count {
                    Text(count, format: .number)
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(ReadleTheme.secondary)
                }
            }
            .padding(.horizontal, 11)
            .frame(minHeight: 36)
            .readleGlass(in: RoundedRectangle(cornerRadius: ReadleRadius.row), isEnabled: isSelected)
        }
        .buttonStyle(ReadlePressStyle(shape: AnyShape(RoundedRectangle(cornerRadius: ReadleRadius.row))))
        .accessibilityAddTraits(isSelected ? .isSelected : [])

        if let count {
            row.accessibilityValue(Text(count, format: .number))
        } else {
            row
        }
    }
}

/// The small muted heading above a group of sidebar rows, such as 资料库.
public struct SidebarSectionLabel: View {
    private let title: String

    public init(_ title: String) {
        self.title = title
    }

    public var body: some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(ReadleTheme.muted)
            .padding(.horizontal, 10)
            .padding(.bottom, ReadleSpacing.s)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
