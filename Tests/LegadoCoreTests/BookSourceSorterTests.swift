import Foundation
import Testing

@testable import LegadoCore

/// 书源列表排序（BookSourceSort）
struct BookSourceSorterTests {

    private func source(
        _ name: String, url: String, weight: Int64 = 0,
        update: Int64 = 0, enabled: Bool = true, respond: Int64 = 0,
        order: Int64 = 0
    ) -> BookSource {
        var s = BookSource()
        s.bookSourceName = name
        s.bookSourceUrl = url
        s.weight = weight
        s.lastUpdateTime = update
        s.enabled = enabled
        s.respondTime = respond
        s.customOrder = order
        return s
    }

    @Test func customOrderAscending() {
        let list = [
            source("C", url: "https://c", order: 2),
            source("A", url: "https://a", order: 0),
            source("B", url: "https://b", order: 1),
        ]
        #expect(BookSourceSort.customOrder.apply(list).map(\.bookSourceName) == ["A", "B", "C"])
    }

    @Test func nameSortLocaleAware() {
        let list = [
            source("《乙》", url: "https://2"),
            source("《甲》", url: "https://1"),
            source("《丙》", url: "https://3"),
        ]
        #expect(
            BookSourceSort.name.apply(list, locale: Locale(identifier: "zh_Hans_CN"))
                .map(\.bookSourceName) == ["《丙》", "《甲》", "《乙》"])
    }

    @Test func urlSort() {
        let list = [
            source("B", url: "https://b.example.com"),
            source("A", url: "https://a.example.com"),
        ]
        #expect(BookSourceSort.url.apply(list).map(\.bookSourceUrl) == ["https://a.example.com", "https://b.example.com"])
    }

    @Test func weightDescendingAndReversed() {
        let list = [
            source("轻", url: "https://1", weight: 10),
            source("重", url: "https://2", weight: 90),
            source("中", url: "https://3", weight: 50),
        ]
        // 默认降序在前（权重高者优先）
        #expect(BookSourceSort.weight.apply(list).map(\.bookSourceName) == ["重", "中", "轻"])
        #expect(BookSourceSort.weight.apply(list, ascending: false).map(\.bookSourceName) == ["轻", "中", "重"])
    }

    @Test func enabledFirst() {
        let list = [
            source("停用", url: "https://1", enabled: false),
            source("启用", url: "https://2", enabled: true),
        ]
        #expect(BookSourceSort.enabled.apply(list).map(\.bookSourceName) == ["启用", "停用"])
    }

    @Test func respondTimeDescending() {
        let list = [
            source("慢", url: "https://1", respond: 900),
            source("快", url: "https://2", respond: 100),
        ]
        #expect(BookSourceSort.respond.apply(list).map(\.bookSourceName) == ["快", "慢"])
    }
}
