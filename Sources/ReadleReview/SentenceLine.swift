import ReadleDesign
import SwiftUI
import ReadleModel

/// A sentence laid out word by word and centered. Each gap is drawn by `gap`.
struct SentenceLine<Gap: View>: View {
    let pieces: [SentencePiece]
    let fontSize: CGFloat
    @ViewBuilder let gap: (SentenceGap) -> Gap

    init(pieces: [SentencePiece], fontSize: CGFloat, @ViewBuilder gap: @escaping (SentenceGap) -> Gap) {
        self.pieces = pieces
        self.fontSize = fontSize
        self.gap = gap
    }

    var body: some View {
        FlowLayout(spacing: fontSize * 0.27, lineSpacing: fontSize * 0.7) {
            ForEach(Array(pieces.enumerated()), id: \.offset) { _, piece in
                switch piece {
                case .word(let text):
                    Text(text).accessibilityHidden(true)
                case .marked(let text, let tone):
                    Text(text)
                        .background {
                            RoundedRectangle(cornerRadius: ReadleRadius.chip)
                                .fill(tone == .correct ? ReadleTheme.success.opacity(0.18) : ReadleTheme.selection)
                                .padding(.horizontal, -2)
                                .padding(.vertical, 3)
                        }
                        .accessibilityHidden(true)
                case .gap(let slot):
                    gap(slot)
                }
            }
        }
        .font(ReadleTheme.readingFont(size: fontSize))
        .foregroundStyle(ReadleTheme.ink)
    }
}

/// Room for a blanked word, the way a printed exercise leaves a line.
struct GapSlot: View {
    let gap: SentenceGap
    let fontSize: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(gap.prefix)
            Text(String(repeating: "x", count: max(gap.letters, 3)))
                .foregroundStyle(.clear)
                .overlay(alignment: .bottom) {
                    RoundedRectangle(cornerRadius: ReadleRadius.small, style: .continuous)
                        .fill(ReadleTheme.accentSoft)
                        .overlay(alignment: .bottom) {
                            Capsule().fill(ReadleTheme.accent).frame(height: 1.5).padding(.horizontal, 2)
                        }
                        .frame(height: fontSize * 0.74)
                        .padding(.bottom, fontSize * 0.08)
                }
            Text(gap.suffix)
        }
        .accessibilityHidden(true)
    }
}
