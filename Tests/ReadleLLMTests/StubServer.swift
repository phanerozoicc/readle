import Foundation
import Network
import ReadleLLM

/// An HTTP/1.1 server on 127.0.0.1 that records each request and answers with what its responder returns.
final class StubServer: @unchecked Sendable {
    struct Request: @unchecked Sendable {
        let method: String
        let path: String
        let headers: [String: String]
        let body: Data

        var bodyJSON: [String: Any] {
            get throws {
                guard let object = try JSONSerialization.jsonObject(with: body) as? [String: Any] else {
                    throw Failure("request body is not a JSON object")
                }
                return object
            }
        }

        var responseFormatType: String? {
            (try? bodyJSON)?["response_format"].flatMap { $0 as? [String: Any] }?["type"] as? String
        }

        var userContent: String? {
            guard
                let messages = (try? bodyJSON)?["messages"] as? [[String: String]],
                let user = messages.last(where: { $0["role"] == "user" })
            else { return nil }
            return user["content"]
        }

        var systemContent: String? {
            guard
                let messages = (try? bodyJSON)?["messages"] as? [[String: String]],
                let system = messages.first(where: { $0["role"] == "system" })
            else { return nil }
            return system["content"]
        }
    }

    struct Response: Sendable {
        var status: Int
        var body: Data

        /// The `chat/completions` envelope with `content` as the assistant's text.
        static func completion(_ content: String, status: Int = 200) -> Response {
            Response(status: status, body: jsonData(["choices": [["message": ["role": "assistant", "content": content]]]]))
        }

        /// The usual error envelope, `{"error": {"message": …}}`.
        static func failure(_ status: Int, message: String) -> Response {
            Response(status: status, body: jsonData(["error": ["message": message]]))
        }

        /// An error body that is not JSON at all.
        static func plainText(_ status: Int, _ text: String) -> Response {
            Response(status: status, body: Data(text.utf8))
        }

        private static func jsonData(_ object: [String: Any]) -> Data {
            try! JSONSerialization.data(withJSONObject: object)
        }
    }

    struct Failure: Error {
        let message: String

        init(_ message: String) {
            self.message = message
        }
    }

    private let listener: NWListener
    private let queue = DispatchQueue(label: "readle.llm.tests.stub")
    private let lock = NSLock()
    private var requests: [Request] = []
    private var responder: @Sendable (Request) -> Response? = { _ in .completion("{}") }
    private var arrivalWatchers: [Int: CheckedContinuation<Void, Never>] = [:]

    var recordedRequests: [Request] {
        lock.lock()
        defer { lock.unlock() }
        return requests
    }

    init() throws {
        listener = try NWListener(using: .tcp, on: .any)
    }

    /// Starts listening and returns the chosen port.
    func start() throws -> UInt16 {
        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { state in
            if case .ready = state { ready.signal() }
            if case .failed = state { ready.signal() }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.serve(connection)
        }
        listener.start(queue: queue)
        ready.wait()
        guard let port = listener.port else {
            throw Failure("listener did not become ready")
        }
        return port.rawValue
    }

    func stop() {
        listener.cancel()
    }

    /// Resumes once at least `count` requests have been recorded.
    func waitForRequests(_ count: Int) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            lock.lock()
            if requests.count >= count {
                lock.unlock()
                continuation.resume()
            } else {
                arrivalWatchers[count] = continuation
                lock.unlock()
            }
        }
    }

    /// Sets what requests are answered with. A returned `nil` leaves the connection open without answering.
    func respond(_ responder: @escaping @Sendable (Request) -> Response?) {
        lock.lock()
        defer { lock.unlock() }
        self.responder = responder
    }

    private func serve(_ connection: NWConnection) {
        connection.start(queue: queue)
        var buffer = Data()
        func receiveMore() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { data, _, isComplete, error in
                if let data {
                    buffer.append(data)
                }
                if let request = Self.parse(buffer) {
                    self.answer(request, on: connection)
                } else if isComplete || error != nil {
                    connection.cancel()
                } else {
                    receiveMore()
                }
            }
        }
        receiveMore()
    }

    private func answer(_ request: Request, on connection: NWConnection) {
        lock.lock()
        requests.append(request)
        let response = responder(request)
        let watcher = arrivalWatchers.removeValue(forKey: requests.count)
        lock.unlock()
        watcher?.resume()

        guard let response else { return }
        let reason = HTTPURLResponse.localizedString(forStatusCode: response.status)
        let head = "HTTP/1.1 \(response.status) \(reason)\r\nContent-Length: \(response.body.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8) + response.body, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private static func parse(_ data: Data) -> Request? {
        guard let headerEnd = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let headerText = String(decoding: data[..<headerEnd.lowerBound], as: UTF8.self)
        var lines = headerText.components(separatedBy: "\r\n")
        let requestLine = lines.removeFirst().split(separator: " ")
        guard requestLine.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        guard let length = headers["content-length"].flatMap({ Int($0) }) else { return nil }
        let bodyStart = headerEnd.upperBound
        guard data.endIndex - bodyStart >= length else { return nil }
        return Request(
            method: String(requestLine[0]),
            path: String(requestLine[1]),
            headers: headers,
            body: Data(data[bodyStart..<(bodyStart + length)])
        )
    }
}

/// Runs `body` against a fresh stub server that is stopped afterwards.
func withServer<Result>(_ body: (StubServer, UInt16) async throws -> Result) async throws -> Result {
    let server = try StubServer()
    let port = try server.start()
    defer { server.stop() }
    return try await body(server, port)
}

/// A session that never routes 127.0.0.1 through a system proxy, so the tests stay local on any machine.
func localSession() -> URLSession {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.connectionProxyDictionary = [
        kCFProxyTypeKey as String: kCFProxyTypeNone,
        kCFNetworkProxiesHTTPEnable as String: 0,
        kCFNetworkProxiesHTTPSEnable as String: 0,
    ]
    return URLSession(configuration: configuration)
}

func stubClient(port: UInt16, apiKey: String = "test-key", timeout: TimeInterval = 5) -> LLMClient {
    LLMClient(
        baseURL: URL(string: "http://127.0.0.1:\(port)/v1")!,
        model: "test-model",
        apiKey: { apiKey },
        session: localSession(),
        timeout: timeout
    )
}

/// Runs `task` against a stub that answers `content`, and returns what the task hands back.
func answered<T: LLMTask>(_ task: T, content: String, status: Int = 200) async throws -> T.Output {
    try await withServer { server, port in
        server.respond { _ in .completion(content, status: status) }
        return try await task.run(client: stubClient(port: port))
    }
}

func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
    try JSONDecoder().decode(type, from: Data(json.utf8))
}
