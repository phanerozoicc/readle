import SwiftUI
import ReadleModel
import ReadleDesign

/// The word card on `WordCardLayout`: what the dictionary says first, the memory hook marked as a technique, then the actions.
@MainActor
struct WordCardView: View {
    let model: ReadleAppModel
    let card: WordCard
    @State private var isWritingMnemonic = false
    @State private var ownMnemonic = ""

    private var tip: Mnemonic? { card.memoryAid?.tip }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let note = card.inflectionNote {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.turn.down.right")
                        .font(.system(size: 11, weight: .semibold))
                    Text(note)
                }
                .font(.subheadline)
                .foregroundStyle(ReadleTheme.secondary)
                .padding(.top, 13)
            }

            layout

            mnemonicActions

            if isWritingMnemonic {
                editor
                    .padding(.top, 12)
            }

            if let etymology = card.memoryAid?.etymology {
                CardSection("真实词源", systemImage: "book.closed") {
                    Text(etymology.text)
                        .font(.callout)
                        .foregroundStyle(ReadleTheme.secondary)
                        .lineSpacing(8)
                }
                .padding(.top, 20)
            }
        }
    }

    /// The pinned footer: 加入复习, 我认识, 太简单.
    var actions: some View {
        VStack(spacing: 0) {
            layout.actions
            TextLinkButton(card.state == .ignored ? "已标记太简单 · 不再标色" : "太简单", tint: ReadleTheme.secondary) {
                Task { await model.ignoreWord() }
            }
            .disabled(card.state == .ignored)
            .padding(.bottom, 11)
        }
    }

    private var layout: WordCardLayout {
        let known = !card.isUnknownToDictionary && !card.primarySenses.isEmpty
        return WordCardLayout(
            headword: card.headword,
            phonetic: card.phonetic,
            partOfSpeech: known ? card.partOfSpeechName : nil,
            meaning: known ? card.primarySenses.joined(separator: "；") : "词典里暂时没有收录这个词",
            plainMeaning: known ? card.partOfSpeechExplanation : nil,
            context: card.contextSentence,
            contextHighlight: card.surface,
            contextTranslation: card.contextTranslation,
            mnemonic: tip?.text,
            mnemonicNote: tip.map { $0.isUserOverride ? "你自己写的记忆法" : "记忆技巧，不是词源" },
            relatedForms: card.forms.map { WordCardLayout.RelatedForm(form: $0.word, meaning: $0.kind.name) },
            otherMeanings: card.otherSenses.isEmpty ? nil : card.otherSenses.joined(separator: "\n"),
            isInReview: card.isInReview,
            isKnown: card.state == .mastered,
            onSpeak: { Task { await model.speakWord(card.headword) } },
            onToggleReview: { Task { await model.addToReview() } },
            onMarkKnown: { Task { await model.markKnown() } },
            onShowSentence: showSentence
        )
    }

    /// A generated hook can be replaced; the learner's own text is only ever edited by the learner.
    private var mnemonicActions: some View {
        HStack(spacing: 15) {
            if tip?.isUserOverride == true {
                Text("已用你自己写的版本")
                    .font(.caption)
                    .foregroundStyle(ReadleTheme.muted)
            } else {
                TextLinkButton(
                    model.isGeneratingMnemonic ? "正在生成…" : (tip == nil ? "生成记忆法" : "换一个记忆法"),
                    systemImage: "arrow.triangle.2.circlepath",
                    tint: ReadleTheme.secondary
                ) {
                    Task { await model.regenerateMnemonic() }
                }
                .disabled(model.isGeneratingMnemonic)
            }
            mnemonicLink
        }
        .padding(.top, 16)
    }

    private var mnemonicLink: some View {
        TextLinkButton("自己写一条", systemImage: "pencil", tint: ReadleTheme.secondary) {
            ownMnemonic = tip?.text ?? ""
            isWritingMnemonic = true
        }
    }

    private var editor: some View {
        let trimmed = ownMnemonic.trimmingCharacters(in: .whitespacesAndNewlines)
        return VStack(alignment: .leading, spacing: 9) {
            TextField("用自己的话写一条好记的联想", text: $ownMnemonic, axis: .vertical)
                .lineLimit(2...4)
                .textFieldStyle(.roundedBorder)
                .font(.callout)
                .accessibilityLabel("自己写的记忆法")
            HStack(spacing: 15) {
                TextLinkButton("取消", tint: ReadleTheme.secondary) {
                    isWritingMnemonic = false
                }
                TextLinkButton("保存", systemImage: "checkmark") {
                    Task {
                        await model.saveOwnMnemonic(trimmed)
                        isWritingMnemonic = false
                    }
                }
                .disabled(trimmed.isEmpty)
            }
        }
    }

    private func showSentence() {
        guard let index = model.prepared?.sentenceIndex(containingToken: card.tokenIndex) else { return }
        Task { await model.selectSentence(index) }
    }
}

/// A phrase or a dragged range: what it means as a whole, then word by word, in its sentence.
@MainActor
struct PhraseCardView: View {
    let model: ReadleAppModel
    let card: PhraseCard

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(card.phrase)
                    .font(.title2.weight(.semibold))
                    .tracking(-0.6)
                    .foregroundStyle(ReadleTheme.ink)
                Spacer(minLength: 0)
                IconButton("speaker.wave.2", label: "朗读 \(card.phrase)") {
                    Task { await model.speakWord(card.phrase) }
                }
            }
            .padding(.top, 11)
            .padding(.bottom, 8)

            Text(card.isDictionaryPhrase ? "词组" : "选中的片段")
                .font(.callout)
                .foregroundStyle(ReadleTheme.muted)
                .padding(.bottom, 4)

            if card.isDictionaryPhrase {
                Text(card.primarySenses.isEmpty ? "词典里暂时没有收录这个词组" : card.primarySenses.joined(separator: "；"))
                    .font(.title3.weight(.medium))
                    .foregroundStyle(ReadleTheme.ink)
            } else {
                Text("这几个词连在一起的意思要看整句，下面是每个词各自的意思。")
                    .font(.callout)
                    .foregroundStyle(ReadleTheme.secondary)
                    .lineSpacing(7)
            }

            if card.isInflected {
                Text("原文里写作 \(card.phrase)，这里按 \(card.headword) 解释。")
                    .font(.subheadline)
                    .foregroundStyle(ReadleTheme.secondary)
                    .lineSpacing(5)
                    .padding(.top, 8)
            }

            if let context {
                CardSection("语境") {
                    VStack(alignment: .leading, spacing: 8) {
                        highlighted(context)
                            .font(ReadleTheme.readingFont(size: 17))
                            .lineSpacing(7)
                            .foregroundStyle(ReadleTheme.ink)
                        if let contextTranslation {
                            Text(contextTranslation)
                                .font(.subheadline)
                                .foregroundStyle(ReadleTheme.secondary)
                                .lineSpacing(6)
                        }
                    }
                }
                .padding(.top, 20)
            }

            if !card.wordGlosses.isEmpty {
                CardSection("逐词看", systemImage: "list.bullet") {
                    VStack(spacing: 11) {
                        ForEach(card.wordGlosses) { gloss in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text(gloss.surface)
                                    .font(ReadleTheme.readingFont(size: 15))
                                    .foregroundStyle(ReadleTheme.ink)
                                if gloss.headword.caseInsensitiveCompare(gloss.surface) != .orderedSame {
                                    Text(gloss.headword)
                                        .font(.caption)
                                        .foregroundStyle(ReadleTheme.muted)
                                }
                                Spacer(minLength: 0)
                                Text(gloss.meaning ?? "词典里没有收录")
                                    .font(.subheadline)
                                    .foregroundStyle(ReadleTheme.secondary)
                                    .multilineTextAlignment(.trailing)
                            }
                        }
                    }
                }
                .padding(.top, 20)
            }

            if !card.otherSenses.isEmpty {
                Foldout("其他常见用法") {
                    Text(card.otherSenses.joined(separator: "\n"))
                        .font(.callout)
                        .foregroundStyle(ReadleTheme.secondary)
                        .lineSpacing(7)
                }
                .padding(.top, 18)
            }
        }
    }

    /// The pinned footer: 加入复习 for the phrase.
    var actions: some View {
        VStack(spacing: 9) {
            PrimaryPillButton(
                card.isInReview ? "已加入复习" : "加入复习",
                systemImage: card.isInReview ? "checkmark" : "plus",
                isEmphasized: !card.isInReview,
                fillsWidth: true
            ) {
                Task { await model.addToReview() }
            }
        }
        .padding(.horizontal, 17)
        .padding(.top, 12)
        .padding(.bottom, 11)
        .overlay(alignment: .top) {
            Rectangle().fill(ReadleTheme.separator).frame(height: 1)
        }
    }

    private var sentenceIndex: Int? {
        guard let prepared = model.prepared else { return nil }
        return prepared.sentenceIndex(containingToken: card.tokenRange.lowerBound)
    }

    private var context: String? {
        guard let prepared = model.prepared, let sentenceIndex, prepared.sentences.indices.contains(sentenceIndex) else { return nil }
        return prepared.sentences[sentenceIndex].text
    }

    private var contextTranslation: String? {
        guard let sentenceIndex, let panel = model.sentencePanel, panel.sentenceIndex == sentenceIndex else { return nil }
        return panel.breakdown?.translation
    }

    private func highlighted(_ sentence: String) -> Text {
        var attributed = AttributedString(sentence)
        if let range = attributed.range(of: card.phrase, options: .caseInsensitive) {
            attributed[range].backgroundColor = ReadleTheme.selection
        }
        return Text(attributed)
    }
}
