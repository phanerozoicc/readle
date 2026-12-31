import SwiftUI
import ReadleModel
import ReadleDesign

extension GrammarTerm {
    /// One plain sentence for a learner who has never heard the term.
    var plainExplanation: String {
        switch self {
        case .subject: "主语就是“谁”或者“什么东西”，这句话说的是它。"
        case .predicate: "谓语就是“做了什么”或者“是什么样”的那部分，通常是动词。"
        case .object: "宾语就是动作落在“谁”或者“什么”上的那部分。"
        case .indirectObject: "间接宾语是动作指向的人，回答“给谁”“为谁”。"
        case .predicative: "表语说明主语“是什么样的”，放在 is、are 这样的词后面。"
        case .objectComplement: "宾语补足语补充说明宾语“变成了什么样”。"
        case .adverbial: "状语补充说明“什么时候、在哪里、怎么做”。"
        }
    }
}

/// The sentence card on `SentenceCardLayout`: skeleton, pattern, tense and voice first, the translation folded until asked for.
///
/// When the breakdown failed validation the card shows the translation alone and says so.
@MainActor
struct SentenceCardView: View {
    let model: ReadleAppModel
    let panel: SentencePanel
    let onShadowing: (String) -> Void
    @State private var question = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
            if panel.breakdown != nil {
                followUps
                    .padding(.top, 22)
            }
            reportRow
                .padding(.top, 16)
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if let breakdown = panel.breakdown, breakdown.showsSkeleton {
            SentenceCardLayout(
                sentence: breakdown.sentence,
                parts: breakdown.skeleton.map {
                    SentenceCardLayout.Part(plain: $0.label, term: $0.term.name, text: $0.text)
                },
                explanation: breakdown.patternExplanation.isEmpty ? nil : breakdown.patternExplanation,
                grammar: grammarLabel(breakdown),
                actions: sentenceActions
            )
            terms(breakdown)
                .padding(.top, 18)
            CardSection("这句在说什么", systemImage: "text.bubble") {
                Text(breakdown.explanation)
                    .font(.callout)
                    .foregroundStyle(ReadleTheme.secondary)
                    .lineSpacing(8)
            }
            .padding(.top, 20)
            if !breakdown.modifiers.isEmpty {
                CardSection("修饰关系", systemImage: "arrow.triangle.branch") {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(breakdown.modifiers, id: \.self) { modifier in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Badge(modifier.kind.name, style: .accent)
                                    Text(modifier.text)
                                        .font(ReadleTheme.readingFont(size: 15))
                                        .foregroundStyle(ReadleTheme.ink)
                                }
                                Text("修饰：\(modifier.modifies)")
                                    .font(.subheadline)
                                    .foregroundStyle(ReadleTheme.secondary)
                            }
                        }
                    }
                }
                .padding(.top, 20)
            }
            CardSection("时态和语态", systemImage: "clock") {
                Text(breakdown.tenseVoiceExplanation)
                    .font(.callout)
                    .foregroundStyle(ReadleTheme.secondary)
                    .lineSpacing(8)
            }
            .padding(.top, 20)
            if !breakdown.tips.isEmpty {
                CardSection("小提示", systemImage: "lightbulb") {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(breakdown.tips, id: \.self) { tip in
                            Text(tip)
                                .font(.callout)
                                .foregroundStyle(ReadleTheme.secondary)
                                .lineSpacing(7)
                        }
                    }
                }
                .padding(.top, 20)
            }
            Foldout("我想看看中文意思", initiallyExpanded: model.settings.showTranslation) {
                Text(breakdown.translation)
                    .font(.callout)
                    .foregroundStyle(ReadleTheme.secondary)
                    .lineSpacing(7)
            }
            .padding(.top, 22)
        } else if let breakdown = panel.breakdown {
            Text("这句话的拆解没有通过核对，先看翻译。")
                .font(.subheadline)
                .foregroundStyle(ReadleTheme.secondary)
                .padding(.bottom, 14)
            SentenceCardLayout(sentence: breakdown.sentence, translation: breakdown.translation, actions: sentenceActions)
            if panel.status == .translationOnly {
                TextLinkButton("再拆一次", systemImage: "arrow.clockwise", tint: ReadleTheme.secondary) {
                    Task { await model.retryBreakdown() }
                }
                .padding(.top, 16)
            }
        } else {
            SentenceCardLayout(sentence: panel.sentence, actions: sentenceActions)
            status
                .padding(.top, 4)
        }
    }

    private var sentenceActions: [ReadleAction] {
        [
            ReadleAction("听这句", systemImage: "speaker.wave.2") { model.playSentence(panel.sentenceIndex) },
            ReadleAction("跟读", systemImage: "headphones") { onShadowing(panel.sentence) },
            ReadleAction("收藏整句", systemImage: "bookmark") {
                Task { await model.addCurrentSentenceToReview() }
            },
        ]
    }

    private func grammarLabel(_ breakdown: SentenceBreakdown) -> String? {
        let names: [String?] = [breakdown.pattern?.name, breakdown.tense?.name, breakdown.voice.name]
        let shown = names.compactMap { $0 }
        return shown.isEmpty ? nil : shown.joined(separator: " · ")
    }

    private func terms(_ breakdown: SentenceBreakdown) -> some View {
        Foldout("这些术语是什么意思") {
            VStack(alignment: .leading, spacing: 9) {
                ForEach(breakdown.skeleton.map(\.term).reduce(into: [GrammarTerm]()) { unique, term in
                    if !unique.contains(term) { unique.append(term) }
                }, id: \.self) { term in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(term.name)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(ReadleTheme.ink)
                        Text(term.plainExplanation)
                            .font(.callout)
                            .foregroundStyle(ReadleTheme.secondary)
                            .lineSpacing(6)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var status: some View {
        switch panel.status {
        case .loading:
            ProgressView("正在拆解这句话…")
                .padding(.top, 4)
        case .failed(let message):
            Text(message)
                .font(.callout)
                .foregroundStyle(ReadleTheme.secondary)
                .lineSpacing(6)
            TextLinkButton("重试", systemImage: "arrow.clockwise", tint: ReadleTheme.secondary) {
                Task { await model.retryBreakdown() }
            }
            .padding(.top, 12)
        case .unavailable:
            Text("语言模型没有开启，这句话暂时只能查词。可以到设置里打开。")
                .font(.callout)
                .foregroundStyle(ReadleTheme.secondary)
                .lineSpacing(6)
        case .ready, .translationOnly:
            ProgressView("正在拆解这句话…")
                .padding(.top, 4)
        }
    }

    // MARK: - Follow-up and feedback

    private var followUps: some View {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        return CardSection("再问一句", systemImage: "questionmark.bubble") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(panel.followUps) { followUp in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(followUp.question)
                            .font(.callout.weight(.medium))
                            .foregroundStyle(ReadleTheme.ink)
                        if let answer = followUp.answer {
                            Text(answer)
                                .font(.callout)
                                .foregroundStyle(ReadleTheme.secondary)
                                .lineSpacing(6)
                        } else {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small)
                                Text("正在回答…")
                                    .font(.subheadline)
                                    .foregroundStyle(ReadleTheme.muted)
                            }
                        }
                    }
                }
                HStack(alignment: .bottom, spacing: 8) {
                    TextField("就这句话提问，比如：为什么用 made？", text: $question, axis: .vertical)
                        .lineLimit(1...3)
                        .textFieldStyle(.roundedBorder)
                        .font(.callout)
                        .accessibilityLabel("追问问题")
                        .onSubmit(ask)
                    IconButton("arrow.up.circle.fill", label: "发送问题", tint: ReadleTheme.accent, action: ask)
                        .disabled(trimmed.isEmpty || panel.isAsking)
                }
                Text("只会发送这一句和你的问题。")
                    .font(.caption)
                    .foregroundStyle(ReadleTheme.muted)
            }
        }
    }

    private func ask() {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        question = ""
        Task { await model.ask(question: trimmed) }
    }

    private var reportRow: some View {
        HStack(spacing: 10) {
            TextLinkButton("这句拆错了", systemImage: "exclamationmark.bubble", tint: ReadleTheme.secondary) {
                Task { await model.reportWrongBreakdown() }
            }
            .disabled(panel.isRegenerating || panel.breakdown == nil || !panel.breakdown!.showsSkeleton)
            Spacer(minLength: 0)
            if panel.isRegenerating {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("正在重新拆解…")
                        .font(.subheadline)
                        .foregroundStyle(ReadleTheme.muted)
                }
            }
        }
    }
}
