import XCTest

extension LegadoUITests {
    // MARK: - 迁移功能（Phase 2）UI 测试

    /// 书源编辑器：滑动编辑 → 改名保存（种子书源，确定性）
    func testBookSourceEdit() throws {
        relaunch(with: ["-uitest-seed-sources"])
        openSourceManagement()
        let row = app.cells.containing(.staticText, identifier: "UI源A").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "UI源A 未显示")
        app.staticTexts["UI源A"].tap()  // 点击书名打开编辑器
        XCTAssertTrue(app.navigationBars["编辑书源"].waitForExistence(timeout: 5), "编辑器未打开")

        let nameField = app.textFields["书源名称"]
        XCTAssertTrue(nameField.exists)
        nameField.tap()
        nameField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 10))
        app.typeText("UI源A改")
        app.buttons["保存"].tap()
        dismissToast()
        XCTAssertTrue(app.staticTexts["UI源A改"].waitForExistence(timeout: 5), "改名未生效")
    }

    /// 书源编辑器：菜单添加书源 → 填表保存（确定性）
    func testBookSourceAdd() throws {
        relaunch(with: ["-uitest-seed-sources"])
        openSourceManagement()
        openMenuAndTap("添加书源")
        XCTAssertTrue(app.navigationBars["添加书源"].waitForExistence(timeout: 5), "编辑器未打开")
        app.textFields["书源名称"].tap()
        app.typeText("新书源")
        app.textFields["书源地址"].tap()
        app.typeText("https://uitest-new.com/c.json")
        app.buttons["保存"].tap()
        dismissToast()
        XCTAssertTrue(app.staticTexts["新书源"].waitForExistence(timeout: 5), "新书源未出现在列表")
    }

    /// TXT 目录规则：添加规则（确定性）
    func testTxtTocRulesCRUD() throws {
        relaunch(with: ["-uitest-seed-misc"])
        openSettingsEntry("TXT 目录规则")
        XCTAssertTrue(app.navigationBars["TXT 目录规则"].waitForExistence(timeout: 5))
        app.buttons["添加"].tap()
        XCTAssertTrue(app.navigationBars["添加规则"].waitForExistence(timeout: 5), "编辑表单未打开")
        app.textFields["规则名称"].tap()
        app.typeText("规则A")
        app.textFields["正则表达式"].tap()
        app.typeText("第\\d+章")
        app.buttons["保存"].tap()
        XCTAssertTrue(app.staticTexts["规则A"].waitForExistence(timeout: 5), "新规则未出现")
    }

    /// 词典规则：添加规则（确定性）
    func testDictRulesCRUD() throws {
        relaunch(with: ["-uitest-seed-misc"])
        openSettingsEntry("词典规则")
        XCTAssertTrue(app.navigationBars["词典规则"].waitForExistence(timeout: 5))
        app.buttons["添加"].tap()
        XCTAssertTrue(app.navigationBars["添加规则"].waitForExistence(timeout: 5), "编辑表单未打开")
        app.textFields["规则名称"].tap()
        app.typeText("词典A")
        app.textFields["查询 URL 规则"].tap()
        app.typeText("https://dict.com/{{key}}")
        app.buttons["保存"].tap()
        XCTAssertTrue(app.staticTexts["词典A"].waitForExistence(timeout: 5), "新规则未出现")
    }

    /// 关于页（确定性）
    func testAboutPage() throws {
        openSettingsEntry("关于 Legado")
        XCTAssertTrue(app.navigationBars["关于"].waitForExistence(timeout: 5), "关于页未打开")
        XCTAssertTrue(app.staticTexts["Legado for iOS"].exists, "标题未显示")
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '版本'")).firstMatch.exists,
            "版本号未显示")
    }

    /// 检查更新：点「检查更新」→ 出现 toast/版本弹窗，不崩溃即通过。
    /// 无网/无新版 → 失败或已最新 toast；有新版 → 弹「发现新版本」Alert（点忽略关闭）。
    func testAboutCheckUpdate() throws {
        openSettingsEntry("关于 Legado")
        XCTAssertTrue(app.navigationBars["关于"].waitForExistence(timeout: 5), "关于页未打开")
        let updateButton = app.buttons["检查更新"].firstMatch
        XCTAssertTrue(updateButton.waitForExistence(timeout: 5), "「检查更新」按钮未出现")
        updateButton.tap()

        let toast = app.staticTexts["toastMessage"]
        let updateAlert = app.buttons["去更新"].firstMatch
        // HttpClient 默认超时 30s（无网/失败 toast 最迟 ~30s 才出现），等待窗口需 ≥35s 才能捕获，避免 flake
        let appeared = toast.waitForExistence(timeout: 35) || updateAlert.waitForExistence(timeout: 35)
        XCTAssertTrue(appeared, "点击「检查更新」后既未出现 toast 也未出现版本弹窗")
        if updateAlert.exists {
            app.buttons["忽略"].tap()
        }
    }

}
