import XCTest

extension LegadoUITests {
    // MARK: - 迁移功能（Phase 1）UI 测试

    /// 我的页：新增功能入口齐全（滚动查找，List 懒加载）
    func testSettingsNewEntries() throws {
        let myTab = app.tabBars.buttons["我的"]
        XCTAssertTrue(myTab.waitForExistence(timeout: 10))
        myTab.tap()
        for entry in ["RSS 订阅", "RSS 收藏", "替换规则", "全部书签", "缓存管理", "阅读记录", "音频播放"] {
            XCTAssertTrue(scrollUntilFound(app.staticTexts[entry].firstMatch), "缺少入口「\(entry)」")
        }
    }

    /// RSS：源列表 → 文章列表 → 文章阅读（种子数据，确定性）
    func testRSSSourcesAndArticles() throws {
        relaunch(with: ["-uitest-seed-rss"])
        openSettingsEntry("RSS 订阅")
        XCTAssertTrue(app.navigationBars["RSS 订阅"].waitForExistence(timeout: 5))

        let sourceRow = app.staticTexts["UI测试RSS源"]
        XCTAssertTrue(sourceRow.waitForExistence(timeout: 5), "RSS 源未显示")
        sourceRow.tap()
        XCTAssertTrue(app.navigationBars["UI测试RSS源"].waitForExistence(timeout: 5), "文章列表未打开")

        let article = app.staticTexts["RSS测试文章一"]
        XCTAssertTrue(article.waitForExistence(timeout: 5), "文章一未显示")
        article.tap()
        // 文章阅读：正文（WKWebView 渲染）+ 收藏按钮
        XCTAssertTrue(app.buttons["收藏"].waitForExistence(timeout: 5), "收藏按钮缺失")
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 10), "文章正文 WebView 未显示")
        app.buttons["收藏"].tap()
        XCTAssertTrue(app.buttons["取消收藏"].waitForExistence(timeout: 5), "收藏后状态未变化")
    }

    /// RSS 收藏列表（种子数据，确定性）
    func testRSSFavorites() throws {
        relaunch(with: ["-uitest-seed-rss"])
        openSettingsEntry("RSS 收藏")
        XCTAssertTrue(app.navigationBars["RSS 收藏"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["RSS测试文章二"].waitForExistence(timeout: 5), "收藏列表为空")
    }

    /// 4.5 RSS 正文过滤设置：入口 → 白名单/黑名单输入区（结构，确定性）
    func testRssUrlFilterSettings() throws {
        relaunch(with: ["-uitest-seed-rss"])
        openSettingsEntry("RSS 订阅")
        XCTAssertTrue(app.navigationBars["RSS 订阅"].waitForExistence(timeout: 5))
        app.buttons["添加"].tap()
        app.buttons["正文过滤设置"].tap()
        XCTAssertTrue(app.navigationBars["RSS 正文过滤"].waitForExistence(timeout: 5), "正文过滤设置页未打开")
        XCTAssertTrue(app.staticTexts["白名单"].exists, "白名单输入区缺失")
        XCTAssertTrue(app.staticTexts["黑名单"].exists, "黑名单输入区缺失")
    }

    /// 替换规则：列表显示 + 添加新规则（种子 + 本地表单，确定性）
    func testReplaceRulesCRUD() throws {
        relaunch(with: ["-uitest-seed-misc"])
        openSettingsEntry("替换规则")
        XCTAssertTrue(app.navigationBars["替换规则"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["UI测试规则"].waitForExistence(timeout: 5), "种子规则未显示")

        // 添加新规则
        app.buttons["添加"].tap()
        XCTAssertTrue(app.navigationBars["添加规则"].waitForExistence(timeout: 5), "编辑表单未打开")
        let nameField = app.textFields["规则名称"]
        XCTAssertTrue(nameField.exists)
        nameField.tap()
        app.typeText("新规则")
        app.textFields["匹配模式"].tap()
        app.typeText("模式X")
        app.textFields["替换为"].tap()
        app.typeText("替换X")
        // 4.4 增强：作用范围/排除范围/超时字段应存在于编辑表单
        XCTAssertTrue(app.textFields["作用范围"].waitForExistence(timeout: 3), "作用范围输入缺失")
        XCTAssertTrue(app.textFields["排除范围"].waitForExistence(timeout: 3), "排除范围输入缺失")
        XCTAssertTrue(app.textFields["超时（毫秒）"].waitForExistence(timeout: 3), "超时输入缺失")
        app.buttons["保存"].tap()
        XCTAssertTrue(app.staticTexts["新规则"].waitForExistence(timeout: 5), "新规则未出现在列表")
    }

    /// 全部书签：列表显示 + 滑动删除（种子数据，确定性）
    func testBookmarksListAndDelete() throws {
        relaunch(with: ["-uitest-seed-misc"])
        openSettingsEntry("全部书签")
        XCTAssertTrue(app.navigationBars["全部书签"].waitForExistence(timeout: 5))
        let row = app.cells.containing(.staticText, identifier: "UI测试书").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "书签未显示")
        row.swipeLeft()
        let deleteButton = app.buttons["删除"].exists ? app.buttons["删除"] : app.buttons["Delete"]
        XCTAssertTrue(deleteButton.waitForExistence(timeout: 5))
        deleteButton.tap()
        XCTAssertFalse(row.waitForExistence(timeout: 5), "删除后书签仍存在")
    }

    /// 缓存管理：清除过期缓存 + 查看 Cookie（种子数据，确定性）
    func testCacheSettings() throws {
        relaunch(with: ["-uitest-seed-misc"])
        openSettingsEntry("缓存管理")
        XCTAssertTrue(app.navigationBars["缓存管理"].waitForExistence(timeout: 5))
        app.buttons["清除过期缓存"].tap()
        let message = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '已清除'")).firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 5), "清除提示未显示")
        app.buttons["查看 Cookie"].tap()
        XCTAssertTrue(app.staticTexts["https://uitest-cookie.com"].waitForExistence(timeout: 5), "Cookie 未显示")
    }

    /// 导出单本（自定义章节范围）：选书 → 导出 → 成功提示（种子书 2 章，确定性）
    func testRangeExport() throws {
        relaunch(with: ["-uitest-seed-reader"])
        openSettingsEntry("缓存管理")
        XCTAssertTrue(app.navigationBars["缓存管理"].waitForExistence(timeout: 5), "缓存管理未打开")
        app.buttons["导出单本（自定义章节范围）"].tap()
        XCTAssertTrue(app.navigationBars["导出章节范围"].waitForExistence(timeout: 5), "导出 sheet 未打开")
        // 自动选中唯一书（UI测试书，2 章，起 0 末 1）
        app.buttons["导出"].tap()
        let message = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '已导出 2 章'")).firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 10), "未显示导出成功提示")
    }

    /// 阅读记录（种子数据，确定性）
    func testReadRecord() throws {
        relaunch(with: ["-uitest-seed-misc"])
        openSettingsEntry("阅读记录")
        XCTAssertTrue(app.navigationBars["阅读记录"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["UI测试书"].waitForExistence(timeout: 5), "阅读记录未显示")
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS '30 分钟'")).firstMatch.exists,
            "阅读时长未显示")
    }

    /// 搜索历史：种子关键词展示（确定性，不触发网络搜索）
    func testSearchHistory() throws {
        relaunch(with: ["-uitest-seed-misc"])
        let tab = app.tabBars.buttons["搜索"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        tab.tap()
        XCTAssertTrue(app.staticTexts["搜索历史"].waitForExistence(timeout: 5), "搜索历史区未显示")
        XCTAssertTrue(app.staticTexts["完美世界"].exists, "历史关键词未显示")
    }

    /// 音频播放页（确定性：标题 + 音频列表）
    func testAudioPlayer() throws {
        openSettingsEntry("音频播放")
        XCTAssertTrue(app.navigationBars["音频播放"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["演示音频书"].waitForExistence(timeout: 5), "音频书标题未显示")
        XCTAssertTrue(app.staticTexts["1.mp3"].exists, "音频列表未显示")
        XCTAssertTrue(app.buttons["播放倍速"].waitForExistence(timeout: 5), "倍速控件缺失")
    }
    /// 书籍详情页：搜索结果 → 详情（简介/加入书架/开始阅读）（真实网络）
    func testBookDetailPage() throws {
        openSourceManagement()
        openMenuAndTap("网络导入")
        XCTAssertTrue(importViaNetworkMirrors(), "所有 CDN 镜像导入失败（网络限制）")

        let searchTab = app.tabBars.buttons["搜索"]
        XCTAssertTrue(searchTab.waitForExistence(timeout: 5))
        searchTab.tap()
        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 5))
        searchField.tap()
        searchField.typeText("完美世界\n")

        // 点第一条结果进入详情页
        let row = app.cells.containing(.staticText, identifier: "完美世界").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 90), "搜索无结果（网络限制）")
        row.tap()
        XCTAssertTrue(app.buttons["加入书架"].waitForExistence(timeout: 10), "详情页未打开")
        XCTAssertTrue(app.buttons["开始阅读"].exists, "开始阅读按钮缺失")
        XCTAssertTrue(app.staticTexts["简介"].exists, "简介区缺失")

        // 点击"开始阅读"应导航到阅读器（详情页元素消失；阅读器呈现正文或错误态任一）
        app.buttons["开始阅读"].firstMatch.tap()
        XCTAssertTrue(
            app.buttons["加入书架"].waitForNonExistence(timeout: 10),
            "点击开始阅读未发生导航（详情页仍在）")
        // 顶部工具栏默认隐藏，用正文出现 / 重试 / 重新加载任一状态确认阅读器就绪
        let readerReady =
            waitForLongText(timeout: 15)
            || app.buttons["重试"].exists
            || app.buttons["重新加载"].exists
        XCTAssertTrue(readerReady, "导航后阅读器未呈现任何状态（疑似白屏）")
    }

}
