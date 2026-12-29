import Foundation
import AVFAudio
import Testing
@testable import ReadleSpeech

@Suite struct SpeechComparisonTests {
    @Test func normalizesCaseAccentsAndPunctuation() {
        let result = SpeechComparison.score(target: "Café, DON'T stop!", recognized: "cafe don't stop")
        #expect(result.matchedWords == 3)
        #expect(result.percent == 100)
        #expect(result.missing.isEmpty)
    }

    @Test func splitsDashesAndSlashesAndNormalizesApostrophes() {
        let words = SpeechComparison.words(in: "well-known rock/roll don't")
        #expect(words.map(\.text) == ["well", "known", "rock", "roll", "dont"])
    }

    @Test func mapsUTF16RangesAcrossEmojiAndDiacritics() {
        let words = SpeechComparison.words(in: "😀 Café au")
        #expect(words.map(\.text) == ["cafe", "au"])
        #expect(words[0].range == NSRange(location: 3, length: 4))
        #expect(words[1].range == NSRange(location: 8, length: 2))
    }

    @Test func reportsMissingAndExtraWordsInOrder() {
        let result = SpeechComparison.score(target: "one two three", recognized: "one loud three four")
        #expect(result.matchedWords == 2)
        #expect(result.targetWordMatched == [true, false, true])
        #expect(result.missing == ["two"])
        #expect(result.extra == ["loud", "four"])
    }

    @Test func repeatedWordsAlignIndividually() {
        let result = SpeechComparison.score(target: "go go home", recognized: "go home")
        #expect(result.matchedWords == 2)
        #expect(result.targetWordMatched.filter { $0 }.count == 2)
        #expect(result.missing == ["go"])
        #expect(result.extra.isEmpty)
    }

    @Test func emptyTargetHasZeroScore() {
        let result = SpeechComparison.score(target: "", recognized: "anything")
        #expect(result.totalWords == 0)
        #expect(result.percent == 0)
        #expect(result.extra == ["anything"])
    }

    @Test func tokenIndexFindsOverlapsAndIgnoresGaps() {
        let index = SpeechTokenIndex([NSRange(location: 0, length: 3), NSRange(location: 5, length: 4), NSRange(location: 12, length: 2)])
        #expect(index.indices(in: NSRange(location: 1, length: 1)) == 0..<1)
        #expect(index.indices(in: NSRange(location: 3, length: 2)) == nil)
        #expect(index.indices(in: NSRange(location: 4, length: 9)) == 1..<3)
    }

    @Test func speechRateClampsAndInterpolates() {
        #expect(SpeechRate.map(0.1) == SpeechRate.map(0.75))
        #expect(SpeechRate.map(2) == SpeechRate.map(1.25))
        #expect(SpeechRate.map(1) == AVSpeechUtteranceDefaultSpeechRate)
        #expect(SpeechRate.map(0.875) < SpeechRate.map(1))
        #expect(SpeechRate.speeds == [0.75, 1, 1.25])
    }

    @Test func accentsExposeStableLanguageTags() {
        #expect(SpeechAccent.allCases.map(\.rawValue) == ["en-GB", "en-US"])
        #expect(SpeechAccent.british.id == "en-GB")
    }
}
