import Foundation

struct WebFetch: Sendable {
    struct Payload: Sendable {
        let data: Data
        let url: URL
        let charset: String?
    }

    private let session: URLSession

    init(session: URLSession) {
        self.session = session
    }

    func get(_ url: URL) async throws -> Payload {
        let (data, response) = try await session.data(from: url)
        guard let http = response as? HTTPURLResponse else { throw SourceError.notHTTP }
        guard (200..<300).contains(http.statusCode) else { throw SourceError.httpStatus(http.statusCode) }
        return Payload(data: data, url: http.url ?? url, charset: http.textEncodingName)
    }

    func decode(_ payload: Payload) -> String {
        let utf8 = String(decoding: payload.data, as: UTF8.self)
        guard let charset = payload.charset else { return utf8 }
        let ianaEncoding = CFStringConvertIANACharSetNameToEncoding(charset as CFString)
        guard ianaEncoding != kCFStringEncodingInvalidId else { return utf8 }
        let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(ianaEncoding))
        return String(data: payload.data, encoding: encoding) ?? utf8
    }
}
