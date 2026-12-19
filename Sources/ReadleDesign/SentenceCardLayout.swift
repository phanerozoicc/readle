import SwiftUI

/// The explanation panel content for one selected sentence: the sentence, its skeleton, usage notes, folded translation.
///
/// With an empty `parts` the card degrades to the translation alone, shown unfolded, as the PRD requires when a breakdown fails validation.
public struct SentenceCardLayout: View {
    public struct Part: Hashable, Sendable {
        /// Plain-language role, such as 谁 or 做了什么.
        public let plain: String
        /// Grammar term shown small under `plain`, such as 主语.
        public let term: String
        /// The words of the sentence that play that role.
        public let text: String

        public init(plain: String, term: String, text: String) {
            self.plain = plain
            self.term = term
            self.text = text
        }
    }

    private let sentence: String
    private let translation: String?
    private let parts: [Part]
    private let explanation: String?
    private let grammar: String?
    private let actions: [ReadleAction]

    public init(sentence: String, translation: String? = nil, parts: [Part] = [], explanation: String? = nil, grammar: String? = nil, actions: [ReadleAction] = []) {
        self.sentence = sentence
        self.translation = translation
        self.parts = parts
        self.explanation = explanation
        self.grammar = grammar
        self.actions = actions
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("句子解析")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ReadleTheme.ink)
                .padding(.top, 12)
                .padding(.bottom, 12)
            Text(sentence)
                .font(ReadleTheme.readingFont(size: 19))
                .lineSpacing(9)
                .foregroundStyle(ReadleTheme.ink)
                .padding(.bottom, 10)

            if !actions.isEmpty {
                HStack(spacing: 15) {
                    ForEach(actions.indices, id: \.self) { index in
                        TextLinkButton(actions[index].title, systemImage: actions[index].systemImage, action: actions[index].action)
                    }
                }
                .padding(.bottom, 20)
            }

            if parts.isEmpty {
                if let translation {
                    Text(translation)
                        .font(.callout)
                        .foregroundStyle(ReadleTheme.secondary)
                        .lineSpacing(7)
                        .padding(.bottom, 10)
                }
            } else {
                CardSection("把意思拆开看") {
                    skeleton
                }
                if explanation != nil || grammar != nil {
                    CardSection("用法说明", systemImage: "lightbulb") {
                        VStack(alignment: .leading, spacing: 11) {
                            if let explanation {
                                Text(explanation)
                                    .font(.callout)
                                    .foregroundStyle(ReadleTheme.secondary)
                                    .lineSpacing(8)
                            }
                            if let grammar {
                                Badge(grammar, style: .accent)
                            }
                        }
                    }
                    .padding(.top, 20)
                }
                if let translation {
                    Foldout("我想看看中文意思") {
                        Text(translation)
                            .font(.callout)
                            .foregroundStyle(ReadleTheme.secondary)
                            .lineSpacing(7)
                    }
                    .padding(.top, 22)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var skeleton: some View {
        VStack(spacing: 11) {
            ForEach(parts, id: \.self) { part in
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(part.plain).font(.subheadline).foregroundStyle(ReadleTheme.secondary)
                        Text(part.term).font(.caption).foregroundStyle(ReadleTheme.muted)
                    }
                    .frame(width: 61, alignment: .leading)
                    Text(part.text)
                        .font(ReadleTheme.readingFont(size: 15))
                        .lineSpacing(6)
                        .foregroundStyle(ReadleTheme.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, 7)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(ReadleTheme.separator).frame(height: 1)
                        }
                }
            }
        }
    }
}
