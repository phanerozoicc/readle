import Foundation
import Testing
import ReadleSources

struct GradedContentCatalogTests {
    private static func words(_ text: String) -> [Substring] {
        text.split(whereSeparator: \.isWhitespace)
    }

    @Test func sixOriginalArticlesWithUniqueIDsAndEveryTopic() {
        let articles = GradedContentCatalog.articles

        #expect(articles.count == 6)
        #expect(Set(articles.map(\.id)).count == articles.count)
        #expect(Set(articles.map(\.tag)) == Set(GradedTopic.allCases))
        #expect(articles.allSatisfy { !$0.chineseTitle.isEmpty && $0.chineseTitle != $0.title })
        #expect(GradedContentCatalog.article(id: "yellow-leaves")?.title == "Why Leaves Turn Yellow")
        #expect(GradedContentCatalog.article(id: "missing") == nil)
    }

    @Test func plainVersionsRunFrom150To260WordsAndHarderVersionsDiffer() {
        for article in GradedContentCatalog.articles {
            let plain = Self.words(article.paragraphs.joined(separator: " ")).count
            let harder = Self.words(article.harderParagraphs.joined(separator: " ")).count
            #expect((150...260).contains(plain), "\(article.id) has \(plain) words")
            #expect(harder >= 150, "\(article.id) harder version has \(harder) words")
            #expect(article.harderParagraphs != article.paragraphs)
            #expect(article.document(at: .easier).contentHash != article.document(at: .harder).contentHash)
        }
    }

    @Test func batteryNoodleKeepsItsSourceAttribution() throws {
        let battery = try #require(GradedContentCatalog.article(id: "battery-noodle"))

        #expect(battery.title == "A Battery You Can Eat")
        #expect(battery.chineseTitle == "一根可以吃的电池")
        #expect(battery.tag == .science)
        #expect(
            battery.attribution
                == "来源：Science, 2026-12-17，Eating battery noodles for in-body power。https://www.science.org/doi/10.1126/science.aec8672"
        )
        #expect(battery.url == URL(string: "https://www.science.org/doi/10.1126/science.aec8672"))
        #expect(battery.published == ISO8601DateFormatter().date(from: "2026-12-17T00:00:00Z"))
        #expect(battery.paragraphs.first == "Scientists in Shanghai made a new kind of battery. It looks like a noodle, so they call it a \"B-noodle.\"")
        #expect(GradedContentCatalog.articles.filter { $0.attribution != nil }.map(\.id) == ["battery-noodle"])
    }

    @Test func documentsCarryTheArticleMetadata() throws {
        let sleep = try #require(GradedContentCatalog.article(id: "why-sleep"))

        let document = sleep.document(at: .easier)

        #expect(document.title == "Why Sleep Matters")
        #expect(document.paragraphs == sleep.paragraphs)
        #expect(document.html == nil)
        #expect(document.url == nil)
        #expect(document.contentHash == sleep.document(at: .easier).contentHash)
        #expect(GradedTopic.allCases.map(\.displayName) == ["科学", "自然", "旅行", "工作", "日常生活", "健康"])
    }
}
