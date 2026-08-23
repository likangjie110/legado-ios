import Foundation
import Testing
@testable import LegadoCore

@Suite("BookshelfTocRefresher")
struct BookshelfTocRefresherTests {

    @Test("本地书不可刷新")
    func localCannotRefresh() {
        var b = Book()
        b.bookUrl = "loc://a"
        b.origin = "loc_book"
        #expect(!BookshelfTocRefresher.canRefresh(b))
    }

    @Test("网络书可刷新")
    func networkCanRefresh() {
        var b = Book()
        b.bookUrl = "https://a.com/book/1"
        b.origin = "https://src.com"
        #expect(BookshelfTocRefresher.canRefresh(b))
    }

    @Test("空 origin loc 前缀拒绝")
    func locPrefix() {
        var b = Book()
        b.bookUrl = "https://x.com/1"
        b.origin = "loc_custom"
        #expect(!BookshelfTocRefresher.canRefresh(b))
    }
}
