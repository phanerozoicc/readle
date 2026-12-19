import SwiftUI

/// A hairline-topped group inside a card, with an 11 point semibold heading and an optional symbol.
public struct CardSection<Content: View>: View {
    private let title: String
    private let systemImage: String?
    private let content: Content

    public init(_ title: String, systemImage: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.systemImage = systemImage
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(ReadleTheme.secondary)
                }
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ReadleTheme.ink)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 17)
        .overlay(alignment: .top) {
            Rectangle().fill(ReadleTheme.separator).frame(height: 1)
        }
    }
}

/// Collapsed by default so the learner thinks first: the content shows after a tap on `title`.
public struct Foldout<Content: View>: View {
    private let title: String
    private let content: Content
    @State private var isExpanded: Bool

    public init(_ title: String, initiallyExpanded: Bool = false, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
        _isExpanded = State(initialValue: initiallyExpanded)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) { isExpanded.toggle() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    Text(title).lineLimit(1)
                }
                .font(.subheadline)
                .foregroundStyle(ReadleTheme.secondary)
                .padding(.vertical, 2)
            }
            .buttonStyle(ReadlePressStyle(shape: AnyShape(Rectangle()), feedback: .opacity(hover: 0.25, pressed: 0.4)))
            .accessibilityValue(isExpanded ? "已展开" : "已收起")

            if isExpanded {
                content.transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Today's progress as a ring, as in the desktop widget.
public struct ProgressRing: View {
    private let progress: Double
    private let size: CGFloat
    private let lineWidth: CGFloat

    public init(progress: Double, size: CGFloat = 39, lineWidth: CGFloat = 3.5) {
        self.progress = progress
        self.size = size
        self.lineWidth = lineWidth
    }

    public var body: some View {
        ZStack {
            Circle().stroke(ReadleTheme.ink.opacity(0.12), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(ReadleTheme.accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
    }
}

/// Centered explanation for a screen with nothing to show yet, with an optional way forward.
public struct EmptyState: View {
    private let systemImage: String
    private let message: String
    private let actionTitle: String?
    private let action: (() -> Void)?

    public init(systemImage: String, message: String, actionTitle: String? = nil, action: (() -> Void)? = nil) {
        self.systemImage = systemImage
        self.message = message
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        VStack(spacing: 11) {
            Image(systemName: systemImage)
                .font(.system(size: 22))
                .foregroundStyle(ReadleTheme.secondary)
                .frame(height: 30)
            Text(message)
                .font(.body)
                .foregroundStyle(ReadleTheme.secondary)
                .multilineTextAlignment(.center)
                .lineSpacing(6)
            if let actionTitle, let action {
                PrimaryPillButton(actionTitle, action: action).padding(.top, 9)
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 30)
        .frame(maxWidth: .infinity)
    }
}
