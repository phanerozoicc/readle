import SwiftUI

public enum PressFeedback {
    case fill(tint: Color, hover: Double, pressed: Double)
    case opacity(hover: Double, pressed: Double)
}

/// Hover and press feedback for the flat Readle buttons. The label supplies its own glass or fill.
public struct ReadlePressStyle: ButtonStyle {
    let shape: AnyShape
    var feedback: PressFeedback

    public init(shape: AnyShape, feedback: PressFeedback = .fill(tint: ReadleTheme.ink, hover: 0.06, pressed: 0.12)) {
        self.shape = shape
        self.feedback = feedback
    }

    public func makeBody(configuration: Configuration) -> some View {
        PressHighlight(
            label: configuration.label,
            shape: shape,
            feedback: feedback,
            isPressed: configuration.isPressed
        )
    }
}

private struct PressHighlight<Label: View>: View {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovering = false

    let label: Label
    let shape: AnyShape
    let feedback: PressFeedback
    let isPressed: Bool

    private var strength: Double {
        guard isEnabled else { return 0 }
        switch feedback {
        case let .fill(_, hover, pressed), let .opacity(hover, pressed):
            return isPressed ? pressed : (isHovering ? hover : 0)
        }
    }

    var body: some View {
        highlighted
            .contentShape(shape)
            .onHover { isHovering = $0 }
            .opacity(isEnabled ? 1 : 0.38)
    }

    @ViewBuilder
    private var highlighted: some View {
        switch feedback {
        case let .fill(tint, _, _):
            label.overlay(shape.fill(tint.opacity(strength)))
        case .opacity:
            label.opacity(1 - strength)
        }
    }
}
