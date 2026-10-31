import XCTest

extension LegadoUITests {
    // MARK: - 迁移功能（Phase 3）UI 测试

    /// 全文搜索：种子本地书缓存内容 → 关键词命中（确定性）
    func testFullTextSearch() throws {
        relaunch(with: ["-uitest-seed-reader"])
        let tab = app.tabBars.buttons["搜索"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        tab.tap()
        // 入口已收进「搜索选项」菜单（P3：搜索页工具栏 Menu）
        let menu = app.buttons["搜索选项"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "搜索选项入口缺失")
        menu.tap()
        let entry =
            app.menuItems["全文搜索"].firstMatch.exists
            ? app.menuItems["全文搜索"].firstMatch
            : app.buttons["全文搜索"].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 3), "全文搜索菜单项缺失")
        entry.tap()
        XCTAssertTrue(app.navigationBars["全文搜索"].waitForExistence(timeout: 5))

        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 5))
        searchField.tap()
        searchField.typeText("夜已深\n")
        XCTAssertTrue(app.staticTexts["UI测试书"].waitForExistence(timeout: 10), "全文搜索未命中")
    }

    /// 内置浏览器：地址栏 + 前往（结构，不依赖页面加载）
    func testWebBrowser() throws {
        openSettingsEntry("内置浏览器")
        XCTAssertTrue(app.navigationBars["内置浏览器"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["输入网址"].exists, "地址栏缺失")
        XCTAssertTrue(app.buttons["前往"].exists, "前往按钮缺失")
        XCTAssertTrue(app.buttons["保存图片"].exists, "保存图片按钮缺失")
    }

    /// 内置浏览器 CF 挑战合规提示（4.1，本地 mock，确定性）：
    /// 打开含 'Just a moment' / cf-chl 标记的本地页 → 出现「站点验证中」→ 超时未过 → 「请手动完成站点验证」
    /// → 切换到普通本地页（mock-login) → 提示消失。
    func testWebBrowserCFChallenge() throws {
        relaunch(with: ["-uitest-browser-cf"])
        openSettingsEntry("内置浏览器")
        XCTAssertTrue(app.navigationBars["内置浏览器"].waitForExistence(timeout: 5))

        // 1) 挑战页命中 → 等待 JS 自动通过的提示出现
        let waiting = app.staticTexts["站点验证中，请稍候…"]
        XCTAssertTrue(waiting.waitForExistence(timeout: 20), "挑战标记未触发等待提示")

        // 2) 等待超时（8s 阈值 + 4s 复查）仍未通过 → 提示手动完成
        let manual = app.staticTexts["请手动完成站点验证"]
        XCTAssertTrue(manual.waitForExistence(timeout: 20), "超时后未提示手动完成")

        // 3) 切换到普通本地页（bundle 资源名 mock-login 解析为 file://）→ 提示消失
        let field = app.textFields["输入网址"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "地址栏缺失")
        clearAndType(field, "mock-login")
        app.buttons["前往"].tap()
        XCTAssertTrue(manual.waitForNonExistence(timeout: 20), "切到普通页后挑战提示未消失")
    }

    /// 书源调试：内容 + 规则 → 结果（种子书源，确定性）
    func testBookSourceDebug() throws {
        relaunch(with: ["-uitest-seed-sources"])
        openSourceManagement()
        openMenuAndTap("书源调试")
        XCTAssertTrue(app.navigationBars["书源调试"].waitForExistence(timeout: 5), "调试器未打开")

        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5), "内容输入框缺失")
        editor.tap()
        app.typeText("{\"title\":\"调试书名\"}")
        let ruleField = app.textFields["规则（如 $.title 或 @js:...）"]
        XCTAssertTrue(ruleField.exists)
        ruleField.tap()
        app.typeText("$.title")
        app.buttons["执行规则"].tap()
        XCTAssertTrue(app.staticTexts["调试书名"].waitForExistence(timeout: 10), "调试结果未显示")
    }

    /// 书源登录：表单（含验证码）→ 保存登录信息（种子书源，确定性）
    func testSourceLogin() throws {
        relaunch(with: ["-uitest-seed-sources"])
        openSourceManagement()
        openMenuAndTap("书源登录")
        XCTAssertTrue(app.navigationBars["书源登录"].waitForExistence(timeout: 5), "登录页未打开")
        app.textFields["用户名"].tap()
        app.typeText("uitest")
        app.secureTextFields["密码"].tap()
        app.typeText("pass123")
        XCTAssertTrue(app.textFields["验证码（可选）"].exists, "验证码字段缺失")
        app.textFields["验证码（可选）"].tap()
        app.typeText("1234")
        app.buttons["保存登录信息"].tap()
        XCTAssertTrue(
            app.staticTexts["已保存登录信息（未设置 Cookie）"].waitForExistence(timeout: 5),
            "登录提示未显示")
    }

    /// 验证码演示回环（mock 源）：书源登录 → 工具栏「测试验证码」→ 弹窗含输入框与确定/取消
    func testVerificationCode() throws {
        relaunch(with: ["-uitest-seed-sources"])
        openSourceManagement()
        openMenuAndTap("书源登录")
        XCTAssertTrue(app.navigationBars["书源登录"].waitForExistence(timeout: 5), "登录页未打开")
        // 打开验证码弹窗
        let entry = app.buttons["测试验证码"]
        XCTAssertTrue(entry.waitForExistence(timeout: 5), "测试验证码入口缺失")
        entry.tap()
        // 弹窗含「输入验证码」输入框 + 「确定」「取消」
        let field = app.textFields["输入验证码"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "验证码输入框未出现")
        XCTAssertTrue(app.buttons["确定"].exists, "确定按钮缺失")
        XCTAssertTrue(app.buttons["取消"].exists, "取消按钮缺失")
    }

    /// 书源登录 WebView：带 loginUrl 的书源展示登录页 WKWebView（本地 mock HTML）。
    /// 点「完成登录（抓取 Cookie）」走抓取/持久化链路；file:// 页无 HTTP Cookie → 落空态提示。
    func testSourceLoginWebView() throws {
        relaunch(with: ["-uitest-seed-login"])
        openSourceManagement()
        openMenuAndTap("书源登录")
        XCTAssertTrue(app.navigationBars["书源登录"].waitForExistence(timeout: 5), "登录页未打开")
        // 登录页 WebView 出现（加载本地 mock 登录页）
        XCTAssertTrue(
            app.staticTexts["Mock 书源登录页"].waitForExistence(timeout: 12),
            "登录页 WebView 未出现")
        // 登录表单可交互（用户名 / 验证码输入框 + 登录按钮）
        XCTAssertTrue(app.textFields["用户名"].exists, "登录页用户名输入框缺失")
        XCTAssertTrue(app.buttons["登录"].exists, "登录页登录按钮缺失")
        //「完成登录（抓取 Cookie）」按钮存在
        let finish = app.buttons["完成登录（抓取 Cookie）"]
        XCTAssertTrue(finish.waitForExistence(timeout: 5), "完成登录按钮缺失")
        finish.tap()
        // file:// 页无 HTTP Cookie → 抓取为空 → 落空态提示（消息在表单下方，需滚动）
        XCTAssertTrue(
            scrollUntilFound(app.staticTexts["已保存登录信息（未设置 Cookie）"], maxSwipes: 8),
            "抓取后落空提示未显示")
    }

    /// 配置中心：搜索线程数调整 + 缓存开关（确定性，UserDefaults 持久）
    func testConfigSettings() throws {
        openSettingsEntry("配置中心")
        XCTAssertTrue(app.navigationBars["配置中心"].waitForExistence(timeout: 5))
        // 4.2：主题区日/夜独立强调色 + 壁纸选择入口（位于页面上部）
        XCTAssertTrue(scrollUntilFound(app.staticTexts["日间"]), "日间强调色区未出现")
        XCTAssertTrue(app.staticTexts["夜间"].exists, "夜间强调色区未出现")
        let wallpaperEntry = app.buttons["选择壁纸"]
        XCTAssertTrue(scrollUntilFound(wallpaperEntry), "壁纸选择入口未出现")
        // 4.3：封面区新增开关
        let defaultCoverSwitch = app.switches["无封面时显示默认封面图"]
        XCTAssertTrue(scrollUntilFound(defaultCoverSwitch), "默认封面开关缺失")
        XCTAssertTrue(app.switches["仅 WiFi 加载封面"].exists, "仅 WiFi 加载封面开关缺失")
        // 搜索线程数 Stepper：滚动到可点后点 +，期望 6 → 7
        let threadStepper = app.steppers.firstMatch
        XCTAssertTrue(scrollUntilFound(threadStepper), "搜索线程数 Stepper 缺失")
        let plus = threadStepper.buttons["Increment"]
        XCTAssertTrue(plus.waitForExistence(timeout: 3), "增量按钮缺失")
        plus.tap()
        XCTAssertTrue(app.staticTexts["7"].exists, "线程数未更新")
        // 缓存开关（继续下划）
        let cacheSwitch = app.switches["启动时清理过期缓存"]
        XCTAssertTrue(scrollUntilFound(cacheSwitch), "缓存开关缺失")
        // 全局 User-Agent 输入框
        let uaField = app.textFields["User-Agent（留空用默认）"]
        XCTAssertTrue(scrollUntilFound(uaField), "User-Agent 输入框缺失")
        // 自动刷新书架开关
        let shelfSwitch = app.switches["自动刷新书架目录"]
        XCTAssertTrue(scrollUntilFound(shelfSwitch), "自动刷新书架开关缺失")
    }

    /// 任务2：多启动图标——en 模式下配置中心「App Icon」Section 存在 + 点击预置图标项不崩溃。
    /// 模拟器/CI 不支持真换图标，`setAlternateIconName` 经 completionHandler 容错，不会崩溃。
    func testAlternateIconSection() throws {
        relaunchEnglish([])
        openEnSettings("Config Center")
        waitForNav("Config Center")

        // 「App 图标」Section header 存在（en: App Icon）
        let header = app.staticTexts["App Icon"].firstMatch
        XCTAssertTrue(scrollUntilFound(header), "「App Icon」Section 缺失")

        // 预置图标项（缩略图+名称）；点一个预置项 → 不崩溃
        let green = app.buttons["Green"].firstMatch
        XCTAssertTrue(scrollUntilFound(green), "「Green」图标项缺失")
        XCTAssertTrue(green.isHittable, "「Green」图标项不可点，未能覆盖图标切换")
        green.tap()
        // 点击后页面仍正常（导航栏还在，且无崩溃）
        XCTAssertTrue(app.navigationBars["Config Center"].waitForExistence(timeout: 5), "点击图标后页面异常")
    }

}
