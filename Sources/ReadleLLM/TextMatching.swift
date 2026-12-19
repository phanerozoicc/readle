import Foundation

/// Ways of locating model output inside the text it was built from. All of them are exact and case-sensitive,
/// because the reading view has to highlight these spans as they appear.
enum TextMatching {
    static func trimmed(_ text: String) -> String {
        guard let start = text.firstIndex(where: isContent), let end = text.lastIndex(where: isContent) else {
            return ""
        }
        return String(text[start...end])
    }

    static func isContent(_ character: Character) -> Bool {
        character.unicodeScalars.contains { CharacterSet.alphanumerics.contains($0) }
    }

    /// Every occurrence of `phrase` in `text` that is not glued to a letter on either side, ignoring case.
    static func wholePhraseRanges(of phrase: String, in text: String) -> [Range<String.Index>] {
        guard !phrase.isEmpty else { return [] }
        var ranges: [Range<String.Index>] = []
        var searchStart = text.startIndex
        while let found = text.range(of: phrase, options: .caseInsensitive, range: searchStart..<text.endIndex) {
            searchStart = found.upperBound
            let touchesLetterBefore = found.lowerBound > text.startIndex && text[text.index(before: found.lowerBound)].isLetter
            let touchesLetterAfter = found.upperBound < text.endIndex && text[found.upperBound].isLetter
            if !touchesLetterBefore, !touchesLetterAfter {
                ranges.append(found)
            }
        }
        return ranges
    }

    /// Digit runs as written, so `1,000` and `3.14` each stay one number.
    static func numbers(in text: String) -> Set<String> {
        var found = Set<String>()
        var digits = ""
        var pendingSeparator = ""
        func flush() {
            if !digits.isEmpty {
                found.insert(digits)
            }
            digits = ""
            pendingSeparator = ""
        }
        for character in text {
            if character.isASCII, character.isNumber {
                digits += pendingSeparator
                digits.append(character)
                pendingSeparator = ""
            } else if character == "." || character == ",", !digits.isEmpty {
                pendingSeparator.append(character)
            } else {
                flush()
            }
        }
        flush()
        return found
    }

    /// The text without surrounding whitespace, or `rejectedByValidation` when nothing is left.
    static func required(_ text: String, field: String) throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw LLMError.rejectedByValidation("\(field)是空的")
        }
        return trimmed
    }
}
