import Accessibility
import ReadleDesign
import SwiftUI
import ReadleModel

/// The sheet a listening or speaking exercise opens in: a title, one line of guidance, and a close button.
struct PracticeSheet<Content: View>: View {
    let title: String
    let guidance: String
    let onClose: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(title)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(ReadleTheme.ink)
                    Text(guidance)
                        .font(.callout)
                        .foregroundStyle(ReadleTheme.secondary)
                        .lineSpacing(6)
                }
                Spacer(minLength: 0)
                IconButton("xmark", label: "关闭窗口", action: onClose)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.top, 24)
            .padding(.bottom, 24)
            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 26)
        .padding(.bottom, 30)
        .frame(minWidth: 440, idealWidth: 560, maxWidth: 560, minHeight: 400)
        .background(ReadleTheme.panel)
    }
}

extension View {
    /// Says `message` through VoiceOver each time it changes to a new value.
    func readleAnnounce(_ message: String?) -> some View {
        onChange(of: message) { _, new in
            if let new {
                AccessibilityNotification.Announcement(new).post()
            }
        }
    }
}
