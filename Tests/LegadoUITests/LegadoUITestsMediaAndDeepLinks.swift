import XCTest

extension LegadoUITests {
    // MARK: - 媒体内容源接线 + 深链 UI 测试

    /// 媒体分发：音频书 → 播放器界面（章节列表 + 播放控制）（种子，确定性）
    func testMediaAudioDispatch() throws {
        relaunch(with: ["-uitest-seed-media"])
        let bookshelf = app.tabBars.buttons["书架"]
        XCTAssertTrue(bookshelf.waitForExistence(timeout: 10))
        bookshelf.tap()
        let row = app.cells.containing(.staticText, identifier: "UI音频书").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "音频书未显示")
        XCTAssertTrue(tapWhenHittable(row), "音频书行不可点击")
        XCTAssertTrue(app.navigationBars["UI音频书"].waitForExistence(timeout: 10), "音频播放页未打开")
        XCTAssertTrue(app.staticTexts["1.mp3"].waitForExistence(timeout: 5), "音频章节列表未显示")
        XCTAssertTrue(
            app.buttons["play.circle.fill"].exists || app.buttons["pause.circle.fill"].exists,
            "播放控制缺失")
        XCTAssertTrue(app.buttons["播放倍速"].waitForExistence(timeout: 5), "倍速控件缺失")
    }

    /// 媒体分发：漫画书 → 漫画界面（种子，确定性）
    func testMediaMangaDispatch() throws {
        relaunch(with: ["-uitest-seed-media"])
        let bookshelf = app.tabBars.buttons["书架"]
        XCTAssertTrue(bookshelf.waitForExistence(timeout: 10))
        bookshelf.tap()
        let row = app.cells.containing(.staticText, identifier: "UI漫画书").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "漫画书未显示")
        XCTAssertTrue(tapWhenHittable(row), "漫画书行不可点击")
        XCTAssertTrue(app.navigationBars["UI漫画书"].waitForExistence(timeout: 10), "漫画页未打开")
    }

    /// 媒体分发：视频书 → 视频界面（种子，确定性）
    func testMediaVideoDispatch() throws {
        relaunch(with: ["-uitest-seed-media"])
        let bookshelf = app.tabBars.buttons["书架"]
        XCTAssertTrue(bookshelf.waitForExistence(timeout: 10))
        bookshelf.tap()
        let row = app.cells.containing(.staticText, identifier: "UI视频书").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "视频书未显示")
        XCTAssertTrue(tapWhenHittable(row), "视频书行不可点击")
        XCTAssertTrue(app.navigationBars["UI视频书"].waitForExistence(timeout: 10), "视频页未打开")
    }

    /// 深链：legado://open 外部链接 → 确认对话框 → 取消（启动参数模拟，确定性）
    func testDeepLinkConfirmDialog() throws {
        app.terminate()
        app.launchArguments = [
            "-uitest-reset", "-uitest-no-welcome", "-AppleLanguages", "(zh-Hans)",
            "-uitest-deeplink", "legado://open?url=https://example.com",
        ]
        app.launch()
        XCTAssertTrue(app.staticTexts["打开外部链接？"].waitForExistence(timeout: 10), "确认对话框未出现")
        let cancel = app.buttons["取消"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5), "取消按钮未找到")
        cancel.tap()
        XCTAssertFalse(app.staticTexts["打开外部链接？"].exists, "关闭后对话框未消失")
    }
}
