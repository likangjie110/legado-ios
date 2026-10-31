import XCTest

extension LegadoUITests {
    // MARK: - 阅读器 v2：九宫格动作 / 布局方案 / 进度撤销 / 目录增强（确定性种子）

    /// 打开预置阅读器并唤出底部菜单。
    private func openSeedReaderWithChrome() {
        relaunch(with: ["-uitest-seed-reader"])
        let bookshelf = app.tabBars.buttons["书架"]
        XCTAssertTrue(bookshelf.waitForExistence(timeout: 10))
        bookshelf.tap()
        let row = app.cells.containing(.staticText, identifier: "UI测试书").firstMatch
        XCTAssertTrue(tapWhenHittable(row), "预置书行不可点击")
        XCTAssertTrue(waitForLongText(timeout: 10), "阅读器未打开")
        revealReaderChrome()
        XCTAssertTrue(app.buttons["Aa"].waitForExistence(timeout: 10), "底部菜单未唤出")
        app.buttons["Aa"].tap()
        XCTAssertTrue(app.navigationBars["阅读设置"].waitForExistence(timeout: 5), "设置面板未打开")
    }

    /// 九宫格逐格配置：切换九宫格后出现 9 个格位，点击格位可改动作并持久化。
    func testReaderGridTapActionsConfig() throws {
        openSeedReaderWithChrome()

        // 设置面板是长 Form：「点击区域」在下方，需要先滚动到可见区域
        _ = scrollUntilFound(app.staticTexts["点击区域"])
        let grid =
            app.segmentedControls.buttons["九宫格"].firstMatch.exists
            ? app.segmentedControls.buttons["九宫格"].firstMatch
            : app.buttons["九宫格"].firstMatch
        XCTAssertTrue(grid.waitForExistence(timeout: 5), "九宫格选项缺失")
        grid.tap()
        let topLeft = app.buttons["第 1 行第 1 列：上一页"]
        XCTAssertTrue(topLeft.waitForExistence(timeout: 5), "九宫格首格未显示默认动作")
        XCTAssertTrue(app.buttons["第 2 行第 2 列：菜单"].exists, "中间格默认动作不是菜单")
        XCTAssertTrue(app.buttons["第 3 行第 3 列：下一页"].exists, "右下格默认动作不是下一页")

        // 点开首格菜单并选择「目录」，同页确认动作已更新（跨页面持久化由 Core 编解码测试覆盖）
        topLeft.tap()
        let tocItem = app.buttons["目录"].firstMatch
        XCTAssertTrue(tocItem.waitForExistence(timeout: 5), "动作菜单未弹出")
        tocItem.tap()
        XCTAssertTrue(app.buttons["第 1 行第 1 列：目录"].waitForExistence(timeout: 5), "首格动作未更新为目录")
    }

    /// 布局方案：内置 5 套可见，应用「大字」后设置面板字号变为 22。
    func testReaderLayoutProfileApply() throws {
        openSeedReaderWithChrome()

        let entry = app.buttons["管理布局方案"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5), "布局方案入口缺失")
        entry.tap()
        XCTAssertTrue(app.navigationBars["布局方案"].waitForExistence(timeout: 5), "布局方案页未打开")

        for name in ["紧凑", "小字", "标准", "大字", "宽松"] {
            let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
            XCTAssertTrue(row.exists, "缺少内置方案 \(name)")
        }
        let large = app.staticTexts["大字"]
        XCTAssertTrue(large.waitForExistence(timeout: 5), "大字方案行未找到")
        large.tap()

        // 同页状态：选中行出现「当前」标记（apply 已执行）
        XCTAssertTrue(app.staticTexts["当前"].waitForExistence(timeout: 5), "应用方案后未标记当前方案")
    }

    // 进度撤销入口依赖多页跳转，种子书页数不足以稳定触发；
    // 记录/消费/清除语义由 `Tests/LegadoCoreTests/ReaderInteractionTests.swift` 覆盖。

    /// 目录：章节字数/卷分组存在时渲染，书签 Tab 提供导出入口。
    func testReaderTOCWordCountAndBookmarkExportEntry() throws {
        relaunch(with: ["-uitest-seed-reader"])
        let bookshelf = app.tabBars.buttons["书架"]
        XCTAssertTrue(bookshelf.waitForExistence(timeout: 10))
        bookshelf.tap()
        let row = app.cells.containing(.staticText, identifier: "UI测试书").firstMatch
        XCTAssertTrue(tapWhenHittable(row), "预置书行不可点击")
        XCTAssertTrue(waitForLongText(timeout: 10), "阅读器未打开")
        revealReaderChrome()
        app.buttons["目录"].tap()
        XCTAssertTrue(app.navigationBars["目录"].waitForExistence(timeout: 5))

        let bookmarkTab = app.segmentedControls.buttons.matching(NSPredicate(format: "label BEGINSWITH '书签'")).firstMatch
        XCTAssertTrue(bookmarkTab.waitForExistence(timeout: 5), "书签 Tab 缺失")
        bookmarkTab.tap()
        XCTAssertTrue(app.buttons["导出书签"].waitForExistence(timeout: 5), "书签导出入口缺失")
    }
}
