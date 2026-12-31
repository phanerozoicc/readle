import Testing
import CoreGraphics
@testable import ReadleReview
@testable import ReadleModel
import ReadleSpeech

@Test
func blankingKeepsNeighboringPunctuationAndAnswerLetterCount() {
    let pieces = SentencePieces.blanked("She said (____), then left.", answer: "café-42!")
    #expect(pieces == [
        .word("She"), .word("said"), .gap(SentenceGap(letters: 6, prefix: "(", suffix: "),")),
        .word("then"), .word("left.")
    ])
}

@Test
func fillingReplacesOnlyGapAndMarksWholeAnswer() {
    let pieces: [SentencePiece] = [
        .word("We"), .gap(SentenceGap(letters: 4, prefix: "(", suffix: ").")), .word("again.")
    ]
    #expect(SentencePieces.filled(pieces, with: "went", tone: .focus) == [
        .word("We"), .marked("(went).", tone: .focus), .word("again.")
    ])
}

@Test
func markingHighlightsOnlyTheFirstWholeWhitespaceDelimitedOccurrence() {
    #expect(SentencePieces.marking("cat", in: "cat scatter cat.", tone: .correct) == [
        .marked("cat", tone: .correct), .word("scatter"), .word("cat.")
    ])
}

@Test
func shadowingMarksCorrectAndIncorrectSpokenWords() {
    let result = SpeechComparisonResult(
        matchedWords: 2, totalWords: 3, targetWordMatched: [true, false, true],
        percent: 66, missing: ["bright"], extra: ["wrong"]
    )
    #expect(SentencePieces.shadowing("A bright day.", result: result) == [
        .marked("A", tone: .correct), .marked("bright", tone: .focus), .marked("day.", tone: .correct)
    ])
}

@Test
func speechLabelSpellsOutGapAndPreservesSentenceWords() {
    let pieces: [SentencePiece] = [
        .word("We"), .gap(SentenceGap(letters: 5, prefix: "(", suffix: ").")),
        .marked("today", tone: .correct)
    ]
    #expect(SentencePieces.speechLabel(for: pieces) == "We (空缺，5 个字母). today")
}

@Test
func flowRowsKeepExactFitTogetherAndWrapOverflow() {
    let rows = FlowLayout.rows(
        sizes: [CGSize(width: 4, height: 10), CGSize(width: 5, height: 12), CGSize(width: 3, height: 8)],
        baselines: [7, 8, 6], maxWidth: 10, spacing: 1
    )
    #expect(rows.map(\.indices) == [0..<2, 2..<3])
    #expect(rows.map(\.width) == [10, 3])
}

@Test
func reviewSummaryCopyDistinguishesRememberedAndNoRememberedWords() {
    let remembered = ReviewSummary(reviewed: 5, again: 2, remainingDue: 3, itemKinds: [.word])
    let noRemembered = ReviewSummary(reviewed: 4, again: 4, remainingDue: 0, itemKinds: [.word])
    #expect(ReviewSummaryCopy.headline(remembered).lead == "今天又记住了 ")
    #expect(ReviewSummaryCopy.headline(remembered).count == 3)
    #expect(ReviewSummaryCopy.headline(remembered).tail == " 个词")
    #expect(ReviewSummaryCopy.detail(remembered) == [
        "一共复习了 5 个词。",
        "有几个词这次没想起来，过一会儿会再来一次，很正常。",
        "今天的复习量到这里，剩下的词明天继续。"
    ])
    #expect(ReviewSummaryCopy.headline(noRemembered).lead == "今天复习了 ")
    #expect(ReviewSummaryCopy.headline(noRemembered).count == 4)
    #expect(ReviewSummaryCopy.headline(noRemembered).tail == " 个词")
    #expect(ReviewSummaryCopy.detail(noRemembered) == [
        "一共复习了 4 个词。",
        "有几个词这次没想起来，过一会儿会再来一次，很正常。"
    ])
}

@Test
func sentenceReviewCopyUsesListeningAndSentenceLanguage() {
    let item = ReviewItem(
        id: 1, kind: .sentence, key: "A whole sentence.", form: .listening, prompt: "",
        answer: "A whole sentence.", meaning: nil, sentence: "A whole sentence.", translation: "完整句子。", isNew: true
    )
    #expect(ReviewCardCopy.title(for: [.sentence]) == "句子复习")
    #expect(ReviewCardCopy.title(for: [.word, .sentence]) == "词句复习")
    #expect(ReviewCardCopy.guidance(for: item) == "听完整句话，先自己说一遍，再看答案。")
    #expect(ReviewCardCopy.gradePrompt(for: item) == "这句话，你记得多清楚？")
}

@Test
func sentenceAndMixedSummaryCopyNamesReviewedContent() {
    let sentence = ReviewSummary(reviewed: 2, again: 1, remainingDue: 2, itemKinds: [.sentence])
    let mixed = ReviewSummary(reviewed: 3, again: 0, remainingDue: 1, itemKinds: [.word, .sentence])
    #expect(ReviewSummaryCopy.headline(sentence).lead == "今天又记住了 ")
    #expect(ReviewSummaryCopy.headline(sentence).count == 1)
    #expect(ReviewSummaryCopy.headline(sentence).tail == " 个句子")
    #expect(ReviewSummaryCopy.detail(sentence) == [
        "一共复习了 2 个句子。",
        "有几句话这次没想起来，过一会儿会再来一次，很正常。",
        "今天的复习量到这里，剩下的句子明天继续。"
    ])
    #expect(ReviewSummaryCopy.headline(mixed).tail == " 项复习内容")
    #expect(ReviewSummaryCopy.detail(mixed) == [
        "一共复习了 3 项复习内容。",
        "今天的复习量到这里，剩下的复习内容明天继续。"
    ])
}

@Test
func dictationFeedbackIncludesMeaningOnlyWhenAvailable() {
    let withMeaning = DictationItem(id: 7, sentence: "A clear example.", prompt: "A ____ example.", answer: "clear", headword: "clear", meaning: "清楚的")
    let withoutMeaning = DictationItem(id: 8, sentence: "A clear example.", prompt: "A ____ example.", answer: "clear", headword: "clear", meaning: nil)
    #expect(DictationFeedback.message(for: withMeaning, verdict: .correct) == "对了，clear。这里是意思是“清楚的”。")
    #expect(DictationFeedback.message(for: withoutMeaning, verdict: .correct) == "对了，clear。")
    #expect(DictationFeedback.message(for: withMeaning, verdict: .wrong) == "这次是 clear，意思是“清楚的”。再听一遍也没关系。")
    #expect(DictationFeedback.message(for: withoutMeaning, verdict: .wrong) == "这次是 clear。再听一遍也没关系。")
}
