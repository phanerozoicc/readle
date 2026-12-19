import Foundation

/// One model call whose answer is decoded into `Output` and checked against the request before anyone sees it.
public protocol LLMTask: Sendable {
    associatedtype Output: Decodable & Sendable

    /// Schema name sent with the request.
    static var schemaName: String { get }
    static var outputSchema: LLMSchema { get }
    /// Sampling temperature; `nil` leaves the server's default.
    static var temperature: Double? { get }
    var messages: [LLMMessage] { get }

    /// Narrows the parts that cannot be trusted, and throws `LLMError.rejectedByValidation` when the core of the
    /// answer contradicts the request.
    func validate(_ output: Output) throws -> Output
}

extension LLMTask {
    public static var temperature: Double? { nil }

    /// Sends the request, decodes the answer, and validates it.
    public func run(client: LLMClient) async throws -> Output {
        let text = try await client.complete(
            messages: messages,
            jsonSchema: LLMOutputSchema(name: Self.schemaName, structure: Self.outputSchema),
            temperature: Self.temperature
        )
        return try validate(try Self.decode(text))
    }

    private static func decode(_ text: String) throws -> Output {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Servers that ignore response_format sometimes wrap the object in a Markdown fence.
        guard let start = trimmed.firstIndex(of: "{"), let end = trimmed.lastIndex(of: "}"), start < end else {
            throw LLMError.invalidJSON("回答里没有 JSON 对象")
        }
        do {
            return try JSONDecoder().decode(Output.self, from: Data(trimmed[start...end].utf8))
        } catch let error as DecodingError {
            throw LLMError.invalidJSON(error.readableReason)
        }
    }
}

private extension DecodingError {
    var readableReason: String {
        switch self {
        case .keyNotFound(let key, let context):
            return "缺少字段 \(Self.path(context.codingPath + [key]))"
        case .typeMismatch(_, let context), .valueNotFound(_, let context):
            return "字段 \(Self.path(context.codingPath)) 的值类型不对"
        case .dataCorrupted(let context):
            return context.codingPath.isEmpty
                ? "JSON 不完整或格式不对"
                : "字段 \(Self.path(context.codingPath)) 的值不在允许的范围内"
        @unknown default:
            return "JSON 内容不符合要求"
        }
    }

    private static func path(_ keys: [any CodingKey]) -> String {
        keys.reduce(into: "") { path, key in
            if let index = key.intValue {
                path += "[\(index)]"
            } else {
                path += path.isEmpty ? key.stringValue : "." + key.stringValue
            }
        }
    }
}
