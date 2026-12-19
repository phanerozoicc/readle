import Foundation

/// One turn of the conversation sent to the model.
public struct LLMMessage: Codable, Sendable, Equatable {
    public enum Role: String, Codable, Sendable {
        case system, user, assistant
    }

    public var role: Role
    public var content: String

    public init(role: Role, content: String) {
        self.role = role
        self.content = content
    }

    public static func system(_ content: String) -> LLMMessage {
        LLMMessage(role: .system, content: content)
    }

    public static func user(_ content: String) -> LLMMessage {
        LLMMessage(role: .user, content: content)
    }
}

/// Calls `chat/completions` on any OpenAI-compatible server and returns the text of its answer.
public struct LLMClient: Sendable {
    private let endpoint: URL
    private let model: String
    private let apiKey: @Sendable () -> String
    private let session: URLSession
    private let timeout: TimeInterval

    /// - Parameters:
    ///   - baseURL: The API root, including any version path, such as `http://localhost:8080/v1`.
    ///   - apiKey: Read on every call, so the key itself is owned elsewhere. An empty string sends no `Authorization` header.
    ///   - timeout: Seconds to wait for the answer to one request.
    public init(
        baseURL: URL,
        model: String,
        apiKey: @escaping @Sendable () -> String,
        session: URLSession = URLSession(configuration: .ephemeral),
        timeout: TimeInterval = 180
    ) {
        self.endpoint = baseURL.appendingPathComponent("chat/completions")
        self.model = model
        self.apiKey = apiKey
        self.session = session
        self.timeout = timeout
    }

    /// Asks for an answer shaped by `jsonSchema` and returns its raw text.
    ///
    /// A server that rejects the strict schema with HTTP 400 gets one retry in plain `json_object` mode, without
    /// optional sampling parameters, because a 400 does not say which part of the request it objected to.
    public func complete(
        messages: [LLMMessage],
        jsonSchema: LLMOutputSchema,
        temperature: Double? = nil
    ) async throws -> String {
        do {
            return try await send(messages, format: .jsonSchema(jsonSchema), temperature: temperature)
        } catch LLMError.serverStatus(code: 400, _) {
            return try await send(messages, format: .jsonObject, temperature: nil)
        }
    }

    private func send(_ messages: [LLMMessage], format: ResponseFormat, temperature: Double?) async throws -> String {
        if Task.isCancelled {
            throw LLMError.cancelled
        }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let key = apiKey()
        if !key.isEmpty {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        request.httpBody = try encoder.encode(
            RequestBody(model: model, messages: messages, responseFormat: format, temperature: temperature)
        )

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw LLMError.cancelled
        } catch let error as URLError {
            throw Self.transportFailure(error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw LLMError.unreachable("服务器没有返回 HTTP 响应")
        }
        switch http.statusCode {
        case 200...299:
            return try Self.answerText(in: data)
        case 401, 403:
            throw LLMError.unauthorized
        case 429:
            throw LLMError.rateLimited
        case let code:
            throw LLMError.serverStatus(code: code, message: Self.failureMessage(in: data))
        }
    }

    /// The reason a request never got an answer, in Simplified Chinese whatever the system language is.
    private static func transportFailure(_ error: URLError) -> LLMError {
        if error.code == .cancelled {
            return .cancelled
        }
        switch error.code {
        case .timedOut:
            return .unreachable("等待回复超时")
        case .cannotFindHost, .dnsLookupFailed:
            return .unreachable("找不到这个地址")
        case .cannotConnectToHost, .networkConnectionLost:
            return .unreachable("连接被拒绝或中断")
        case .notConnectedToInternet, .dataNotAllowed:
            return .unreachable("本机没有联网")
        case .secureConnectionFailed:
            return .unreachable("安全连接失败")
        default:
            return .unreachable("网络错误（\(error.code.rawValue)）")
        }
    }

    private static func answerText(in data: Data) throws -> String {
        struct ChatCompletion: Decodable {
            struct Choice: Decodable {
                struct Message: Decodable {
                    let content: String?
                }
                let message: Message
            }
            let choices: [Choice]
        }
        let completion = try? JSONDecoder().decode(ChatCompletion.self, from: data)
        guard let content = completion?.choices.first?.message.content, !content.isEmpty else {
            throw LLMError.invalidJSON("服务器响应里没有回答文本")
        }
        return content
    }

    private static func failureMessage(in data: Data) -> String {
        guard
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let failure = object["error"]
        else {
            return String(decoding: data.prefix(200), as: UTF8.self)
        }
        if let detail = failure as? [String: Any] {
            return detail["message"] as? String ?? ""
        }
        return failure as? String ?? ""
    }
}

private enum ResponseFormat: Encodable {
    case jsonSchema(LLMOutputSchema)
    case jsonObject

    private enum CodingKeys: String, CodingKey {
        case type
        case schema = "json_schema"
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .jsonSchema(let schema):
            try container.encode("json_schema", forKey: .type)
            try container.encode(schema, forKey: .schema)
        case .jsonObject:
            try container.encode("json_object", forKey: .type)
        }
    }
}

private struct RequestBody: Encodable {
    var model: String
    var messages: [LLMMessage]
    var responseFormat: ResponseFormat
    var temperature: Double?

    private enum CodingKeys: String, CodingKey {
        case model, messages, temperature
        case responseFormat = "response_format"
    }
}
