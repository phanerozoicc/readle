import Foundation

/// Why a model call failed. Callers branch on the case; the payload is shown to the learner in Simplified Chinese.
public enum LLMError: Error, Equatable, Sendable {
    /// The server did not answer at all: wrong address, connection refused, or nothing before the timeout.
    case unreachable(String)
    /// HTTP 401 or 403. The key is missing, wrong, or not allowed to use this model.
    case unauthorized
    /// HTTP 429.
    case rateLimited
    /// Any other non-2xx status, with the message the server put in its error body.
    case serverStatus(code: Int, message: String)
    /// The server answered, but its text is not the JSON object the schema asked for.
    case invalidJSON(String)
    /// The JSON parsed, but contradicts the request it was built from, so it must not be shown.
    case rejectedByValidation(String)
    /// The surrounding task was cancelled before the answer arrived.
    case cancelled
}

extension LLMError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .unreachable(let detail):
            "连不上模型服务，请检查设置里的地址。\(detail)"
        case .unauthorized:
            "模型服务不接受这个 API key，请到设置里检查。"
        case .rateLimited:
            "模型服务忙，请稍等片刻再试。"
        case .serverStatus(let code, let message):
            "模型服务拒绝了请求（HTTP \(code)）。\(message)"
        case .invalidJSON(let reason):
            "模型没有按要求返回 JSON。\(reason)"
        case .rejectedByValidation(let reason):
            "模型这次的回答没有通过核对，已丢弃。\(reason)"
        case .cancelled:
            "已取消。"
        }
    }
}
