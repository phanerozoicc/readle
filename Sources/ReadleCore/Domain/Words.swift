import Foundation

/// A word's place in the learning loop. Rows are only stored once a word leaves `unseen`.
public enum WordState: Int, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    case unseen
    /// Opened in the word card but not queued for review.
    case learning
    /// Has a review card.
    case reviewing
    case mastered
    /// "Too easy": never marked again unless the user queues it on purpose.
    case ignored

    public var id: Int { rawValue }

    public var name: String {
        switch self {
        case .unseen: "未见"
        case .learning: "学习中"
        case .reviewing: "复习中"
        case .mastered: "已掌握"
        case .ignored: "已忽略"
        }
    }
}

public struct WordRecord: Codable, Sendable, Equatable, Hashable, Identifiable {
    /// Lowercased headword.
    public var id: String { word }
    public var word: String
    public var state: WordState
    public var lookupCount: Int
    public var firstSeenAt: Date?
    public var lastSeenAt: Date?
    /// When the state last changed.
    public var stateChangedAt: Date?
    public var updatedAt: Date
}

public enum MnemonicKind: String, Codable, Sendable, CaseIterable, Identifiable, Hashable {
    /// A memory hook. Not an etymology.
    case tip
    /// The real origin of the word.
    case etymology

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .tip: "记忆技巧"
        case .etymology: "真实词源"
        }
    }
}

/// Where a mnemonic text came from.
public enum MnemonicSource: Sendable, Equatable, Hashable, Codable {
    case model(String)
    case web(String?)
    case user

    public var isUser: Bool {
        self == .user
    }

    /// Stored and exported as one string: "user", "model:<tag>", or "web:<url>".
    var storageKey: String {
        switch self {
        case .model(let tag): "model:\(tag)"
        case .web(let url): "web:\(url ?? "")"
        case .user: "user"
        }
    }

    public init(from decoder: Decoder) throws {
        let key = try decoder.singleValueContainer().decode(String.self)
        let parts = key.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        switch parts.first {
        case "user" where parts.count == 1: self = .user
        case "model" where parts.count == 2: self = .model(String(parts[1]))
        case "web" where parts.count == 2: self = .web(parts[1].isEmpty ? nil : String(parts[1]))
        default:
            throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Unknown mnemonic source \(key)"))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(storageKey)
    }
}

/// One text per word and kind. A user's own text is never replaced by a generated one.
public struct Mnemonic: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String { "\(word)|\(kind.rawValue)" }
    public var word: String
    public var kind: MnemonicKind
    public var text: String
    public var source: MnemonicSource
    public internal(set) var createdAt: Date
    public internal(set) var updatedAt: Date

    /// Text written or corrected by the user; wins permanently.
    public var isUserOverride: Bool { source.isUser }

    public init(word: String, kind: MnemonicKind, text: String, source: MnemonicSource) {
        self.word = word
        self.kind = kind
        self.text = text
        self.source = source
        let now = Date()
        self.createdAt = now
        self.updatedAt = now
    }
}
