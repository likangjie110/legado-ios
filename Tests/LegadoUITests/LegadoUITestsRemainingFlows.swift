import XCTest

extension LegadoUITests {
    // MARK: - 未覆盖功能（剩余 Activity）UI 测试

    /// 数据库不可写时展示重试提示，重试失败后仍可正常启动。
    func testDatabaseFailureShowsRetryWithoutWritableShelf() throws {
        relaunch(with: ["-uitest-database-failure"])
        let failure = app.staticTexts["无法打开阅读数据"]
        XCTAssertTrue(failure.waitForExistence(timeout: 10))
        XCTAssertFalse(app.tabBars.buttons["书架"].exists)
        app.buttons["重试"].tap()
        XCTAssertTrue(failure.waitForExistence(timeout: 5))
        XCTAssertFalse(app.tabBars.buttons["书架"].exists)
        app.terminate()
        app.launchArguments = ["-uitest-no-welcome", "-AppleLanguages", "(zh-Hans)"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["书架"].waitForExistence(timeout: 10))
    }

    /// RSS 源编辑：菜单添加 → 表单保存 → 列表出现（种子，确定性）
    func testRSSAddSource() throws {
        relaunch(with: ["-uitest-seed-rss"])
        openSettingsEntry("RSS 订阅")
        XCTAssertTrue(app.navigationBars["RSS 订阅"].waitForExistence(timeout: 5))
        let addMenu = app.buttons["添加"]
        XCTAssertTrue(addMenu.waitForExistence(timeout: 5))
        addMenu.tap()
        let addItem =
            app.buttons["添加 RSS 源"].firstMatch.exists
            ? app.buttons["添加 RSS 源"] : app.menuItems["添加 RSS 源"]
        XCTAssertTrue(addItem.waitForExistence(timeout: 3), "添加 RSS 源菜单项缺失")
        addItem.tap()
        XCTAssertTrue(app.navigationBars["添加 RSS 源"].waitForExistence(timeout: 5), "编辑器未打开")
        app.textFields["源名称"].tap()
        app.typeText("新RSS源")
        app.textFields["源地址"].tap()
        app.typeText("https://uitest-new.com/feed.xml")
        app.buttons["保存"].tap()
        XCTAssertTrue(app.staticTexts["新RSS源"].waitForExistence(timeout: 5), "新 RSS 源未出现在列表")
    }

    /// 书架管理：多选删除（种子本地书，确定性）
    func testBookshelfManage() throws {
        relaunch(with: ["-uitest-seed-reader"])
        let bookshelf = app.tabBars.buttons["书架"]
        XCTAssertTrue(bookshelf.waitForExistence(timeout: 10))
        bookshelf.tap()
        let menu = app.buttons["导入"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "书架菜单缺失")
        menu.tap()
        let manageItem =
            app.buttons["书架管理"].firstMatch.exists
            ? app.buttons["书架管理"]
            : app.menuItems["书架管理"]
        XCTAssertTrue(manageItem.waitForExistence(timeout: 3))
        manageItem.tap()
        XCTAssertTrue(app.navigationBars["书架管理"].waitForExistence(timeout: 5), "书架管理未打开")
        XCTAssertTrue(app.staticTexts["UI测试书"].waitForExistence(timeout: 5), "书籍未显示")

        app.buttons["选择"].tap()
        app.staticTexts["UI测试书"].tap()
        let deleteButton = app.buttons.matching(NSPredicate(format: "label BEGINSWITH '删除所选'")).firstMatch
        XCTAssertTrue(deleteButton.waitForExistence(timeout: 5), "删除所选按钮缺失")
        deleteButton.tap()
        // P1-7：删除前二次确认对话框
        let confirm = app.buttons.matching(NSPredicate(format: "label == '删除'")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "删除确认对话框未出现")
        confirm.tap()
        // 等待 action sheet 关闭动画 + 列表刷新（而非立即断言）
        XCTAssertTrue(app.staticTexts["UI测试书"].waitForNonExistence(timeout: 5), "删除后书籍仍存在")
    }

    /// 远程导入：表单结构（URL 输入 + 导入按钮禁用态；抓取逻辑由单测覆盖）
    func testRemoteImportStructure() throws {
        let bookshelf = app.tabBars.buttons["书架"]
        XCTAssertTrue(bookshelf.waitForExistence(timeout: 10))
        bookshelf.tap()
        let menu = app.buttons["导入"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        let item =
            app.buttons["远程导入"].firstMatch.exists
            ? app.buttons["远程导入"]
            : app.menuItems["远程导入"]
        XCTAssertTrue(item.waitForExistence(timeout: 3))
        item.tap()
        XCTAssertTrue(app.navigationBars["远程导入"].waitForExistence(timeout: 5), "远程导入未打开")
        XCTAssertTrue(app.textFields["https://…/book.txt 或 .epub"].exists, "URL 输入框缺失")
        let importButton = app.buttons["导入书籍"]
        XCTAssertTrue(importButton.exists)
        XCTAssertFalse(importButton.isEnabled, "URL 为空时导入按钮应禁用")
    }

    /// 规则订阅：添加表单结构（类型选择 + 字段；拉取逻辑由单测覆盖）
    func testRuleSubsStructure() throws {
        openSettingsEntry("规则订阅")
        XCTAssertTrue(app.navigationBars["规则订阅"].waitForExistence(timeout: 5))
        app.buttons["添加"].tap()
        XCTAssertTrue(app.navigationBars["添加订阅"].waitForExistence(timeout: 5), "添加表单未打开")
        XCTAssertTrue(app.textFields["订阅名称"].exists, "名称字段缺失")
        XCTAssertTrue(app.textFields["规则地址（https://…）"].exists, "地址字段缺失")
        XCTAssertTrue(app.buttons["拉取并应用"].exists, "应用按钮缺失")
        app.buttons["取消"].tap()
    }

    /// 代码编辑：书源 JS 编辑保存（种子书源，确定性）
    func testCodeEdit() throws {
        relaunch(with: ["-uitest-seed-sources"])
        openSourceManagement()
        openMenuAndTap("代码编辑")
        XCTAssertTrue(app.navigationBars["代码编辑"].waitForExistence(timeout: 5), "代码编辑器未打开")
        let jsEditor = app.textViews.firstMatch
        XCTAssertTrue(jsEditor.waitForExistence(timeout: 5), "JS 编辑器缺失")
        jsEditor.tap()
        app.typeText("var test = 1;")
        app.buttons["保存"].tap()
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '已保存'")).firstMatch
                .waitForExistence(timeout: 5), "保存提示未显示")
    }
}
