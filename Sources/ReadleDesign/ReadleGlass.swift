import SwiftUI

/// ImageRenderer and other offscreen renderers cannot capture the glass layer, so snapshots force the opaque fill through this.
public enum ReadleGlassStyle: Sendable {
    case automatic
    case opaque
}

private struct ReadleGlassStyleKey: EnvironmentKey {
    static let defaultValue: ReadleGlassStyle = .automatic
}

public extension EnvironmentValues {
    var readleGlassStyle: ReadleGlassStyle {
        get { self[ReadleGlassStyleKey.self] }
        set { self[ReadleGlassStyleKey.self] = newValue }
    }
}

public extension View {
    /// Liquid Glass for navigation and controls, drawn in `shape` behind the view.
    ///
    /// With Reduce Transparency on, the shape gets an opaque `ReadleTheme.surface` fill and a separator edge instead.
    func readleGlass<S: InsettableShape>(in shape: S = Capsule(), isEnabled: Bool = true) -> some View {
        modifier(ReadleGlassModifier(shape: shape, isEnabled: isEnabled))
    }

    /// Opaque surface for reading pages and explanation panels. Pass `nil` for `outline` to leave the edge bare.
    func readlePanel(_ fill: Color = ReadleTheme.panel, outline: Color? = ReadleTheme.separator) -> some View {
        let shape = RoundedRectangle(cornerRadius: ReadleRadius.panel, style: .continuous)
        return background(fill, in: shape)
            .overlay(outline.map { shape.strokeBorder($0, lineWidth: 1) })
    }
}

private struct ReadleGlassModifier<S: InsettableShape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.readleGlassStyle) private var style
    let shape: S
    let isEnabled: Bool

    func body(content: Content) -> some View {
        if isEnabled {
            if reduceTransparency || style == .opaque {
                content
                    .background(ReadleTheme.surface, in: shape)
                    .overlay(shape.strokeBorder(ReadleTheme.separator, lineWidth: 1))
            } else {
                content.glassEffect(.regular, in: shape)
            }
        } else {
            content
        }
    }
}
