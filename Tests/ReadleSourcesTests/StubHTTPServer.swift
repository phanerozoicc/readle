import Foundation
import Network

/// Serves canned responses on loopback so no test touches the real network.
final class StubHTTPServer: @unchecked Sendable {
    struct Response {
        var status = 200
        var headers: [String: String] = [:]
        var body = Data()

        static func ok(_ text: String, type: String) -> Response {
            Response(headers: ["Content-Type": type], body: Data(text.utf8))
        }
    }

    private let listener: NWListener
    private let queue = DispatchQueue(label: "readle.sources.tests.stub")
    private let routes: [String: Response]

    init(routes: [String: Response]) throws {
        self.routes = routes
        self.listener = try NWListener(using: .tcp, on: .any)
    }

    func start() async throws {
        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    self.listener.stateUpdateHandler = nil
                    continuation.resume()
                case .failed(let error):
                    self.listener.stateUpdateHandler = nil
                    continuation.resume(throwing: error)
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }
    }

    var baseURL: URL {
        URL(string: "http://127.0.0.1:\(listener.port?.rawValue ?? 0)")!
    }

    func stop() {
        listener.cancel()
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(connection, into: Data())
    }

    private func receive(_ connection: NWConnection, into buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }
            var buffer = buffer
            if let data { buffer.append(data) }
            if buffer.range(of: Data("\r\n\r\n".utf8)) != nil || isComplete || error != nil {
                self.respond(connection, to: buffer)
            } else {
                self.receive(connection, into: buffer)
            }
        }
    }

    private func respond(_ connection: NWConnection, to request: Data) {
        let requestLine = String(decoding: request.prefix(4096), as: UTF8.self)
        let path = requestLine.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
        let route = path.split(separator: "?").first.map(String.init) ?? "/"
        let response = routes[route] ?? Response(status: 404, body: Data("not found".utf8))
        var head = "HTTP/1.1 \(response.status) X\r\nContent-Length: \(response.body.count)\r\nConnection: close\r\n"
        for (name, value) in response.headers {
            head += "\(name): \(value)\r\n"
        }
        connection.send(content: Data((head + "\r\n").utf8) + response.body, completion: .contentProcessed { _ in
            self.queue.asyncAfter(deadline: .now() + 2) { connection.cancel() }
            connection.receive(minimumIncompleteLength: 1, maximumLength: 1) { _, _, _, _ in
                connection.cancel()
            }
        })
    }
}
