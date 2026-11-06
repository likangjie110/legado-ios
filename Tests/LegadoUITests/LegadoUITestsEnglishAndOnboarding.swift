import XCTest

extension LegadoUITests {
    /// S4 语言切换：`-app_language en` 首启写持久域 AppleLanguages，二次启动读英文 → 断言英文 Tab 与入口文案
    func testEnglishLanguageSwitch() throws {
        // 首次启动：写入 app_language/AppleLanguages（en）
        app.launchArguments = ["-uitest-no-welcome", "-app_language", "en", "-AppleLanguages", "(en)"]
        app.launch()
        app.terminate()
        // 二次启动：按持久域 AppleLanguages=en 解析
        app.launchArguments = ["-uitest-no-welcome", "-AppleLanguages", "(en)"]
        app.launch()

        // 英文 Tab 标签（"我的" → "Me"）
        let meTab = app.tabBars.buttons["Me"]
        XCTAssertTrue(meTab.waitForExistence(timeout: 12), "英文「Me」Tab 未出现")
        meTab.tap()
        // 我的页「关于 Legado」应显示英文 "About Legado"
        let about = app.staticTexts["About Legado"].firstMatch
        XCTAssertTrue(scrollUntilFound(about), "英文「About Legado」未出现")
    }

    // MARK: - 6.1 英文 UI 逐屏自动化校对（S4 i18n 覆盖层）

    /// 重启为英文：首启带 `-app_language en`（argument domain 写 AppleLanguages），二次启动读英文并保留种子数据。
    /// 注意：首启不能带 `-uitest-reset`（其会在 App.init 清掉 AppleLanguages，导致二次启动回退系统中文）。
    /// 数据库清空由 setUp 的 `-uitest-reset` 启动完成，此处首启只播种 + 写 en。
    func relaunchEnglish(_ seeds: [String]) {
        app.terminate()
        app.launchArguments =
            [
                "-uitest-no-welcome", "-app_language", "en", "-AppleLanguages", "(en)",
            ] + seeds
        app.launch()
        app.terminate()
        app.launchArguments = ["-uitest-no-welcome", "-AppleLanguages", "(en)"]
        app.launch()
    }

    /// 用英文 label 打开「我的」下的设置入口（滚动查找）。
    func openEnSettings(_ englishLabel: String) {
        let myTab = app.tabBars.buttons["Me"]
        XCTAssertTrue(myTab.waitForExistence(timeout: 12), "英文「Me」Tab 未出现")
        myTab.tap()
        let text = app.staticTexts[englishLabel].firstMatch
        XCTAssertTrue(scrollUntilFound(text), "设置入口「\(englishLabel)」未出现")
        text.tap()
    }

    /// 判定字符串是否含 CJK 表意文字（0x4E00-0x9FFF 主区 / 0x3400-0x4DBF 扩展A / 0xF900-0xFAFF 兼容区）。
    /// 不把全角标点算作残留（如「：」，避免误报），只盯中文字符本身。
    private func containsCJK(_ s: String) -> Bool {
        for scalar in s.unicodeScalars {
            let v = scalar.value
            switch v {
            case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0xF900...0xFAFF, 0x20000...0x2A6DF:
                return true
            default:
                continue
            }
        }
        return false
    }

    /// 收集当前屏幕暴露的 UI 文案（结构性元素 + 按钮/开关/分段控件/输入框占位），剔除正文 textView 与自定义 accessibilityLabel 污染。
    /// 返回其中含 CJK、且未被 allowlist 覆盖的 label。
    private func screenCJKResiduals(allow: [String]) -> [String] {
        var labels: [String] = []
        for el in app.staticTexts.allElementsBoundByIndex { labels.append(el.label) }
        for el in app.buttons.allElementsBoundByIndex { labels.append(el.label) }
        for el in app.navigationBars.allElementsBoundByIndex { labels.append(el.identifier) }
        for el in app.tabBars.buttons.allElementsBoundByIndex { labels.append(el.label) }
        for el in app.segmentedControls.buttons.allElementsBoundByIndex { labels.append(el.label) }
        for el in app.switches.allElementsBoundByIndex { labels.append(el.label) }
        for el in app.textFields.allElementsBoundByIndex { labels.append(el.placeholderValue ?? "") }
        var seen = Set<String>()
        let allowed = englishCJKAllowlist + allow
        return labels.filter { label in
            !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && containsCJK(label)
                && !allowed.contains(where: { $0.count >= 2 && label.contains($0) })
                && !seen.contains(label)
                && {
                    seen.insert(label)
                    return true
                }()
        }
    }

    /// 断言当前页面无中文残留（CJK 表意文字），failure 里列出具体 label。
    /// `maxSwipes`>0 时向下滚动收集（长 Form/列表的折叠区外项），避免漏检。
    private func assertNoCJKResidual(_ context: String, allow: [String] = [], maxSwipes: Int = 0) {
        var residuals = Set<String>()
        for _ in 0...maxSwipes {
            for label in screenCJKResiduals(allow: allow) { residuals.insert(label) }
            if maxSwipes > 0 { app.swipeUp() }
        }
        XCTAssertTrue(
            residuals.isEmpty,
            "「\(context)」存在英文 UI 中文残留: \(Array(residuals).sorted().joined(separator: " | "))"
        )
    }

    /// 等待导航栏标题出现。
    func waitForNav(_ title: String) {
        XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 8), "导航标题「\(title)」未出现")
    }

    /// 断言一组关键英文短语存在于当前屏幕（精确或包含匹配，兼容「字号 20」这类带值的 section header）。
    /// 找不到时向下滚动再试（长 Form 的折叠区外项）。
    private func assertEnglishPhrases(_ phrases: [String], maxSwipes: Int = 4) {
        for p in phrases {
            let pred = NSPredicate(format: "label CONTAINS[c] %@", p)
            var found = false
            for _ in 0...maxSwipes {
                if app.staticTexts.matching(pred).firstMatch.exists
                    || app.buttons.matching(pred).firstMatch.exists
                {
                    found = true
                    break
                }
                app.swipeUp()
            }
            XCTAssertTrue(found, "关键英文短语「\(p)」缺失")
        }
    }

    /// 等待元素（staticText 或 button）按 label 出现（种子列表/异步加载元素）。
    @discardableResult
    private func waitForElement(_ label: String, timeout: TimeInterval = 8) -> Bool {
        let pred = NSPredicate(format: "label CONTAINS[c] %@", label)
        let text = app.staticTexts.matching(pred).firstMatch
        let button = app.buttons.matching(pred).firstMatch
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if text.exists || button.exists { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return text.exists || button.exists
    }

    /// 等待 SwiftUI Menu 项出现（可能是 button 或 menuItem）。
    @discardableResult
    private func waitForMenuPhrase(_ phrase: String, timeout: TimeInterval = 5) -> Bool {
        let pred = NSPredicate(format: "label CONTAINS[c] %@", phrase)
        let asButton = app.buttons.matching(pred).firstMatch
        let asItem = app.menuItems.matching(pred).firstMatch
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if asButton.exists || asItem.exists { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return asButton.exists || asItem.exists
    }

    /// 断言搜索框 placeholder（en: Enter title/author）。`.searchable` 的搜索框在 XCTest 中经 searchFields/textFields 暴露。
    private func assertSearchPlaceholder(_ expected: String) {
        let searchField = app.searchFields.firstMatch
        var placeholder = searchField.exists ? (searchField.placeholderValue ?? "") : ""
        if placeholder.isEmpty {
            placeholder = app.textFields.firstMatch.placeholderValue ?? ""
        }
        XCTAssertTrue(
            placeholder.contains(expected),
            "搜索框 placeholder 应为「\(expected)」，实际「\(placeholder)」")
    }

    /// 6.1 英文 UI 逐屏校对：遍历主要页面，断言英文文案存在且无中文残留。
    func testEnglishUICoverage() throws {
        // 英文 + 确定性种子数据（书/书源/RSS/数据），含中文用户数据用于验证排除逻辑
        relaunchEnglish(["-uitest-seed-reader", "-uitest-seed-sources", "-uitest-seed-rss", "-uitest-seed-misc"])

        // —— Tab 层 ——
        for tab in ["Bookshelf", "Search", "Discover", "Me"] {
            XCTAssertTrue(app.tabBars.buttons[tab].waitForExistence(timeout: 12), "英文 Tab「\(tab)」缺失")
        }
        assertNoCJKResidual("Tabs")

        // —— 1. 书架 ——
        let bookshelfTab = app.tabBars.buttons["Bookshelf"]
        bookshelfTab.tap()
        waitForNav("Bookshelf")
        assertEnglishPhrases(["Bookshelf"])
        assertNoCJKResidual("Bookshelf", maxSwipes: 2)

        // —— 2. 我的页（入口 list）——
        let meTab = app.tabBars.buttons["Me"]
        meTab.tap()
        waitForNav("Me")
        // 顶部（订阅/数据头部）残留检查
        assertNoCJKResidual("Me")
        // 自顶向下校验目标入口（滚动查找会逐渐下移，避免回到已滑过的上方项）
        for entry in ["RSS Subscriptions", "Book Sources", "Cache", "LAN Web Server", "Config Center", "About Legado"] {
            let el = app.staticTexts[entry].firstMatch
            XCTAssertTrue(scrollUntilFound(el), "我的页入口「\(entry)」缺失")
        }
        // 滚动到底后再次检查残留
        assertNoCJKResidual("Me")

        // —— 3. 配置中心 ——
        openEnSettings("Config Center")
        waitForNav("Config Center")
        assertEnglishPhrases(["Theme", "Wallpaper"])
        assertNoCJKResidual("Config Center", maxSwipes: 4)
        backToMe()

        // —— 4. 书源管理 ——
        openEnSettings("Book Sources")
        waitForNav("Book Sources")
        // 内置真实书源名称/分组属于用户数据（中文名称合理），仅本屏放行；UI 文案仍需全英文
        assertNoCJKResidual("Book Sources", allow: ["消消乐听书", "听书"], maxSwipes: 4)
        backToMe()

        // —— 5. RSS 源列表 ——
        openEnSettings("RSS Subscriptions")
        waitForNav("RSS Subscriptions")
        assertNoCJKResidual("RSS Subscriptions", maxSwipes: 3)
        backToMe()

        // —— 6. 缓存设置 ——
        openEnSettings("Cache")
        waitForNav("Cache")
        assertEnglishPhrases(["Clear Expired Cache", "View Cookies"])
        assertNoCJKResidual("Cache", maxSwipes: 3)
        backToMe()

        // —— 7. Web 服务设置 ——
        openEnSettings("LAN Web Server")
        waitForNav("LAN Web Server")
        assertNoCJKResidual("LAN Web Server", maxSwipes: 2)
        backToMe()

        // —— 8. 关于页 ——
        openEnSettings("About Legado")
        waitForNav("About")
        assertEnglishPhrases(["Legado for iOS"])
        assertNoCJKResidual("About", maxSwipes: 2)
        backToMe()

        // —— 9. 搜索页（静态 chrome，不触发联网搜索）——
        let searchTab = app.tabBars.buttons["Search"]
        XCTAssertTrue(searchTab.waitForExistence(timeout: 8), "英文「Search」Tab 未出现")
        searchTab.tap()
        waitForNav("Search")
        // 搜索框 placeholder（en: Enter title/author）
        assertSearchPlaceholder("Enter title/author")
        // 搜索历史（seed「完美世界」，CJK 允许——确定性种子用户数据）
        XCTAssertTrue(waitForElement("完美世界"), "搜索历史「完美世界」未出现")
        assertNoCJKResidual("Search", maxSwipes: 2)
        // 范围/选项菜单英文文案（Search Scope / Precise Search / Full-text Search）
        XCTAssertTrue(app.buttons["Search Scope"].waitForExistence(timeout: 5), "「Search Scope」按钮缺失")
        let optionsMenu = app.buttons["Search Options"].firstMatch
        XCTAssertTrue(optionsMenu.waitForExistence(timeout: 5), "「Search Options」菜单缺失")
        optionsMenu.tap()
        XCTAssertTrue(waitForMenuPhrase("Precise Search"), "「Precise Search」菜单项缺失")
        XCTAssertTrue(waitForMenuPhrase("Full-text Search"), "「Full-text Search」菜单项缺失")
        // 关闭选项菜单（点屏幕空白处，避免遮挡后续 Tab 切换）
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.55)).tap()

        // —— 10. 发现页（频道列表，不 tap 进具体源，避免请求远程 exploreUrl）——
        let discoverTab = app.tabBars.buttons["Discover"]
        XCTAssertTrue(discoverTab.waitForExistence(timeout: 8), "英文「Discover」Tab 未出现")
        discoverTab.tap()
        waitForNav("Discover")
        // 「发现频道」header（en: Discovery Channels）存在性断言
        XCTAssertTrue(waitForElement("Discovery Channels"), "发现频道 header「Discovery Channels」未出现")
        // seed 源（UI源A/UI源B，CJK 白名单）
        XCTAssertTrue(waitForElement("UI源A"), "发现频道「UI源A」未出现")
        XCTAssertTrue(waitForElement("UI源B"), "发现频道「UI源B」未出现")
        assertNoCJKResidual("Discover", maxSwipes: 2)

        // —— 11. 阅读设置面板（从书架打开阅读器 → Aa）——
        bookshelfTab.tap()
        let row = app.cells.containing(.staticText, identifier: "UI测试书").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8), "种子书未显示")
        XCTAssertTrue(tapWhenHittable(row), "种子书不可点击")
        XCTAssertTrue(waitForLongText(timeout: 10), "正文未显示")
        revealReaderChrome()
        let aa = app.buttons["Aa"].firstMatch
        XCTAssertTrue(aa.waitForExistence(timeout: 5), "Aa 按钮缺失")
        aa.tap()
        waitForNav("Reader Settings")
        assertEnglishPhrases(["Font Size", "Page Turn"])
        assertNoCJKResidual("Reader Settings", maxSwipes: 5)
        // 收尾关闭设置面板
        app.buttons["Done"].firstMatch.tap()
    }

    /// 「我的」Tab 已打开时按返回键回到入口列表（逐屏切换用）。
    private func backToMe() {
        let back = app.navigationBars.buttons.firstMatch
        if back.exists && back.isHittable { back.tap() }
        let meTab = app.tabBars.buttons["Me"]
        XCTAssertTrue(meTab.waitForExistence(timeout: 8), "返回后 Me Tab 未出现")
        meTab.tap()
        waitForNav("Me")
    }

    /// 书源分组：chips 筛选 + 批量移动到分组 + 分组管理入口
    func testBookSourceGroupFilter() throws {
        relaunch(with: ["-uitest-seed-source-group"])
        openSettingsEntry("书源管理")
        XCTAssertTrue(app.navigationBars["书源管理"].waitForExistence(timeout: 5), "书源管理未打开")
        // 分组 chips
        XCTAssertTrue(app.buttons["未分组"].waitForExistence(timeout: 8), "未分组 chip 缺失")
        XCTAssertTrue(app.buttons["小说"].exists, "小说 chip 缺失")
        XCTAssertTrue(app.buttons["漫画"].exists, "漫画 chip 缺失")
        // 按「漫画」筛选 → 只出现「组B源」
        app.buttons["漫画"].tap()
        XCTAssertTrue(app.staticTexts["组B源"].waitForExistence(timeout: 8), "漫画组书源未显示")
        XCTAssertTrue(app.staticTexts["组A源1"].waitForNonExistence(timeout: 4), "小说组书源错误出现在漫画筛选")
        // 回到全部
        app.buttons["全部"].tap()
        XCTAssertTrue(app.staticTexts["组A源1"].waitForExistence(timeout: 8), "切换回全部后组A源1未显示")
        // 批量移动到分组入口（编辑模式）
        app.buttons["选择"].tap()
        XCTAssertTrue(app.buttons["批量操作"].waitForExistence(timeout: 5), "批量操作缺失")
    }

    /// 文件管理：种子文件显示（确定性）；Documents 会随测试轮次累积备份文件，列表懒加载时需滚动查找
    func testFileManage() throws {
        relaunch(with: ["-uitest-seed-misc"])
        openSettingsEntry("文件管理")
        XCTAssertTrue(app.navigationBars["文件管理"].waitForExistence(timeout: 5))
        let seedFile = app.staticTexts["uitest.txt"].firstMatch
        XCTAssertTrue(scrollUntilFound(seedFile), "种子文件未显示")
    }

    /// 首启流程：隐私协议 → 同意 → 欢迎页 → 开始使用（确定性）
    func testWelcomePage() throws {
        app.terminate()
        app.launchArguments = ["-uitest-reset", "-AppleLanguages", "(zh-Hans)"]  // 无 -uitest-no-welcome：隐私协议 → 欢迎页
        app.launch()
        XCTAssertTrue(app.navigationBars["隐私与免责声明"].waitForExistence(timeout: 10), "隐私协议未显示")
        app.buttons["同意并继续"].tap()
        XCTAssertTrue(app.staticTexts["欢迎使用 Legado"].waitForExistence(timeout: 10), "欢迎页未显示")
        app.buttons["开始使用"].tap()
        XCTAssertTrue(app.tabBars.buttons["书架"].waitForExistence(timeout: 5), "欢迎页未关闭")
    }
}
