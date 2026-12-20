import ReadleDesign
import ReadleModel
import SwiftUI

/// "约 1,000–1,500 个词": an estimate as a range, never as one exact number.
func vocabularyRange(_ estimate: VocabularyEstimate) -> Text {
    Text("约 ") + Text(estimate.lowerBound, format: .number) + Text("–") + Text(estimate.upperBound, format: .number) + Text(" 个词")
}

/// A paragraph of explanation: callout, secondary, with air between the lines.
struct BodyText: View {
    let content: String

    init(_ content: String) {
        self.content = content
    }

    var body: some View {
        Text(verbatim: content)
            .font(.callout)
            .foregroundStyle(ReadleTheme.secondary)
            .lineSpacing(7)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// A thin track with an accent fill, as the path stops in the sidebar.
struct ProgressLine: View {
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(ReadleTheme.ink.opacity(0.12))
                Capsule()
                    .fill(ReadleTheme.accent)
                    .frame(width: proxy.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: 5)
    }
}

/// An opaque panel with a 15 point semibold title.
struct ProgressCard<Content: View>: View {
    private let title: String
    private let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ReadleTheme.ink)
                .padding(.bottom, 14)
            content
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(17)
        .readlePanel()
    }
}
