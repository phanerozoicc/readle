import SwiftUI

/// The explanation panel content for one selected word: headword, meaning, context, memory hook, word family.
///
/// Every slot is a string, so the reading module fills it from the dictionary and the LLM cache without importing either.
public struct WordCardLayout: View {
    public struct RelatedForm: Hashable, Sendable {
        public let form: String
        public let meaning: String

        public init(form: String, meaning: String) {
            self.form = form
            self.meaning = meaning
        }
    }

    private let headword: String
    private let phonetic: String?
    private let phoneticLabel: String?
    private let partOfSpeech: String?
    private let meaning: String
    private let plainMeaning: String?
    private let context: String
    private let contextHighlight: String?
    private let contextTranslation: String?
    private let mnemonic: String?
    private let mnemonicNote: String?
    private let relatedForms: [RelatedForm]
    private let otherMeanings: String?
    private let isInReview: Bool
    private let isKnown: Bool
    private let onSpeak: () -> Void
    private let onToggleReview: () -> Void
    private let onMarkKnown: () -> Void
    private let onShowSentence: (() -> Void)?

    /// - Parameters:
    ///   - context: The sentence the word was tapped in. Empty hides the 语境 section.
    ///   - contextHighlight: The exact form to mark inside `context`, such as an inflected spelling.
    ///   - mnemonicNote: Marks the hook as a memory aid or a real etymology, such as 记忆联想，不是词源解释.
    public init(
        headword: String,
        phonetic: String? = nil,
        phoneticLabel: String? = "英音音标",
        partOfSpeech: String? = nil,
        meaning: String,
        plainMeaning: String? = nil,
        context: String,
        contextHighlight: String? = nil,
        contextTranslation: String? = nil,
        mnemonic: String? = nil,
        mnemonicNote: String? = nil,
        relatedForms: [RelatedForm] = [],
        otherMeanings: String? = nil,
        isInReview: Bool,
        isKnown: Bool,
        onSpeak: @escaping () -> Void,
        onToggleReview: @escaping () -> Void,
        onMarkKnown: @escaping () -> Void,
        onShowSentence: (() -> Void)? = nil
    ) {
        self.headword = headword
        self.phonetic = phonetic
        self.phoneticLabel = phoneticLabel
        self.partOfSpeech = partOfSpeech
        self.meaning = meaning
        self.plainMeaning = plainMeaning
        self.context = context
        self.contextHighlight = contextHighlight
        self.contextTranslation = contextTranslation
        self.mnemonic = mnemonic
        self.mnemonicNote = mnemonicNote
        self.relatedForms = relatedForms
        self.otherMeanings = otherMeanings
        self.isInReview = isInReview
        self.isKnown = isKnown
        self.onSpeak = onSpeak
        self.onToggleReview = onToggleReview
        self.onMarkKnown = onMarkKnown
        self.onShowSentence = onShowSentence
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text(headword)
                    .font(.system(size: 29, weight: .semibold))
                    .tracking(-0.7)
                    .foregroundStyle(ReadleTheme.ink)
                Spacer(minLength: 0)
                IconButton("speaker.wave.2", label: "朗读 \(headword)", tint: ReadleTheme.accent, action: onSpeak)
            }
            .padding(.top, 11)
            .padding(.bottom, 8)

            if let phonetic {
                HStack(spacing: 8) {
                    Text(phonetic).foregroundStyle(ReadleTheme.secondary)
                    if let phoneticLabel {
                        Text(phoneticLabel).font(.caption).foregroundStyle(ReadleTheme.muted)
                    }
                }
                .font(.callout)
                .padding(.bottom, 20)
            }

            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if let partOfSpeech {
                    Text(partOfSpeech).font(.callout).foregroundStyle(ReadleTheme.muted)
                }
                Text(meaning)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(ReadleTheme.ink)
            }
            .padding(.bottom, 8)

            if let plainMeaning {
                Text(plainMeaning)
                    .font(.callout)
                    .foregroundStyle(ReadleTheme.secondary)
                    .lineSpacing(7)
            }

            if !context.isEmpty {
                CardSection("语境") {
                    VStack(alignment: .leading, spacing: 8) {
                        contextText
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

            if let mnemonic {
                CardSection("记忆技巧", systemImage: "lightbulb") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(mnemonic)
                            .font(.callout)
                            .foregroundStyle(ReadleTheme.secondary)
                            .lineSpacing(8)
                        if let mnemonicNote {
                            Text(mnemonicNote).font(.caption).foregroundStyle(ReadleTheme.muted)
                        }
                    }
                }
                .padding(.top, 20)
            }

            if !relatedForms.isEmpty {
                CardSection("词形与搭配", systemImage: "link") {
                    VStack(spacing: 11) {
                        ForEach(relatedForms, id: \.self) { form in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Text(form.form).font(.body).foregroundStyle(ReadleTheme.ink)
                                Spacer(minLength: 0)
                                Text(form.meaning)
                                    .font(.subheadline)
                                    .foregroundStyle(ReadleTheme.secondary)
                                    .multilineTextAlignment(.trailing)
                            }
                        }
                    }
                }
                .padding(.top, 20)
            }

            if let otherMeanings {
                Foldout("其他常见用法") {
                    Text(otherMeanings)
                        .font(.callout)
                        .foregroundStyle(ReadleTheme.secondary)
                        .lineSpacing(7)
                }
                .padding(.top, 18)
            }

            if let onShowSentence {
                TextLinkButton("查看整句拆解", systemImage: "arrow.right", action: onShowSentence)
                    .padding(.top, 16)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The pinned footer of the word panel: 加入复习 and 我认识.
    public var actions: WordCardActions {
        WordCardActions(isInReview: isInReview, isKnown: isKnown, onToggleReview: onToggleReview, onMarkKnown: onMarkKnown)
    }

    private var contextText: Text {
        var attributed = AttributedString(context)
        if let contextHighlight, let range = attributed.range(of: contextHighlight, options: .caseInsensitive) {
            attributed[range].backgroundColor = ReadleTheme.selection
        }
        return Text(attributed)
    }
}

/// The pinned footer of `WordCardLayout`.
public struct WordCardActions: View {
    private let isInReview: Bool
    private let isKnown: Bool
    private let onToggleReview: () -> Void
    private let onMarkKnown: () -> Void

    public init(isInReview: Bool, isKnown: Bool, onToggleReview: @escaping () -> Void, onMarkKnown: @escaping () -> Void) {
        self.isInReview = isInReview
        self.isKnown = isKnown
        self.onToggleReview = onToggleReview
        self.onMarkKnown = onMarkKnown
    }

    public var body: some View {
        VStack(spacing: 9) {
            PrimaryPillButton(
                isInReview ? "已加入复习" : "加入复习",
                systemImage: isInReview ? "checkmark" : "plus",
                isEmphasized: !isInReview,
                fillsWidth: true,
                action: onToggleReview
            )
            TextLinkButton(isKnown ? "已标记认识 · 不再标色" : "我认识这个词", tint: ReadleTheme.secondary, action: onMarkKnown)
        }
        .padding(.horizontal, 17)
        .padding(.top, 12)
        .padding(.bottom, 11)
        .overlay(alignment: .top) {
            Rectangle().fill(ReadleTheme.separator).frame(height: 1)
        }
    }
}
