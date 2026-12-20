import Foundation
import SQLite3
import Testing
@testable import ReadleDictionary

private let fixtureCSV = [
    "word,phonetic,definition,translation,pos,collins,oxford,tag,bnc,frq,exchange,detail,audio",
    #"go,gou,,"vi. 去, 走, 达到\nvt. 以...打赌, 对付, 忍受, 出(保释金)\nn. 去, 尝试, 进行",v:100,5,1,zk gk ielts,44,35,i:going/p:went/d:gone/3:goes,,"#,
    #"went,went,,go的过去式,,0,0,,0,0,0:go/1:p,,"#,
    #"be,bi:,,"v. 是, 表示, 在",,5,1,zk gk,2,2,p:was/3:is/d:been/i:being,,"#,
    #"was,wɒz,,be的过去式,,0,0,,0,0,,,"#,
    #"up,ʌp,,adv. 向上\nprep. 在...上面,,0,0,,0,0,d:upped/0:up/i:upping/3:up/1:3/p:upped/s:ups,,"#,
    #"children,,,child的复数,,0,0,,0,0,0:child/1:s,,"#,
    #"child,tʃaild,,"n. 孩子, 产物, 追随者\n[医] 儿童",n:100,5,1,zk gk ielts,114,115,s:children,,"#,
    #"give,giv,,"n. 弹性, 适应性\nvt. 给, 授予, 供给\nvi. 捐赠, 支持不住, 让步",,5,1,zk gk ielts,71,98,d:given/p:gave/i:giving/3:gives,,"#,
    #"give up,,,"放弃, 停止, 献出\n[法] 放弃, 停止",,0,0,,0,0,,,"#,
    #"look forward,,,期望,,0,0,,0,0,,,"#,
    #"look forward to,,,"期望, 盼望",,0,0,,0,0,,,"#,
    #"swallow,'swɒlәu,,"n. 燕子, 吞咽, 喉\nvt. 咽, 淹没, 吞没, 耗尽\nvi. 吞下, 咽下",,2,1,gk cet4 ky toefl ielts gre,3290,3535,p:swallowed/d:swallowed/i:swallowing/s:swallows/3:swallows,,"#,
    #"swallowed,,,"vt.& vi. 吞, 咽（swallow的过去式与过去分词形式）",,0,0,,25477,23367,0:swallow/1:dp/d:swallowed/p:swallowed,,"#,
    #"better,'betә,,a. 较好的\nadv. 比较好,,5,1,gk ielts,704,452,0:good/1:r/d:bettered/s:betters,,"#,
    #"good,gud,,"n. 善行, 好处, 利益\na. 好的, 优良的",,5,1,zk gk ielts,73,110,t:best/r:better,,"#,
    #"saw,sɔ:,,"n. 锯子\nvt. 锯, 锯开\nsee的过去式",v:25/n:75,1,0,cet4 cet6 ky,6947,7433,0:see/1:p/i:sawing/s:saws,,"#,
    #"see,si:,,"v. 看见, 看到, 明白",,5,1,zk gk cet4,131,88,p:saw/d:seen/3:sees/i:seeing,,"#,
    #"China,'tʃainә,,"n. 中国, 瓷器\na. 中国的",n:100,2,0,zk gk,1973,7946,,,"#,
    #"running,'rʌniŋ,,"n. 赛跑, 流出\na. 流动的, 跑着的",,4,1,gk,3269,3252,0:run/1:i,,"#,
    #"run,rʌn,,"vi. 跑, 奔跑\nvt. 管理\nn. 跑步",,5,1,zk gk cet4,400,300,p:ran/i:running/d:run/0:run/1:d/3:runs/s:runs,,"#,
    #"Monday,'mʌndi,,n. 星期一,,4,0,zk gk ielts,1679,0,s:mondays,,"#,
    #"on Monday,,,在星期一,,0,0,,0,0,,,"#,
    #"a lot of,,,许多的,,0,0,,0,0,,,"#,
    #"cat,kæt,,n. 猫,,5,1,zk gk,2000,1800,s:cats,,"#,
    #"doesn't,,,aux. 表示否定,,0,0,,0,0,,,"#,
    #"zzz,,,,,0,0,,0,40687,,,"#,
    #""say ""hi""",,,v. 说“你好”,,0,0,,0,0,,,"#,
].joined(separator: "\n") + "\n"

private let fixtureEntryCount = 26

private func makeTemporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("ReadleDictionaryTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func write(_ text: String, named name: String, in directory: URL) throws -> URL {
    let url = directory.appendingPathComponent(name)
    try text.write(to: url, atomically: true, encoding: .utf8)
    return url
}

private func makeStore(_ csv: String = fixtureCSV) throws -> ECDictStore {
    let directory = try makeTemporaryDirectory()
    let database = directory.appendingPathComponent("ecdict.db")
    try DictionaryInstaller.install(.csv(write(csv, named: "ecdict.csv", in: directory)), to: database)
    return try ECDictStore(url: database)
}

private func substring(_ text: String, _ range: Range<Int>) -> String {
    let start = text.utf16.index(text.utf16.startIndex, offsetBy: range.lowerBound)
    let end = text.utf16.index(text.utf16.startIndex, offsetBy: range.upperBound)
    return String(decoding: text.utf16[start..<end], as: UTF16.self)
}

private func index(of text: String, in tokens: [TaggedToken]) -> Int {
    tokens.firstIndex { $0.text == text }!
}

@Test func inflectedFormsResolveToTheBaseWordWithAPlainNote() throws {
    let store = try makeStore()

    let went = try #require(store.lookup(inflected: "went", partOfSpeech: .verb))
    #expect(went.surface == "went")
    #expect(went.entry.word == "go")
    #expect(went.inflection?.kind == .past)
    #expect(went.inflection?.note == "这是 go 的过去式")
    #expect(went.entry.ipa == "/gou/")
    #expect(went.entry.forms.map(\.word) == ["going", "went", "gone", "goes"])

    let children = try #require(store.lookup(inflected: "children", partOfSpeech: .noun))
    #expect(children.entry.word == "child")
    #expect(children.inflection?.note == "这是 child 的复数")

    #expect(store.lookup(inflected: "swallowed", partOfSpeech: .verb)?.inflection?.note == "这是 swallow 的过去式")
    #expect(store.lookup(inflected: "swallowed", partOfSpeech: .verb)?.inflection?.kind == .past)
    #expect(store.lookup(inflected: "WENT")?.entry.word == "go")
    #expect(store.lookup(inflected: "went").flatMap { $0.inflection?.note } == "这是 go 的过去式")

    let up = try #require(store.lookup(inflected: "up", partOfSpeech: .particle))
    #expect(up.entry.word == "up")
    #expect(up.inflection == nil)
    #expect(up.entry.lemma == nil)
    #expect(store.entry("run")?.lemma == nil)
}

@Test func theClickedWordsPartOfSpeechPicksBetweenReadings() throws {
    let store = try makeStore()

    let sawVerb = try #require(store.lookup(inflected: "saw", partOfSpeech: .verb))
    #expect(sawVerb.entry.word == "see")
    #expect(sawVerb.inflection?.note == "这是 see 的过去式")

    let sawNoun = try #require(store.lookup(inflected: "saw", partOfSpeech: .noun))
    #expect(sawNoun.entry.word == "saw")
    #expect(sawNoun.inflection == nil)
    #expect(sawNoun.entry.groups(matching: .noun).first?.label == "n")

    #expect(store.lookup(inflected: "running", partOfSpeech: .verb)?.entry.word == "run")
    let runningNoun = try #require(store.lookup(inflected: "running", partOfSpeech: .noun))
    #expect(runningNoun.entry.word == "running")
    #expect(runningNoun.entry.groups(matching: .noun).first?.label == "n")
    #expect(runningNoun.inflection == nil)

    let better = try #require(store.lookup(inflected: "better", partOfSpeech: .adjective))
    #expect(better.entry.word == "better")
    #expect(better.inflection?.note == "这是 good 的比较级")
    #expect(better.entry.summary == "较好的")

    let give = try #require(store.lookup(inflected: "give", partOfSpeech: .verb))
    #expect(give.entry.word == "give")
    #expect(give.inflection == nil)
    #expect(store.lookup(inflected: "gives") == nil)
}

@Test func theTaggerBaseFormFillsInFormsTheDictionaryLacks() throws {
    let store = try makeStore()
    let tagged = EnglishTagger().tag("Two cats sat here flibbertigibbet.")

    let cats = try #require(tagged.tokens.first { $0.text == "cats" })
    #expect(cats.lemma == "cat")
    #expect(cats.partOfSpeech == .noun)
    let cat = try #require(store.lookup(cats))
    #expect(cat.entry.word == "cat")
    #expect(cat.inflection?.note == "这是 cat 的复数")

    let unknown = try #require(tagged.tokens.first { $0.text == "flibbertigibbet" })
    #expect(store.lookup(unknown) == nil)
    #expect(store.phrase(at: tagged.tokens.firstIndex(of: unknown)!, in: tagged.tokens) == nil)

    let past = EnglishTagger().tag("He was here.")
    let was = try #require(past.tokens.first { $0.text == "was" })
    #expect(was.lemma == "be")
    let be = try #require(store.lookup(was))
    #expect(be.entry.word == "be")
    #expect(be.inflection?.note == "这是 be 的过去式")
    #expect(store.lookup(inflected: "was")?.entry.word == "was")
}

@Test func phraseMatchingPrefersTheLongestDictionaryPhrase() throws {
    let store = try makeStore()
    let tagger = EnglishTagger()

    let gaveUp = tagger.tag("He gave up smoking.")
    let phrase = try #require(store.phrase(at: index(of: "gave", in: gaveUp.tokens), in: gaveUp.tokens))
    #expect(phrase.phrase == "give up")
    #expect(phrase.tokenRange == 1..<3)
    #expect(phrase.isInflected)
    #expect(phrase.entry.summary == "放弃")
    #expect(phrase.length == 2)

    let looking = tagger.tag("We look forward to seeing you.")
    let longest = try #require(store.phrase(at: index(of: "look", in: looking.tokens), in: looking.tokens))
    #expect(longest.phrase == "look forward to")
    #expect(longest.length == 3)
    #expect(!longest.isInflected)

    let giving = tagger.tag("Please give me the book.")
    let giveIndex = index(of: "give", in: giving.tokens)
    #expect(store.phrase(at: giveIndex, in: giving.tokens) == nil)
    #expect(store.lookup(giving.tokens[giveIndex])?.entry.word == "give")

    let sentenceStart = tagger.tag("Give up now.")
    #expect(store.phrase(at: 0, in: sentenceStart.tokens)?.phrase == "give up")
    #expect(store.phrase(at: sentenceStart.tokens.count - 1, in: sentenceStart.tokens) == nil)
    #expect(store.phrase(at: sentenceStart.tokens.count - 2, in: sentenceStart.tokens) == nil)
    #expect(store.phrase(at: 99, in: sentenceStart.tokens) == nil)
    #expect(store.phrase(at: -1, in: sentenceStart.tokens) == nil)

    let acrossSentences = tagger.tag("He gave up. On Monday he ran.")
    #expect(store.phrase(at: index(of: "up", in: acrossSentences.tokens), in: acrossSentences.tokens) == nil)
    let onMonday = try #require(store.phrase(at: index(of: "On", in: acrossSentences.tokens), in: acrossSentences.tokens))
    #expect(onMonday.phrase == "on Monday")
    #expect(!onMonday.isInflected)

    let lotOf = tagger.tag("There are a lot of people.")
    #expect(store.phrase(at: index(of: "a", in: lotOf.tokens), in: lotOf.tokens)?.phrase == "a lot of")
}

@Test func senseParsingSplitsPartOfSpeechGroups() throws {
    let store = try makeStore()
    let swallow = try #require(store.entry("swallow"))

    #expect(swallow.groups.map(\.label) == ["n", "vt", "vi"])
    #expect(swallow.partsOfSpeech == [.noun, .verb])
    #expect(swallow.groups[0].senses == ["燕子", "吞咽", "喉"])
    #expect(swallow.groups[1].senses == ["咽", "淹没", "吞没", "耗尽"])
    #expect(swallow.groups[1].title == "vt.")
    #expect(swallow.groups[0].partOfSpeech == .noun)
    #expect(swallow.groups(matching: .verb).map(\.label) == ["vt", "vi", "n"])
    #expect(swallow.groups(matching: nil).map(\.label) == ["n", "vt", "vi"])
    #expect(swallow.summary == "燕子")

    let go = try #require(store.entry("go"))
    #expect(go.groups.map(\.label) == ["vi", "vt", "n"])
    #expect(go.groups[1].senses == ["以...打赌", "对付", "忍受", "出(保释金)"])

    let child = try #require(store.entry("child"))
    #expect(child.groups.count == 2)
    #expect(child.groups[1].domain == "医")
    #expect(child.groups[1].title == "[医]")
    #expect(child.groups[1].senses == ["儿童"])
    #expect(child.partsOfSpeech == [.noun])

    let swallowed = try #require(store.entry("swallowed"))
    #expect(swallowed.groups.first?.label == "vt.& vi")
    #expect(swallowed.groups.first?.partOfSpeech == .verb)
    #expect(swallowed.isInflection)

    let giveUp = try #require(store.entry("give up"))
    #expect(giveUp.groups.map(\.label) == ["", ""])
    #expect(giveUp.groups.map(\.domain) == [nil, "法"])
    #expect(giveUp.groups[0].senses == ["放弃", "停止", "献出"])
    #expect(giveUp.groups[0].partOfSpeech == nil)
    #expect(giveUp.groups[0].title == "")
    #expect(giveUp.partsOfSpeech == [])

    let saw = try #require(store.entry("saw"))
    #expect(saw.groups.map(\.label) == ["n", "vt", ""])
    #expect(saw.groups[2].senses == ["see的过去式"])
}

@Test func entriesCarryFrequencyExamLabelsAndForms() throws {
    let store = try makeStore()
    let swallow = try #require(store.entry("swallow"))

    #expect(swallow.bnc == 3290)
    #expect(swallow.frq == 3535)
    #expect(swallow.rank == 3290)
    #expect(swallow.tags == ["gk", "cet4", "ky", "toefl", "ielts", "gre"])
    #expect(swallow.examLabels == [.seniorHigh, .cet4, .postgraduate, .toefl, .ielts, .gre])
    #expect(swallow.examLabels.map(\.name) == ["高考", "四级", "考研", "托福", "雅思", "GRE"])
    #expect(swallow.collinsStar == 2)
    #expect(swallow.isOxfordCore)
    #expect(swallow.ipa == "/'swɒlәu/")
    #expect(swallow.forms.map(\.kind) == [.past, .pastParticiple, .presentParticiple, .plural, .thirdPerson])
    #expect(swallow.forms.first?.word == "swallowed")
    #expect(swallow.lemma == nil)

    let go = try #require(store.entry("go"))
    #expect(go.forms.map(\.word) == ["going", "went", "gone", "goes"])
    #expect(go.forms.map(\.kind.name) == ["现在分词", "过去式", "过去分词", "第三人称单数"])

    let monday = try #require(store.entry("Monday"))
    #expect(monday.bnc == 1679)
    #expect(monday.frq == nil)
    #expect(monday.rank == 1679)
    #expect(monday.collinsStar == 4)
    #expect(!monday.isOxfordCore)
    #expect(monday.tags == ["zk", "gk", "ielts"])
    #expect(monday.examLabels.map(\.name) == ["中考", "高考", "雅思"])

    let china = try #require(store.entry("china"))
    #expect(china.word == "China")
    #expect(store.entry("CHINA")?.word == "China")
    #expect(china.partsOfSpeech == [.noun, .adjective])
    #expect(china.rank == 1973)

    #expect(store.entry("zzz") == nil)
    #expect(store.entry("") == nil)
    #expect(store.entry(#"say "hi""#)?.summary == "说“你好”")
    #expect(store.entryCount == fixtureEntryCount)
}

@Test func sampledWordsStayInsideTheRankRangeAndThinEvenly() throws {
    let ranked = [
        #"dog,dɔg,,n. 狗,,0,0,,500,0,s:dogs,,"#,
        #"ice cream,,,冰淇淋,,0,0,,120,120,,,"#,
        #"e.g.,,,例如,,0,0,,90,90,,,"#,
        #"USA,,,美国,,0,0,,95,95,,,"#,
    ].joined(separator: "\n") + "\n"
    let store = try makeStore(fixtureCSV + ranked)

    let mixed = store.sampledWords(rankRange: 80...130, limit: 10)
    #expect(mixed.map(\.word) == ["see", "give", "good", "child"])
    #expect(mixed.map(\.frq) == [88, 98, 110, 115])
    #expect(mixed.first?.summary == "看见")

    let bncOnly = store.sampledWords(rankRange: 453...1_799, limit: 5)
    #expect(bncOnly.map(\.word) == ["dog"])
    #expect(bncOnly.first?.bnc == 500)
    #expect(bncOnly.first?.frq == nil)

    let thinned = store.sampledWords(rankRange: 1...2_000, limit: 4)
    #expect(thinned.map(\.word) == ["be", "give", "run", "cat"])
    #expect(store.sampledWords(rankRange: 1...2_000, limit: 4) == thinned)

    #expect(store.sampledWords(rankRange: 1...2_000, limit: 1).map(\.word) == ["good"])
    #expect(store.sampledWords(rankRange: 1...2_000, limit: 0).isEmpty)
    #expect(store.sampledWords(rankRange: 3...34, limit: 3).isEmpty)
}

@Test func taggerReturnsLemmaPartOfSpeechAndRange() throws {
    let text = "The children went home."
    let tagged = EnglishTagger().tag(text)

    #expect(tagged.text == text)
    #expect(tagged.tokens.map(\.text) == ["The", "children", "went", "home", "."])
    for token in tagged.tokens {
        #expect(substring(text, token.range) == token.text, "\(token.text) at \(token.range)")
    }
    let children = tagged.tokens[1]
    #expect(children.lemma == "child")
    #expect(children.partOfSpeech == .noun)
    #expect(children.isWord)
    let went = tagged.tokens[2]
    #expect(went.lemma == "go")
    #expect(went.partOfSpeech == .verb)
    #expect(tagged.tokens[0].lemma == "the")
    #expect(tagged.tokens[0].partOfSpeech == .determiner)
    #expect(tagged.tokens[4].partOfSpeech == .punctuation)
    #expect(!tagged.tokens[4].isWord)
    #expect(tagged.tokens.map(\.range.lowerBound) == tagged.tokens.map(\.range.lowerBound).sorted())

    #expect(tagged.sentences.count == 1)
    let sentence = tagged.sentences[0]
    #expect(sentence.text == "The children went home.")
    #expect(sentence.range == 0..<23)
    #expect(sentence.tokenRange == 0..<5)
    #expect(tagged.token(atUTF16Offset: 13)?.text == "went")
    #expect(tagged.token(atUTF16Offset: 13)?.lemma == "go")
    #expect(tagged.token(atUTF16Offset: 23) == nil)
    #expect(tagged.tokenIndex(atUTF16Offset: 3) == nil)
    #expect(tagged.sentenceIndex(atUTF16Offset: 13) == 0)
    #expect(tagged.sentenceIndex(atUTF16Offset: 23) == nil)
}

@Test func taggerSplitsSentencesAndMeasuresInUTF16() throws {
    let text = "  He gave up.\n\nShe smiled 🙂 again. "
    let tagged = EnglishTagger().tag(text)

    #expect(tagged.sentences.map(\.text) == ["He gave up.", "She smiled 🙂 again."])
    #expect(tagged.sentences.map(\.tokenRange) == [0..<4, 4..<9])
    #expect(tagged.tokens.map(\.text) == ["He", "gave", "up", ".", "She", "smiled", "🙂", "again", "."])
    for sentence in tagged.sentences {
        #expect(substring(text, sentence.range) == sentence.text)
    }
    for token in tagged.tokens {
        #expect(substring(text, token.range) == token.text, "\(token.text) at \(token.range)")
    }
    #expect(tagged.tokens[6].isWord == false)
    let again = try #require(tagged.tokens.first { $0.text == "again" })
    #expect(again.range.lowerBound == (text as NSString).range(of: "again").location)
    #expect(tagged.token(atUTF16Offset: (text as NSString).range(of: "smiled").location + 1)?.text == "smiled")
    #expect(tagged.sentenceIndex(atUTF16Offset: again.range.lowerBound) == 1)
    #expect(tagged.sentenceIndex(atUTF16Offset: 2) == 0)

    let empty = EnglishTagger().tag(" \n ")
    #expect(empty.tokens.isEmpty)
    #expect(empty.sentences.isEmpty)
    #expect(EnglishTagger().tag("").tokens.isEmpty)
}

@Test func taggerKeepsHyphenatedWordsWhole() throws {
    let text = "A well-known, two-year-old x-ray machine."
    let tagged = EnglishTagger().tag(text)
    #expect(tagged.tokens.map(\.text) == ["A", "well-known", ",", "two-year-old", "x-ray", "machine", "."])
    let compound = try #require(tagged.tokens.first { $0.text == "well-known" })
    #expect(compound.lemma == "well-known")
    #expect(compound.partOfSpeech == .other)
    #expect(substring(text, compound.range) == "well-known")
    #expect(compound.isWord)
}

@Test func taggerKeepsContractionsWholeAndPossessivesSplit() throws {
    let store = try makeStore()
    let text = "He doesn't like it. It's John\u{2019}s book."
    let tagged = EnglishTagger().tag(text)
    #expect(tagged.tokens.map(\.text) == ["He", "doesn't", "like", "it", ".", "It's", "John", "\u{2019}s", "book", "."])
    for token in tagged.tokens {
        #expect(substring(text, token.range) == token.text, "\(token.text) at \(token.range)")
    }
    let contraction = try #require(tagged.tokens.first { $0.text == "doesn't" })
    #expect(contraction.lemma == "doesn't")
    #expect(contraction.partOfSpeech == .verb)
    #expect(store.lookup(contraction)?.entry.summary == "表示否定")
    #expect(tagged.tokens[7].partOfSpeech == .particle)
}

@Test func installerBuildsASlimDatabaseFromAnOfficialOne() throws {
    let directory = try makeTemporaryDirectory()
    let source = directory.appendingPathComponent("stardict.db")
    var db: OpaquePointer?
    #expect(sqlite3_open(source.path, &db) == SQLITE_OK)
    defer { sqlite3_close_v2(db) }
    let statements = [
        "CREATE TABLE stardict (id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL UNIQUE, word VARCHAR(64) COLLATE NOCASE NOT NULL UNIQUE, sw VARCHAR(64), phonetic VARCHAR(64), definition TEXT, translation TEXT, pos VARCHAR(16), collins INTEGER, oxford INTEGER, tag VARCHAR(64), bnc INTEGER, frq INTEGER, exchange TEXT, detail TEXT, audio TEXT)",
        "INSERT INTO stardict (word, sw, phonetic, definition, translation, pos, collins, oxford, tag, bnc, frq, exchange, detail, audio) VALUES ('give up', 'giveup', '', NULL, '放弃, 停止', NULL, NULL, 0, NULL, 0, 0, NULL, NULL, NULL)",
        "INSERT INTO stardict VALUES (60000, 'go', 'go', 'gou', 'go', 'vi. 去, 走', 'v:100', '5', '1', 'zk gk', 44, 35, 'p:went', NULL, NULL)",
        "INSERT INTO stardict (id, word, sw, translation) VALUES (70000, 'zzz', 'zzz', '')",
        "INSERT INTO stardict (id, word, sw, phonetic, translation, collins, oxford, bnc, frq, exchange) VALUES (90001, 'went', 'went', 'went', 'go的过去式', 0, 0, 0, 0, '0:go/1:p')",
    ]
    for statement in statements {
        #expect(sqlite3_exec(db, statement, nil, nil, nil) == SQLITE_OK, Comment(rawValue: String(cString: sqlite3_errmsg(db))))
    }

    let destination = directory.appendingPathComponent("ecdict.db")
    try DictionaryInstaller.install(.database(source), to: destination)

    let store = try ECDictStore(url: destination)
    #expect(store.entryCount == 3)
    #expect(store.entry("give up")?.summary == "放弃")
    let go = try #require(store.entry("go"))
    #expect(go.collinsStar == 5)
    #expect(go.isOxfordCore)
    #expect(go.bnc == 44)
    #expect(go.examLabels == [.juniorHigh, .seniorHigh])
    #expect(store.lookup(inflected: "went", partOfSpeech: .verb)?.inflection?.note == "这是 go 的过去式")
    #expect(store.entry("zzz") == nil)

    var slim: OpaquePointer?
    #expect(sqlite3_open(destination.path, &slim) == SQLITE_OK)
    defer { sqlite3_close_v2(slim) }
    var statement: OpaquePointer?
    #expect(sqlite3_prepare_v2(slim, "SELECT group_concat(name, ',') FROM pragma_table_info('stardict')", -1, &statement, nil) == SQLITE_OK)
    #expect(sqlite3_step(statement) == SQLITE_ROW)
    #expect(String(cString: sqlite3_column_text(statement, 0)) == "word,phonetic,translation,tag,collins,oxford,bnc,frq,exchange")
    #expect(sqlite3_finalize(statement) == SQLITE_OK)
}

@Test func installerReplacesAnOlderDatabaseAndReportsProgress() throws {
    let directory = try makeTemporaryDirectory()
    let destination = directory.appendingPathComponent("ecdict.db")
    var progress: [Double] = []
    try DictionaryInstaller.install(.csv(write(fixtureCSV, named: "ecdict.csv", in: directory)), to: destination) { progress.append($0) }
    #expect(try ECDictStore(url: destination).entryCount == fixtureEntryCount)

    let smaller = "word,phonetic,definition,translation,pos,collins,oxford,tag,bnc,frq,exchange,detail,audio\ngo,gou,,vi. 去, ,0,0,,0,0,p:went,,,\n"
    try DictionaryInstaller.install(.csv(write(smaller, named: "small.csv", in: directory)), to: destination) { progress.append($0) }
    let store = try ECDictStore(url: destination)
    #expect(store.entryCount == 1)
    #expect(store.entry("give") == nil)
    #expect(store.lookup(inflected: "went") == nil)

    #expect(progress == [1, 1])
    let files = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
    #expect(files == ["ecdict.csv", "ecdict.db", "small.csv"], "\(files)")
}

@Test func installerKeepsTheLastRowForARepeatedHeadword() throws {
    let store = try makeStore("word,translation\nGO,第一个\ngo,第三个\n")
    let entry = try #require(store.entry("go"))
    #expect(entry.word == "go")
    #expect(entry.summary == "第三个")
    #expect(store.entryCount == 1)
}

@Test func installerRejectsFilesThatAreNotECDICTData() throws {
    let directory = try makeTemporaryDirectory()
    let destination = directory.appendingPathComponent("ecdict.db")
    let wrongColumns = try write("name,translation\na,b\n", named: "a.csv", in: directory)
    let headerOnly = try write("word,translation\n", named: "b.csv", in: directory)
    let notADatabase = try write("hello", named: "text.db", in: directory)
    let missing = directory.appendingPathComponent("missing.csv")

    #expect(throws: DictionaryError.notECDICT(wrongColumns.path)) {
        try DictionaryInstaller.install(.csv(wrongColumns), to: destination)
    }
    #expect(throws: DictionaryError.emptySource(headerOnly.path)) {
        try DictionaryInstaller.install(.csv(headerOnly), to: destination)
    }
    #expect(throws: DictionaryError.fileNotFound(missing.path)) {
        try DictionaryInstaller.install(.csv(missing), to: destination)
    }
    #expect(throws: DictionaryError.notECDICT(notADatabase.path)) {
        try DictionaryInstaller.install(.database(notADatabase), to: destination)
    }
    #expect(!FileManager.default.fileExists(atPath: destination.path))
    #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted() == ["a.csv", "b.csv", "text.db"])
}

@Test func storeReportsMissingAndInvalidDatabases() throws {
    let directory = try makeTemporaryDirectory()
    let missing = directory.appendingPathComponent("ecdict.db")
    #expect(throws: DictionaryError.fileNotFound(missing.path)) { try ECDictStore(url: missing) }

    let text = try write("not a database", named: "stardict.db", in: directory)
    #expect(throws: DictionaryError.notECDICT(text.path)) { try ECDictStore(url: text) }
    #expect(DictionaryError.notECDICT("x.db").errorDescription == "这个文件不是 ECDICT 词典数据：x.db")
    #expect(DictionaryError.fileNotFound("y.db").errorDescription == "找不到词典文件：y.db")

    #expect(ECDictStore.preferredURL.lastPathComponent == "ecdict.db")
    #expect(ECDictStore.preferredURL.deletingLastPathComponent().lastPathComponent == "Readle")
    #expect(ECDictStore.maximumPhraseLength == 8)
}
