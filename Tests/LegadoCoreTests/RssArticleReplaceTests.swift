import Testing
import Foundation
@testable import LegadoCore

/// RSS 文章按分类事务替换（P1）：旧请求按固定分类写入，删除+保存同事务。
struct RssArticleReplaceTests {
    private func makeRepo() throws -> (AppDatabase, RssRepository) {
        let app = try AppDatabase.inMemory()
        return (app, RssRepository(db: app.dbQueue))
    }

    private func article(_ link: String, sort: String) -> RssArticle {
        var a = RssArticle()
        a.origin = "https://rss.example.com"
        a.sort = sort
        a.link = link
        a.title = link
        return a
    }

    @Test func replaceArticlesOnlyTouchesGivenCategory() throws {
        let (_, repo) = try makeRepo()
        try repo.saveArticle(article("old-news", sort: "news"))
        try repo.saveArticle(article("keep-other", sort: "tech"))

        try repo.replaceArticles(
            origin: "https://rss.example.com", sort: "news",
            articles: [article("new-1", sort: "news"), article("new-2", sort: "news")]
        )

        let news = try repo.allArticles(origin: "https://rss.example.com", sort: "news")
        #expect(Set(news.map(\.link)) == ["new-1", "new-2"])
        let tech = try repo.allArticles(origin: "https://rss.example.com", sort: "tech")
        #expect(tech.map(\.link) == ["keep-other"], "其他分类不得被删除")
    }

    @Test func replaceArticlesWithEmptyListClearsCategory() throws {
        let (_, repo) = try makeRepo()
        try repo.saveArticle(article("old", sort: "news"))

        try repo.replaceArticles(origin: "https://rss.example.com", sort: "news", articles: [])

        #expect(try repo.allArticles(origin: "https://rss.example.com", sort: "news").isEmpty)
    }
}
