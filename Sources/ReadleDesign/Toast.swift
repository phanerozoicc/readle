import SwiftUI

/// A short status line shown at the bottom center of a window, such as 已加入复习.
public struct Toast: View {
    private let message: String

    public init(_ message: String) {
        self.message = message
    }

    public var body: some View {
        Text(message)
            .font(.callout)
            .foregroundStyle(ReadleTheme.ink)
            .multilineTextAlignment(.center)
            .lineSpacing(4)
            .padding(.horizontal, 17)
            .padding(.vertical, 11)
            .frame(maxWidth: 440)
            .fixedSize(horizontal: true, vertical: false)
            .background(ReadleTheme.panel, in: RoundedRectangle(cornerRadius: ReadleRadius.row))
            .overlay(RoundedRectangle(cornerRadius: ReadleRadius.row).strokeBorder(ReadleTheme.ink.opacity(0.1), lineWidth: 1))
            .shadow(color: .black.opacity(0.15), radius: 11, y: 6)
    }
}

public extension View {
    /// Shows a `Toast` for the bound message at the bottom center, then clears the message after a few seconds.
    func readleToast(_ message: Binding<String?>) -> some View {
        modifier(ReadleToastModifier(message: message))
    }
}

private struct ReadleToastModifier: ViewModifier {
    @Binding var message: String?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let message {
                    Toast(message)
                        .padding(.bottom, 35)
                        .transition(.opacity)
                        .task(id: message) { await dismiss() }
                }
            }
            .animation(.easeOut(duration: 0.16), value: message)
    }

    private func dismiss() async {
        do {
            try await Task.sleep(for: .seconds(3.2))
        } catch {
            return
        }
        message = nil
    }
}
