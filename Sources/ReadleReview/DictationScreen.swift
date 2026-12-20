import ReadleDesign
import ReadleModel
import SwiftUI

/// Listening dictation: hear a sentence from the article and write the word that is missing.
public struct DictationScreen: View {
    @Bindable private var model: ReadleAppModel
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isFieldFocused: Bool
    /// False until this sheet's `startDictation()` has answered, so an article with nothing to dictate does not flash by first.
    @State private var hasStarted = false

    public init(model: ReadleAppModel) {
        self.model = model
    }

    public var body: some View {
        PracticeSheet(title: "听写练习", guidance: "听一听，把句子里缺少的词补上。", onClose: { dismiss() }) {
            if let session = model.dictation {
                card(session)
                    .task(id: session.item.id) { isFieldFocused = true }
            } else if hasStarted {
                EmptyState(
                    systemImage: "waveform",
                    message: "这篇文章还没有可以听写的词。\n读到想记住的词时点“加入复习”，它就会出现在这里。"
                )
                .frame(maxHeight: .infinity)
            }
        }
        .defaultFocus($isFieldFocused, true)
        .readleToast($model.toast)
        .task { await startIfNeeded() }
        .onDisappear { model.endDictation() }
    }

    private func card(_ session: DictationSession) -> some View {
        let item = session.item
        let verdict = session.verdict
        let blanked = SentencePieces.blanked(item.prompt, answer: item.answer)
        let pieces = verdict == nil
            ? blanked
            : SentencePieces.filled(blanked, with: item.answer, tone: verdict == .correct ? .correct : .focus)
        return VStack(spacing: 0) {
            SecondaryPillButton(
                model.listening.scope == .dictation && model.listening.isPlaying ? "正在播放" : "播放句子",
                systemImage: "speaker.wave.2",
                action: { model.replayDictation() }
            )
            SentenceLine(pieces: pieces, fontSize: 25) { gap in
                field(session, letters: gap.letters)
            }
            .padding(.top, 30)
            Group {
                if verdict == nil {
                    PrimaryPillButton("检查答案", systemImage: "arrow.right", action: check)
                        .disabled(isBlank(session.typed))
                } else {
                    PrimaryPillButton("下一句", systemImage: "arrow.right", action: next)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(.top, 34)
            feedback(session)
                .padding(.top, 18)
        }
        .readleAnnounce(verdict.map { DictationFeedback.message(for: item, verdict: $0) })
    }

    private func field(_ session: DictationSession, letters: Int) -> some View {
        let item = session.item
        return TextField("", text: Binding(get: { session.typed }, set: { model.typeDictation($0) }))
            .textFieldStyle(.plain)
            .font(ReadleTheme.readingFont(size: 22))
            .multilineTextAlignment(.center)
            .focused($isFieldFocused)
            .onSubmit(check)
            .autocorrectionDisabled()
            .frame(width: max(108, CGFloat(letters) * 13 + 30))
            .padding(.bottom, 5)
            .overlay(alignment: .bottom) {
                Rectangle().fill(ReadleTheme.accent).frame(height: 1.5)
            }
            .accessibilityLabel("填写听到的单词。句子：\(SentencePieces.speechLabel(for: SentencePieces.blanked(item.prompt, answer: item.answer)))")
    }

    /// What came of the check. The height is kept so the sheet does not jump when the answer arrives.
    private func feedback(_ session: DictationSession) -> some View {
        VStack(spacing: 8) {
            if let verdict = session.verdict {
                Text(DictationFeedback.message(for: session.item, verdict: verdict))
                    .font(.callout)
                    .foregroundStyle(verdict == .correct ? ReadleTheme.success : ReadleTheme.secondary)
                    .lineSpacing(6)
            }
            if session.correct > 0 {
                Text("这次已经写对了 \(session.correct) 个词")
                    .font(.caption)
                    .foregroundStyle(ReadleTheme.muted)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, minHeight: 68)
    }

    private func check() {
        guard let session = model.dictation, session.verdict == nil, !isBlank(session.typed) else { return }
        model.checkDictation()
    }

    private func next() {
        Task { await model.nextDictation() }
    }

    private func startIfNeeded() async {
        guard model.dictation == nil else { return }
        await model.startDictation()
        if Task.isCancelled {
            model.endDictation()
        }
        hasStarted = true
    }
}

private func isBlank(_ text: String) -> Bool {
    text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
}

enum DictationFeedback {
    /// What the learner reads after a check: the word, and what it means.
    static func message(for item: DictationItem, verdict: DictationVerdict) -> String {
        let meaning = item.meaning.map { "意思是“\($0)”" }
        return switch (verdict, meaning) {
        case (.correct, let meaning?): "对了，\(item.answer)。这里是\(meaning)。"
        case (.correct, nil): "对了，\(item.answer)。"
        case (.wrong, let meaning?): "这次是 \(item.answer)，\(meaning)。再听一遍也没关系。"
        case (.wrong, nil): "这次是 \(item.answer)。再听一遍也没关系。"
        }
    }
}
