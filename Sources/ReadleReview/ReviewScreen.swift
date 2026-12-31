import ReadleDesign
import ReadleModel
import SwiftUI

extension ReviewForm {
    /// How this form asks its question.
    var guidance: String {
        switch self {
        case .context: "先想意思，再看答案。"
        case .listening: "听发音，想起它的意思，再看答案。"
        case .recall: "看到这个词，想起它的意思，再看答案。"
        }
    }
}

extension ReviewGrade {
    /// The answer the learner taps after the reveal.
    var reviewTitle: String {
        switch self {
        case .again: "不认识"
        case .hard: "有点难"
        case .good: "记得"
        case .easy: "很熟"
        }
    }
}

/// Today's due and new review items, one at a time.
public struct ReviewScreen: View {
    @Bindable private var model: ReadleAppModel
    /// False until this appearance's `startReview()` has answered, so a queue with nothing in it does not flash by first.
    @State private var hasStarted = false

    public init(model: ReadleAppModel) {
        self.model = model
    }

    public var body: some View {
        ZStack {
            ReadleTheme.paper
            VStack(spacing: 0) {
                header
                if let session = model.review {
                    if let summary = session.summary, summary.reviewed > 0 {
                        ReviewSummaryView(summary: summary, onDone: { model.closeReview() })
                            .frame(maxHeight: .infinity)
                    } else if let item = session.current {
                        ReviewCard(
                            item: item,
                            isRevealed: session.isRevealed,
                            isSpeaking: model.listening.scope == .review && model.listening.isPlaying,
                            onReveal: { model.revealAnswer() },
                            onSpeak: { Task { await model.replayReviewAudio() } },
                            onGrade: { grade in Task { await model.grade(grade) } }
                        )
                    } else {
                        emptyState
                    }
                } else if hasStarted {
                    emptyState
                }
            }
            .frame(maxWidth: 560)
            .padding(.horizontal, 32)
            .padding(.top, 40)
            .padding(.bottom, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { await startIfNeeded() }
        .onDisappear { model.closeReview() }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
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
            if model.review?.current?.isNew == true {
                Badge("新词", style: .accent)
            }
        }
    }

    private var title: String {
        guard let session = model.review else { return "复习" }
        return ReviewCardCopy.title(for: Set(session.items.map(\.kind)))
    }

    private var guidance: String {
        guard let session = model.review, let item = session.current else {
            return "从文章里认识，回到语境里记住。"
        }
        return "第 \(session.index + 1) / \(session.total) 个 · \(ReviewCardCopy.guidance(for: item))"
    }

    private var emptyState: some View {
        let message = model.dueCount == 0
            ? "目前没有待复习的内容。\n在阅读时收藏想记住的单词、短语或句子。"
            : "今天的复习量已经完成了。\n剩下的复习内容明天继续。"
        return EmptyState(systemImage: "leaf", message: message)
            .frame(maxHeight: .infinity)
    }

    private func startIfNeeded() async {
        if let session = model.review, !session.isFinished {
            hasStarted = true
            return
        }
        await model.startReview()
        if Task.isCancelled {
            model.closeReview()
        }
        hasStarted = true
    }
}

/// One review prompt, its revealed answer, and the four grades.
private struct ReviewCard: View {
    let item: ReviewItem
    let isRevealed: Bool
    let isSpeaking: Bool
    let onReveal: () -> Void
    let onSpeak: () -> Void
    let onGrade: (ReviewGrade) -> Void

    var body: some View {
        VStack(spacing: 0) {
            top.padding(.top, 24)
            if isRevealed {
                middle.padding(.top, 30)
                grades.padding(.top, 34)
            } else {
                actions.padding(.top, 32)
                Text("回车看答案 · 空格朗读")
                    .font(.caption)
                    .foregroundStyle(ReadleTheme.muted)
                    .padding(.top, 14)
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// What the question shows, and where it stays after the reveal.
    @ViewBuilder private var top: some View {
        switch item.form {
        case .context:
            contextSentence
        case .listening:
            if !isRevealed {
                listeningPrompt
            }
        case .recall:
            headwordRow(showsSpeaker: isRevealed)
        }
    }

    @ViewBuilder private var middle: some View {
        if item.kind == .sentence {
            sentenceAnswer
        } else {
            if item.form != .recall {
                headwordRow(showsSpeaker: true)
            }
            meaning.padding(.top, 10)
            if item.form == .context {
                if let translation = item.translation {
                    Text(translation)
                        .font(.subheadline)
                        .foregroundStyle(ReadleTheme.secondary)
                        .lineSpacing(6)
                        .multilineTextAlignment(.center)
                        .padding(.top, 12)
                }
            } else {
                contextBlock.padding(.top, 26)
            }
        }
    }

    private var sentenceAnswer: some View {
        VStack(spacing: 12) {
            Text(item.answer)
                .font(ReadleTheme.readingFont(size: 22))
                .foregroundStyle(ReadleTheme.ink)
                .lineSpacing(7)
                .multilineTextAlignment(.center)
            if let translation = item.translation {
                Text(translation)
                    .font(.subheadline)
                    .foregroundStyle(ReadleTheme.secondary)
                    .lineSpacing(6)
                    .multilineTextAlignment(.center)
            }
            SecondaryPillButton("再听一遍", systemImage: "speaker.wave.2", action: onSpeak)
        }
        .frame(maxWidth: .infinity)
    }

    private var contextSentence: some View {
        let blanked = SentencePieces.blanked(item.prompt, answer: item.answer)
        let pieces = isRevealed ? SentencePieces.filled(blanked, with: item.answer, tone: .focus) : blanked
        return SentenceLine(pieces: pieces, fontSize: 22) { gap in
            GapSlot(gap: gap, fontSize: 22)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SentencePieces.speechLabel(for: pieces))
    }

    private var listeningPrompt: some View {
        Image(systemName: "speaker.wave.2.fill")
            .font(.system(size: 26, weight: .medium))
            .foregroundStyle(ReadleTheme.accent)
            .frame(width: 64, height: 64)
            .background(Circle().fill(ReadleTheme.accentSoft))
            .padding(.vertical, 9)
            .accessibilityHidden(true)
    }

    private func headwordRow(showsSpeaker: Bool) -> some View {
        HStack(spacing: 10) {
            Text(item.answer)
                .font(.system(size: 32, weight: .semibold))
                .tracking(-0.8)
                .foregroundStyle(ReadleTheme.ink)
            if showsSpeaker {
                IconButton("speaker.wave.2", label: "朗读 \(item.answer)", tint: ReadleTheme.accent, action: onSpeak)
                    .keyboardShortcut(.space, modifiers: [])
            }
        }
    }

    private var meaning: some View {
        VStack(spacing: 8) {
            Text(item.meaning ?? "词典里暂时没有这个词的释义。")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(item.meaning == nil ? ReadleTheme.secondary : ReadleTheme.ink)
                .multilineTextAlignment(.center)
            if let baseForm {
                Text("原形：\(baseForm)")
                    .font(.callout)
                    .foregroundStyle(ReadleTheme.secondary)
            }
        }
    }

    /// The headword when the answer is an inflected form, such as go for went.
    private var baseForm: String? {
        item.key.caseInsensitiveCompare(item.answer) == .orderedSame ? nil : item.key
    }

    private var contextBlock: some View {
        VStack(spacing: 10) {
            SentenceLine(pieces: SentencePieces.marking(item.answer, in: item.sentence, tone: .focus), fontSize: 19) { _ in
                EmptyView()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.sentence)
            if let translation = item.translation {
                Text(translation)
                    .font(.subheadline)
                    .foregroundStyle(ReadleTheme.secondary)
                    .lineSpacing(6)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 10) {
            PrimaryPillButton("想好了，看答案", action: onReveal)
                .keyboardShortcut(.defaultAction)
            SecondaryPillButton(speakTitle, systemImage: "speaker.wave.2", action: onSpeak)
                .keyboardShortcut(.space, modifiers: [])
        }
    }

    private var speakTitle: String {
        if isSpeaking {
            return "正在朗读"
        }
        return item.form == .listening ? "再听一遍" : "朗读"
    }

    private var grades: some View {
        VStack(spacing: 14) {
            Text(ReviewCardCopy.gradePrompt(for: item))
                .font(.callout)
                .foregroundStyle(ReadleTheme.secondary)
            GlassEffectContainer {
                HStack(spacing: 10) {
                    ForEach(ReviewGrade.allCases, id: \.self) { grade in
                        SecondaryPillButton(grade.reviewTitle, action: { onGrade(grade) })
                            .keyboardShortcut(KeyEquivalent(Character("\(grade.rawValue)")), modifiers: [])
                    }
                }
            }
            Text("按 1 到 4 也可以评分")
                .font(.caption)
                .foregroundStyle(ReadleTheme.muted)
        }
    }
}


enum ReviewCardCopy {
    static func title(for kinds: Set<ReviewCardKind>) -> String {
        if kinds == [.sentence] { return "句子复习" }
        if kinds == [.phrase] { return "短语复习" }
        if kinds.contains(.sentence) { return "词句复习" }
        return kinds.isEmpty ? "复习" : "词汇复习"
    }

    static func guidance(for item: ReviewItem) -> String {
        item.kind == .sentence ? "听完整句话，先自己说一遍，再看答案。" : item.form.guidance
    }

    static func gradePrompt(for item: ReviewItem) -> String {
        switch item.kind {
        case .word: "这个词，你记得多清楚？"
        case .phrase: "这个短语，你记得多清楚？"
        case .sentence: "这句话，你记得多清楚？"
        }
    }
}

/// The good news at the end of a sitting. Nothing here counts what is still owed.
struct ReviewSummaryView: View {
    let summary: ReviewSummary
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: "leaf")
                .font(.system(size: 26))
                .foregroundStyle(ReadleTheme.success)
                .frame(height: 32)
                .accessibilityHidden(true)
            headlineText
                .padding(.top, 22)
            VStack(spacing: 8) {
                ForEach(ReviewSummaryCopy.detail(summary), id: \.self) { line in
                    Text(line)
                        .font(.callout)
                        .foregroundStyle(ReadleTheme.secondary)
                        .lineSpacing(6)
                }
            }
            .padding(.top, 16)
            PrimaryPillButton("完成", systemImage: "checkmark", action: onDone)
                .keyboardShortcut(.defaultAction)
                .padding(.top, 30)
        }
        .multilineTextAlignment(.center)
    }

    private var headlineText: Text {
        let headline = ReviewSummaryCopy.headline(summary)
        return (Text(headline.lead) + Text("\(headline.count)").font(.system(size: 34, weight: .semibold)).monospacedDigit().foregroundStyle(ReadleTheme.accent) + Text(headline.tail))
            .font(.system(size: 22, weight: .semibold))
            .foregroundStyle(ReadleTheme.ink)
    }
}

enum ReviewSummaryCopy {
    static func headline(_ summary: ReviewSummary) -> (lead: String, count: Int, tail: String) {
        let remembered = summary.reviewed - summary.again
        let count = remembered > 0 ? remembered : summary.reviewed
        let lead = remembered > 0 ? "今天又记住了 " : "今天复习了 "
        return (lead, count, " \(countUnit(summary.itemKinds))")
    }

    static func detail(_ summary: ReviewSummary) -> [String] {
        var lines = ["一共复习了 \(summary.reviewed) \(countUnit(summary.itemKinds))。"]
        if summary.again > 0 {
            lines.append(retryCopy(for: summary.itemKinds))
        }
        if summary.remainingDue > 0 {
            lines.append("今天的复习量到这里，剩下的\(itemLabel(summary.itemKinds))明天继续。")
        }
        return lines
    }

    private static func countUnit(_ kinds: Set<ReviewCardKind>) -> String {
        if kinds == [.sentence] { return "个句子" }
        if kinds == [.phrase] { return "个短语" }
        if kinds == [.word] || kinds.isEmpty { return "个词" }
        return "项复习内容"
    }

    private static func retryCopy(for kinds: Set<ReviewCardKind>) -> String {
        if kinds == [.sentence] { return "有几句话这次没想起来，过一会儿会再来一次，很正常。" }
        if kinds == [.phrase] { return "有几个短语这次没想起来，过一会儿会再来一次，很正常。" }
        if kinds == [.word] || kinds.isEmpty { return "有几个词这次没想起来，过一会儿会再来一次，很正常。" }
        return "有些复习内容这次没想起来，过一会儿会再来一次，很正常。"
    }

    private static func itemLabel(_ kinds: Set<ReviewCardKind>) -> String {
        if kinds == [.sentence] { return "句子" }
        if kinds.isEmpty || kinds == [.word] { return "词" }
        if kinds == [.phrase] { return "短语" }
        return "复习内容"
    }
}
