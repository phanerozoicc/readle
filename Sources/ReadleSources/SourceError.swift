import Foundation

public enum SourceError: Error, Equatable, Sendable {
    case notHTTP
    case httpStatus(Int)
    case notFeed
    case noArticle
    case emptyText
}

extension SourceError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notHTTP:
            "这个地址不是 http 或 https 链接。"
        case .httpStatus(let code):
            "服务器返回了 \(code)，没有拿到内容。"
        case .notFeed:
            "这个地址不是 RSS、Atom 或 JSON Feed 订阅源。"
        case .noArticle:
            "这个页面找不到可读的正文（少于 200 个字符）。"
        case .emptyText:
            "没有可以导入的文字。"
        }
    }
}
