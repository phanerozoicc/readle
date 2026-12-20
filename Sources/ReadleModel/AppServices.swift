import Foundation
import ReadleCore
import Security

/// Time as the app sees it: the moment stamped on records, and a monotonic reading for measuring how long something took.
public protocol AppClock: Sendable {
    var now: Date { get }
    /// Seconds since an arbitrary origin. Does not advance while the Mac sleeps, so a closed lid never counts as study time.
    var uptime: TimeInterval { get }
}

public struct SystemClock: AppClock {
    public init() {}

    public var now: Date { Date() }
    public var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }
}

/// Where the LLM API key and other secrets live: the Keychain, never the database.
public struct SecretStore: Sendable {
    public static let defaultService = "dev.readle.Readle"
    public static let llmKeyAccount = "llm.apiKey"

    public let service: String

    public init(service: String = SecretStore.defaultService) {
        self.service = service
    }

    public func read(_ account: String) throws -> String? {
        var query = base(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data else { throw SecretStoreError.unreadable(account) }
            return String(decoding: data, as: UTF8.self)
        case errSecItemNotFound:
            return nil
        default:
            throw SecretStoreError.status(status)
        }
    }

    public func write(_ secret: String, to account: String) throws {
        let query = base(account)
        let value: [String: Any] = [kSecValueData as String: Data(secret.utf8)]
        let status = SecItemUpdate(query as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound {
            try check(SecItemAdd(query.merging(value) { $1 } as CFDictionary, nil))
        } else {
            try check(status)
        }
    }

    public func delete(_ account: String) throws {
        let status = SecItemDelete(base(account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw SecretStoreError.status(status) }
    }

    private func base(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    private func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw SecretStoreError.status(status) }
    }
}

public enum SecretStoreError: Error, LocalizedError, Equatable {
    case status(OSStatus)
    case unreadable(String)

    public var errorDescription: String? {
        switch self {
        case .status(let code): "钥匙串操作失败（代码 \(code)）"
        case .unreadable(let account): "钥匙串里的 \(account) 读不出来"
        }
    }
}

/// One OpenAI-compatible backend as the learner configured it. Base URL and model live in UserDefaults; the key in the Keychain.
public struct LLMBackendConfiguration: Codable, Hashable, Sendable {
    public static let localMagpie = LLMBackendConfiguration(
        baseURL: URL(string: "http://127.0.0.1:3425/v1")!,
        model: "auto/glm-5.4"
    )

    private static let baseURLKey = "backend.baseURL"
    private static let modelKey = "backend.model"
    private static let enabledKey = "backend.isEnabled"

    public var baseURL: URL
    public var model: String
    /// Off means no request leaves this Mac: reading falls back to the dictionary alone.
    public var isEnabled: Bool

    public init(baseURL: URL, model: String, isEnabled: Bool = true) {
        self.baseURL = baseURL
        self.model = model
        self.isEnabled = isEnabled
    }

    public var isConfigured: Bool {
        isEnabled && !(baseURL.host ?? "").isEmpty && !model.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Tags every cached model result. Switching backends never invalidates a cache.
    public var modelTag: String { "\(baseURL.host ?? "local")/\(model)" }

    public static func load(from defaults: UserDefaults) -> LLMBackendConfiguration {
        guard let string = defaults.string(forKey: baseURLKey), let url = URL(string: string, encodingInvalidCharacters: false) else {
            return localMagpie
        }
        return LLMBackendConfiguration(
            baseURL: url,
            model: defaults.string(forKey: modelKey) ?? localMagpie.model,
            isEnabled: defaults.object(forKey: enabledKey) as? Bool ?? true
        )
    }

    public func save(to defaults: UserDefaults) {
        defaults.set(baseURL.absoluteString, forKey: Self.baseURLKey)
        defaults.set(model, forKey: Self.modelKey)
        defaults.set(isEnabled, forKey: Self.enabledKey)
    }
}

public enum DictionaryStatus: Sendable, Equatable {
    case ready(entryCount: Int, path: String)
    case notInstalled
    case failed(String)
}

public enum BackendCheck: Sendable, Equatable {
    case idle
    case checking
    case ok(modelTag: String)
    case failed(String)
}

/// Everything the app model talks to. Tests build one with a temporary store, the fixture dictionary, and fakes.
public struct AppServices: Sendable {
    public let store: ReadleStore
    public let dictionary: (any DictionaryService)?
    public let makeModel: LLMServiceFactory
    public let speech: any Speaking
    public let transcription: (any Transcribing)?
    public let sources: any SourceFetching
    public let secrets: SecretStore
    public let defaults: UserDefaults
    public let clock: any AppClock
    /// The calendar the store was built with; days and weeks are read the same way everywhere.
    public let calendar: Calendar

    public init(
        store: ReadleStore,
        dictionary: (any DictionaryService)?,
        makeModel: @escaping LLMServiceFactory,
        speech: any Speaking,
        transcription: (any Transcribing)?,
        sources: any SourceFetching,
        secrets: SecretStore,
        defaults: UserDefaults,
        clock: any AppClock,
        calendar: Calendar
    ) {
        self.store = store
        self.dictionary = dictionary
        self.makeModel = makeModel
        self.speech = speech
        self.transcription = transcription
        self.sources = sources
        self.secrets = secrets
        self.defaults = defaults
        self.clock = clock
        self.calendar = calendar
    }

    /// What the app ships with: the default store, system speech and recognition, the Keychain, and the local Magpie
    /// backend. The dictionary is opened by `ReadleAppModel.start()` when it is installed.
    @MainActor public static func live(defaults: UserDefaults = .standard) throws -> AppServices {
        AppServices(
            store: try ReadleStore(),
            dictionary: nil,
            makeModel: LLMBackend.factory,
            speech: SpeechService(),
            transcription: TranscriptionService(),
            sources: SourceFetcher(),
            secrets: SecretStore(),
            defaults: defaults,
            clock: SystemClock(),
            calendar: .current
        )
    }
}
