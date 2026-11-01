import Foundation
import Testing

@testable import LegadoCore

/// 书架分组过滤 + 排序（BookshelfGroup / BookshelfSort）
struct BookshelfSorterTests {

    private func book(
        _ name: String, origin: String = "https://a",
        type: Int64 = 0, group: Int64 = 0,
        durTime: Int64 = 0, updateTime: Int64 = 0,
        author: String = "", order: Int64 = 0
    ) -> Book {
        var b = Book()
        b.name = name
        b.author = author
        b.origin = origin
        b.type = type
        b.group = group
        b.durChapterTime = durTime
        b.latestChapterTime = updateTime
        b.order = order
        return b
    }

    // MARK: - 分组位掩码

    @Test func groupBitShifts() {
        #expect(BookshelfGroup.groupBit(1) == 2)
        #expect(BookshelfGroup.groupBit(5) == 32)
        #expect(BookshelfGroup.groupBit(62) == 1 << 62)
    }

    @Test func filterBuiltinGroups() {
        let books = [
            book("网络书", origin: "https://a"),
            book("本地书", origin: "loc_book"),
            book("音频书", origin: "https://b", type: 1),
            book("视频书", origin: "https://c", type: 3),
        ]
        #expect(BookshelfGroup.filter(books, groupId: BookshelfGroup.idAll).count == 4)
        let local = BookshelfGroup.filter(books, groupId: BookshelfGroup.idLocal)
        #expect(local.count == 1)
        #expect(local[0].name == "本地书")
        let audio = BookshelfGroup.filter(books, groupId: BookshelfGroup.idAudio)
        #expect(audio.count == 1)
        #expect(audio[0].name == "音频书")
        #expect(BookshelfGroup.filter(books, groupId: BookshelfGroup.idVideo).count == 1)
    }

    @Test func filterCustomGroupByBit() {
        let bit1 = BookshelfGroup.groupBit(1)
        let bit3 = BookshelfGroup.groupBit(3)
        let books = [
            book("分组一", group: bit1),
            book("分组一三", group: bit1 | bit3),
            book("无分组", group: 0),
        ]
        let inGroup1 = BookshelfGroup.filter(books, groupId: 1)
        #expect(inGroup1.count == 2)
        #expect(inGroup1.map(\.name).sorted() == ["分组一", "分组一三"])
        #expect(BookshelfGroup.filter(books, groupId: 3).count == 1)
    }

    // MARK: - 排序

    @Test func sortByRecentRead() {
        let books = [
            book("旧读", durTime: 100),
            book("新读", durTime: 300),
            book("未读", durTime: 0),
        ]
        let sorted = BookshelfSort.recentRead.apply(books)
        #expect(sorted.map(\.name) == ["新读", "旧读", "未读"])
    }

    @Test func sortByRecentUpdate() {
        let books = [
            book("旧更", updateTime: 200),
            book("新更", updateTime: 500),
        ]
        #expect(BookshelfSort.recentUpdate.apply(books).map(\.name) == ["新更", "旧更"])
    }

    @Test func sortByName() {
        let books = [
            book("《乙》"),
            book("《甲》"),
            book("《丙》"),
        ]
        // 固定中文 locale：默认系统 locale 在 CI（en_US）下对汉字排序不同，测试不能依赖宿主语言
        let sorted = BookshelfSort.name.apply(books, locale: Locale(identifier: "zh_Hans_CN"))
        #expect(sorted.map(\.name) == ["《丙》", "《甲》", "《乙》"])
    }

    @Test func sortByCustomOrder() {
        let books = [
            book("第二", order: 2),
            book("第一", order: 1),
            book("零", order: 0),
        ]
        #expect(BookshelfSort.custom.apply(books).map(\.name) == ["零", "第一", "第二"])
    }

    @Test func sortByCombined() {
        let books = [
            book("读新更旧", durTime: 900, updateTime: 100),
            book("更旧读旧", durTime: 300, updateTime: 200),
            book("更最新", durTime: 50, updateTime: 800),
        ]
        let sorted = BookshelfSort.combined.apply(books)
        #expect(sorted.map(\.name) == ["读新更旧", "更最新", "更旧读旧"])
    }

    @Test func sortByAuthor() {
        let books = [
            book("书乙", author: "作者乙"),
            book("书甲", author: "作者甲"),
            book("无作者", author: ""),
        ]
        // 固定中文 locale：默认系统 locale 在 CI（en_US）下对汉字排序不同
        let sorted = BookshelfSort.author.apply(books, locale: Locale(identifier: "zh_Hans_CN"))
        // 无作者排最后（\u{FFFF} 垫底）
        #expect(sorted.last?.name == "无作者")
        #expect(sorted.prefix(2).map(\.name) == ["书甲", "书乙"])
    }
}
