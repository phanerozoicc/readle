import Foundation
import ReadleLLM
import Testing

@Suite("LLMClient", .timeLimit(.minutes(1))) struct LLMClientTests {
    private static let schema = LLMOutputSchema(name: "test_shape", structure: .object(["answer": .string]))
    private static let messages = [LLMMessage.system("规则"), .user("问题")]

    @Test func sendsAStrictJSONSchemaRequest() async throws {
        try await withServer { server, port in
            server.respond { _ in .completion(#"{"answer":"好"}"#) }

            let text = try await stubClient(port: port).complete(messages: Self.messages, jsonSchema: Self.schema, temperature: 0.2)

            #expect(text == #"{"answer":"好"}"#)
            let request = try #require(server.recordedRequests.first)
            #expect(request.method == "POST")
            #expect(request.path == "/v1/chat/completions")
            #expect(request.headers["authorization"] == "Bearer test-key")
            #expect(request.headers["content-type"] == "application/json")

            let body = try request.bodyJSON
            #expect(body["model"] as? String == "test-model")
            #expect(body["temperature"] as? Double == 0.2)
            #expect(body["messages"] as? [[String: String]] == [["role": "system", "content": "规则"], ["role": "user", "content": "问题"]])

            let format = try #require(body["response_format"] as? [String: Any])
            #expect(format["type"] as? String == "json_schema")
            let schema = try #require(format["json_schema"] as? [String: Any])
            #expect(schema["name"] as? String == "test_shape")
            #expect(schema["strict"] as? Bool == true)
            let structure = try #require(schema["schema"] as? [String: Any])
            #expect(structure["type"] as? String == "object")
            #expect(structure["required"] as? [String] == ["answer"])
            #expect(structure["additionalProperties"] as? Bool == false)
            let properties = try #require(structure["properties"] as? [String: [String: Any]])
            #expect(properties.count == 1)
            #expect(properties["answer"]?["type"] as? String == "string")
        }
    }

    @Test func sendsNoAuthorizationHeaderAndNoTemperatureWhenTheyAreAbsent() async throws {
        try await withServer { server, port in
            server.respond { _ in .completion("{}") }

            _ = try await stubClient(port: port, apiKey: "").complete(messages: Self.messages, jsonSchema: Self.schema)

            let request = try #require(server.recordedRequests.first)
            #expect(request.headers["authorization"] == nil)
            let body = try request.bodyJSON
            #expect(body["temperature"] == nil)
        }
    }

    @Test func retriesOnceInJSONObjectModeAfter400() async throws {
        try await withServer { server, port in
            server.respond { request in
                request.responseFormatType == "json_schema"
                    ? .failure(400, message: "response_format is not supported")
                    : .completion(#"{"answer":"好"}"#)
            }

            let text = try await stubClient(port: port).complete(messages: Self.messages, jsonSchema: Self.schema, temperature: 0.2)

            #expect(text == #"{"answer":"好"}"#)
            let requests = server.recordedRequests
            #expect(requests.map(\.responseFormatType) == ["json_schema", "json_object"])
            let retry = try requests[1].bodyJSON
            let format = try #require(retry["response_format"] as? [String: Any])
            #expect(format.count == 1)
            #expect(format["type"] as? String == "json_object")
            #expect(retry["temperature"] == nil)
        }
    }

    @Test func reportsTheServersMessageWhenTheRetryIsRejectedToo() async throws {
        try await withServer { server, port in
            server.respond { _ in .failure(400, message: "context length exceeded") }

            await #expect(throws: LLMError.serverStatus(code: 400, message: "context length exceeded")) {
                try await stubClient(port: port).complete(messages: Self.messages, jsonSchema: Self.schema)
            }
            #expect(server.recordedRequests.count == 2)
        }
    }

    @Test(arguments: [
        (StubServer.Response.failure(401, message: "bad key"), LLMError.unauthorized),
        (StubServer.Response.failure(403, message: "no access"), LLMError.unauthorized),
        (StubServer.Response.failure(429, message: "slow down"), LLMError.rateLimited),
        (StubServer.Response.failure(404, message: "model not found"), .serverStatus(code: 404, message: "model not found")),
        (StubServer.Response.plainText(503, "Service Unavailable"), .serverStatus(code: 503, message: "Service Unavailable")),
        (StubServer.Response.plainText(502, ""), .serverStatus(code: 502, message: "")),
    ])
    func mapsStatusWithoutRetrying(response: StubServer.Response, expected: LLMError) async throws {
        try await withServer { server, port in
            server.respond { _ in response }

            await #expect(throws: expected) {
                try await stubClient(port: port).complete(messages: Self.messages, jsonSchema: Self.schema)
            }
            #expect(server.recordedRequests.count == 1)
        }
    }

    @Test func reportsAnUnreachableServer() async throws {
        let server = try StubServer()
        let closedPort = try server.start()
        server.stop()

            await #expect(throws: LLMError.unreachable("连接被拒绝或中断")) {
                try await stubClient(port: closedPort).complete(messages: Self.messages, jsonSchema: Self.schema)
            }
    }

    @Test func reportsATimeoutAsUnreachable() async throws {
        try await withServer { server, port in
            server.respond { _ in nil }

            await #expect(throws: LLMError.unreachable("等待回复超时")) {
                try await stubClient(port: port, timeout: 0.3).complete(messages: Self.messages, jsonSchema: Self.schema)
            }
            #expect(server.recordedRequests.count == 1)
        }
    }

    @Test(arguments: [
        StubServer.Response.plainText(200, "not json"),
        .completion(""),
        .completion("", status: 204),
    ])
    func reportsAnAnswerWithoutTextAsInvalidJSON(response: StubServer.Response) async throws {
        try await withServer { server, port in
            server.respond { _ in response }

            await #expect(throws: LLMError.invalidJSON("服务器响应里没有回答文本")) {
                try await stubClient(port: port).complete(messages: Self.messages, jsonSchema: Self.schema)
            }
        }
    }

    @Test func reportsACallThatWasAlreadyCancelled() async throws {
        try await withServer { server, port in
            let call = Task {
                try? await Task.sleep(nanoseconds: 100_000_000)
                return try await stubClient(port: port).complete(messages: Self.messages, jsonSchema: Self.schema)
            }
            call.cancel()

            await #expect(throws: LLMError.cancelled) { try await call.value }
            #expect(server.recordedRequests.isEmpty)
        }
    }

    @Test func reportsCancellation() async throws {
        try await withServer { server, port in
            server.respond { _ in nil }

            let call = Task { try await stubClient(port: port).complete(messages: Self.messages, jsonSchema: Self.schema) }
            await server.waitForRequests(1)
            call.cancel()

            await #expect(throws: LLMError.cancelled) { try await call.value }
        }
    }
}
