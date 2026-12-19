import ReadleLLM
import Testing

@Suite("WordMnemonicRequest") struct WordMnemonicRequestTests {
    private static func request(senses: [String] = ["v. 连接；联结", "n. 连接；联系"]) -> WordMnemonicRequest {
        WordMnemonicRequest(
            lemma: "connect",
            senses: senses,
            contextSentence: "The noodle connects to the device and gives it power for about one day."
        )
    }

    @Test func parsesARealisticAnswer() async throws {
        let output = try await answered(Self.request(), content: """
        {
          "senseInContext": "v. 连接；联结",
          "tip": "给手机插上充电线，就是在 connect：把两样东西连到一起。",
          "etymology": {"text": "来自拉丁语 conectere：con-（一起）+ nectere（绑）。", "isCertain": true},
          "roots": [{"part": "con-", "meaning": "一起"}, {"part": "nect", "meaning": " 绑、系 "}],
          "related": ["connection", "Connected", "connection"]
        }
        """)

        #expect(output.senseInContext == "v. 连接；联结")
        #expect(output.tip == "给手机插上充电线，就是在 connect：把两样东西连到一起。")
        #expect(output.etymology == .init(text: "来自拉丁语 conectere：con-（一起）+ nectere（绑）。", isCertain: true))
        #expect(output.roots == [.init(part: "con-", meaning: "一起"), .init(part: "nect", meaning: "绑、系")])
        #expect(output.related == ["connection", "Connected"])
    }

    @Test func sendsTheDictionarySensesToTheServer() async throws {
        try await withServer { server, port in
            server.respond { _ in .completion(#"{"senseInContext":"v. 连接；联结","tip":"x","etymology":null,"roots":[],"related":[]}"#) }

            _ = try await Self.request().run(client: stubClient(port: port))

            let content = try #require(server.recordedRequests.first?.userContent)
            #expect(content.contains("1. v. 连接；联结\n2. n. 连接；联系") == true)
            #expect(content.contains("<context>\nThe noodle connects to the device") == true)
        }
    }

    @Test(arguments: ["v. 接通电源", "连接", "v. 连接"])
    func rejectsASenseTheDictionaryDidNotGive(sense: String) async throws {
        let answer = #"{"senseInContext": "\#(sense)", "tip": "x", "etymology": null, "roots": [], "related": []}"#
        await #expect(throws: LLMError.rejectedByValidation("义项“\(sense)”不在词典给出的义项里")) {
            try await answered(Self.request(), content: answer)
        }
    }

    @Test func dropsAnUncertainEtymologyAndRootsThatDoNotSpellTheWord() throws {
        let output = try decode(MnemonicOutput.self, """
        {
          "senseInContext": "n. 连接；联系",
          "tip": "把两个点连成一条线。",
          "etymology": {"text": "也许和 net 有关。", "isCertain": false},
          "roots": [{"part": "con", "meaning": "一起"}, {"part": "ect", "meaning": "连接"}],
          "related": ["connect", " connect ", "link"]
        }
        """)

        let checked = try Self.request().validate(output)

        #expect(checked.etymology == nil)
        #expect(checked.roots == [])
        #expect(checked.related == ["link"])
    }

    @Test func dropsABlankEtymologyAndRejectsABlankTip() throws {
        let certain = try decode(MnemonicOutput.self, #"{"senseInContext": "v. 连接；联结", "tip": "画面", "etymology": {"text": " ", "isCertain": true}, "roots": [], "related": []}"#)
        #expect(try Self.request().validate(certain).etymology == nil)

        let blankTip = try decode(MnemonicOutput.self, #"{"senseInContext": "v. 连接；联结", "tip": " ", "etymology": null, "roots": [], "related": []}"#)
        #expect(throws: LLMError.rejectedByValidation("记忆技巧是空的")) {
            try Self.request().validate(blankTip)
        }
    }

    @Test func acceptsARootSplitThatSpellsTheLemmaWithHyphens() throws {
        let output = try decode(MnemonicOutput.self, #"{"senseInContext": "v. 连接；联结", "tip": "画面", "etymology": null, "roots": [{"part": "con-", "meaning": "一起"}, {"part": "nect", "meaning": "绑"}], "related": []}"#)
        #expect(try Self.request().validate(output).roots.count == 2)

        let single = try decode(MnemonicOutput.self, #"{"senseInContext": "v. 连接；联结", "tip": "画面", "etymology": null, "roots": [{"part": "connect", "meaning": "整个词"}], "related": []}"#)
        #expect(try Self.request().validate(single).roots == [])
    }
}
