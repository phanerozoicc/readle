import Foundation

/// Maps ranges reported while speaking back to the tokens of the spoken text.
public struct SpeechTokenIndex: Sendable {
    /// The token ranges the index was built from, in text order.
    public let ranges: [NSRange]

    /// Creates an index over `ranges`: UTF-16 ranges that ascend and do not overlap, as tokenizers emit them.
    public init(_ ranges: [NSRange]) {
        self.ranges = ranges
    }

    /// The indices of the tokens that overlap `spoken`, a UTF-16 range of the same text.
    /// Nil when `spoken` covers only what lies between tokens, such as whitespace or punctuation.
    public func indices(in spoken: NSRange) -> Range<Int>? {
        let end = spoken.location + spoken.length
        guard spoken.length > 0 else { return nil }
        let first = lowerBound { ranges[$0].location + ranges[$0].length > spoken.location }
        let afterLast = lowerBound { ranges[$0].location >= end }
        return first < afterLast ? first..<afterLast : nil
    }

    /// The first position from which on `holds`, given that `holds` is false before it.
    private func lowerBound(_ holds: (Int) -> Bool) -> Int {
        var low = 0
        var high = ranges.count
        while low < high {
            let mid = (low + high) / 2
            if holds(mid) {
                high = mid
            } else {
                low = mid + 1
            }
        }
        return low
    }
}
