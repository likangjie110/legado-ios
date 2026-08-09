import XCTest

/// App UI 层自动化（XCUITest）。
/// 约定：每个测试以 `-uitest-reset` 启动 App（清空数据库与章节缓存），保证状态确定性。
/// 结构/本地流/阅读器（预置本地书）测试不依赖网络；两个 EndToEnd 测试走真实网络（书源 CDN + 多源搜索）。
final class LegadoUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uitest-reset", "-uitest-no-welcome"]
        app.launch()
    }

    // MARK: - 导航辅助

    /// 我的 Tab → 书源管理（滚动查找）
    private func openSourceManagement() {
        let myTab = app.tabBars.buttons["我的"]
        XCTAssertTrue(myTab.waitForExistence(timeout: 10), "我的 Tab 未出现")
        myTab.tap()
        let text = app.staticTexts["书源管理"].firstMatch
        XCTAssertTrue(scrollUntilFound(text), "书源管理入口未出现")
        text.tap()
        XCTAssertTrue(app.navigationBars["书源管理"].waitForExistence(timeout: 5), "书源管理页未打开")
    }

    /// 我的 Tab → 指定设置入口（支持滚动查找）
    private func openSettingsEntry(_ name: String) {
        let myTab = app.tabBars.buttons["我的"]
        XCTAssertTrue(myTab.waitForExistence(timeout: 10), "我的 Tab 未出现")
        myTab.tap()
        let text = app.staticTexts[name].firstMatch
        XCTAssertTrue(scrollUntilFound(text), "设置入口「\(name)」未出现")
        text.tap()
    }

    /// 以额外启动参数重新启动 App（种子数据）
    private func relaunch(with extraArguments: [String]) {
        app.terminate()
        app.launchArguments = ["-uitest-reset", "-uitest-no-welcome"] + extraArguments
        app.launch()
    }

    /// 在列表中滚动直到元素出现（List 懒加载，折叠区外元素不在无障碍树）
    @discardableResult
    private func scrollUntilFound(_ element: XCUIElement, maxSwipes: Int = 8) -> Bool {
        for _ in 0..<maxSwipes {
            if element.exists && element.isHittable { return true }
            app.swipeUp()
        }
        return element.exists
    }

    /// 等待元素可点击后点击（列表加载动画/冷启动期间元素存在但不可点）
    @discardableResult
    private func tapWhenHittable(_ element: XCUIElement, timeout: TimeInterval = 15) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if element.exists && element.isHittable {
                element.tap()
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        return element.exists
    }

    /// 依次尝试 7 个 CDN 镜像网络导入，直到一个成功（网络容错）
    private func importViaNetworkMirrors() -> Bool {
        let mirrors = [
            "https://bitbucket.org/xiu2/yuedu/raw/master/shuyuan",
            "https://jsd.onmicrosoft.cn/gh/XIU2/Yuedu/shuyuan",
            "https://cdn.jsdmirror.com/gh/XIU2/Yuedu/shuyuan",
            "https://wget.la/https://raw.githubusercontent.com/XIU2/Yuedu/master/shuyuan",
            "https://ghfast.top/https://raw.githubusercontent.com/XIU2/Yuedu/master/shuyuan",
            "https://gh.catmak.name/https://raw.githubusercontent.com/XIU2/Yuedu/master/shuyuan",
            "https://cdn.gh-proxy.org/https://raw.githubusercontent.com/XIU2/Yuedu/master/shuyuan"
        ]
        for mirror in mirrors {
            let button = app.buttons[mirror].firstMatch
            guard button.waitForExistence(timeout: 5) else { continue }
            button.tap()
            // P1-E：网络导入解析后进入预览确认（点"确认导入"入库）
            let confirm = app.buttons["确认导入"].firstMatch
            if confirm.waitForExistence(timeout: 10) {
                confirm.tap()
            }
            if let msg = toastMessage(), msg.contains("网络导入成功") {
                dismissToast()
                return true
            }
            dismissToast() // 失败（或超时）：换下一个镜像
        }
        return false
    }

    /// 打开右上角 ⋮ 菜单并点击某项（SwiftUI Menu 项可能是 button 或 menuItem）
    private func openMenuAndTap(_ item: String) {
        let menu = app.buttons["更多导入方式"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "更多菜单未出现")
        menu.tap()
        let button = app.buttons[item].firstMatch
        if button.waitForExistence(timeout: 3) {
            button.tap()
        } else {
            let menuItem = app.menuItems[item].firstMatch
            XCTAssertTrue(menuItem.waitForExistence(timeout: 3), "菜单项 \(item) 未出现")
            menuItem.tap()
        }
    }

    /// 读取 toast（非模态 overlay）文案；toast 显示约 3s 后自动消失
    private func toastMessage() -> String? {
        let toast = app.staticTexts["toastMessage"]
        guard toast.waitForExistence(timeout: 10) else { return nil }
        return toast.label
    }

    /// 非模态 toast 自动消失，无需点击；等待其消失避免残留遮挡后续操作
    private func dismissToast() {
        let toast = app.staticTexts["toastMessage"]
        _ = toast.waitForNonExistence(timeout: 4)
    }

    // MARK: - 确定性测试（无网络）

    /// 书源管理：右上角 ⋮ 菜单含四种导入方式
    func testSourceManagementMenuStructure() throws {
        openSourceManagement()
        let menu = app.buttons["更多导入方式"]
        XCTAssertTrue(menu.exists, "⋮ 菜单不存在")
        menu.tap()
        for item in ["粘贴导入", "文件导入", "网络导入", "二维码导入"] {
            let hit = app.buttons[item].firstMatch.exists || app.menuItems[item].firstMatch.exists
            XCTAssertTrue(hit, "菜单缺少「\(item)」")
        }
    }

    /// 网络导入 sheet：自定义地址输入框、导入按钮禁用态、预设镜像列表
    func testNetworkImportSheetStructure() throws {
        openSourceManagement()
        openMenuAndTap("网络导入")
        XCTAssertTrue(app.navigationBars["网络导入"].waitForExistence(timeout: 5), "网络导入 sheet 未打开")

        let field = app.textFields["粘贴书源地址（http/https）"]
        XCTAssertTrue(field.exists, "自定义地址输入框不存在")

        let importButton = app.buttons["导入"].firstMatch
        XCTAssertTrue(importButton.exists, "导入按钮不存在")
        XCTAssertFalse(importButton.isEnabled, "地址为空时导入按钮应禁用")

        XCTAssertTrue(app.staticTexts["预设 CDN 分流地址（任选一个能用的）"].exists, "预设镜像区缺失")
        XCTAssertTrue(app.buttons["https://bitbucket.org/xiu2/yuedu/raw/master/shuyuan"].firstMatch.exists,
                      "第一个 CDN 镜像行缺失")

        app.buttons["取消"].tap()
        XCTAssertTrue(app.navigationBars["书源管理"].waitForExistence(timeout: 5), "取消后未回到书源管理")
    }

    /// 粘贴导入：合法 JSON → 成功 toast（新增 N）
    func testPasteImportSuccess() throws {
        openSourceManagement()
        openMenuAndTap("粘贴导入")
        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5), "粘贴编辑器未出现")
        editor.tap()
        app.typeText(#"[{"bookSourceUrl":"https://uitest-a.com/c.json","bookSourceName":"UIA"},{"bookSourceUrl":"https://uitest-b.com/c.json","bookSourceName":"UIB"}]"#)
        let importButton = app.buttons["导入"].firstMatch
        XCTAssertTrue(importButton.isEnabled, "有内容时导入按钮应可用")
        importButton.tap()

        let message = toastMessage()
        XCTAssertNotNil(message, "未弹出结果提示")
        XCTAssertTrue(message!.contains("已导入 2 个书源"), "提示不符: \(message ?? "")")
        dismissToast()

        // 书源列表已出现两条
        XCTAssertTrue(app.staticTexts["UIA"].waitForExistence(timeout: 5), "导入的书源未显示在列表")
    }

    /// 粘贴导入：非法 JSON → 错误 toast
    func testPasteImportInvalid() throws {
        openSourceManagement()
        openMenuAndTap("粘贴导入")
        let editor = app.textViews.firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        app.typeText("not json at all")
        app.buttons["导入"].firstMatch.tap()

        let message = toastMessage()
        XCTAssertNotNil(message)
        XCTAssertTrue(message!.contains("未解析到有效书源"), "提示不符: \(message ?? "")")
    }

    /// 二维码导入 sheet：标题 + 相册兜底按钮（模拟器无相机）
    func testQRImportSheetStructure() throws {
        addUIInterruptionMonitor(withDescription: "相机权限") { alert in
            if alert.buttons["不允许"].exists {
                alert.buttons["不允许"].tap()
                return true
            }
            return false
        }
        openSourceManagement()
        openMenuAndTap("二维码导入")
        XCTAssertTrue(app.navigationBars["二维码导入"].waitForExistence(timeout: 5), "二维码导入 sheet 未打开")
        XCTAssertTrue(app.buttons["从相册选择二维码图片"].exists, "相册兜底按钮缺失")
        app.buttons["取消"].tap()
    }

    // MARK: - 端到端（真实网络，可用性依赖网络环境）

    /// 网络导入：镜像重试 → 成功 toast
    func testNetworkImportEndToEnd() throws {
        openSourceManagement()
        openMenuAndTap("网络导入")
        XCTAssertTrue(importViaNetworkMirrors(), "所有 CDN 镜像导入失败（网络限制）")
    }

    /// 搜索端到端（真实网络）：网络导入 → 搜索 → 结果列表出现
    func testSearchResultsEndToEnd() throws {
        // 1) 网络导入（镜像重试）
        openSourceManagement()
        openMenuAndTap("网络导入")
        XCTAssertTrue(importViaNetworkMirrors(), "所有 CDN 镜像导入失败（网络限制）")

        // 2) 搜索
        let searchTab = app.tabBars.buttons["搜索"]
        XCTAssertTrue(searchTab.waitForExistence(timeout: 5))
        searchTab.tap()
        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 5), "搜索框未出现")
        searchField.tap()
        searchField.typeText("完美世界\n")

        // 3) 结果列表出现（多源搜索，最长 90s）；网络异常时应有错误提示
        let addButton = app.buttons["加入书架"].firstMatch
        if !addButton.waitForExistence(timeout: 90) {
            let errorText = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '搜索失败' OR label == '无结果'")).firstMatch
            XCTAssertTrue(errorText.waitForExistence(timeout: 10), "搜索既无结果也无错误提示")
        }
    }

    // MARK: - 阅读器界面（确定性：预置本地书，零网络）

    /// 打开"书源不存在"的书 → 失败态：错误原因 + 重试按钮；已在书架故不显示"加入书架"（确定性，零网络）
    func testBadBookOpenShowsRetryAndError() throws {
        relaunch(with: ["-uitest-seed-badbook"])
        let bookshelf = app.tabBars.buttons["书架"]
        XCTAssertTrue(bookshelf.waitForExistence(timeout: 10))
        bookshelf.tap()
        let row = app.cells.containing(.staticText, identifier: "UI坏源书").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "坏源书未显示在书架")
        XCTAssertTrue(tapWhenHittable(row), "坏源书行不可点击")

        // 失败态：错误原因 + 重试
        let errorText = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '未找到书源'")).firstMatch
        XCTAssertTrue(errorText.waitForExistence(timeout: 10), "未显示书源缺失错误")
        XCTAssertTrue(app.buttons["重试"].exists, "失败态缺少重试按钮")
        // 书已在书架 → 不应显示"加入书架"
        XCTAssertFalse(app.buttons["加入书架"].exists, "已在书架却显示加入书架")
    }

    /// 轮询直到出现长度 > 20 的 staticText（正文分页文本），最多等待 wait 秒
    private func waitForLongText(timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if app.staticTexts.allElementsBoundByIndex.contains(where: { $0.label.count > 20 }) {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(1))
        }
        return false
    }

    // MARK: - 其他功能界面（确定性）

    /// 我的页：五个功能入口（滚动查找）
    func testSettingsNavigationEntries() throws {
        let myTab = app.tabBars.buttons["我的"]
        XCTAssertTrue(myTab.waitForExistence(timeout: 10))
        myTab.tap()
        for entry in ["书源管理", "备份与恢复", "WebDAV 同步", "局域网 Web 服务", "TTS 设置"] {
            XCTAssertTrue(scrollUntilFound(app.staticTexts[entry].firstMatch), "缺少设置入口「\(entry)」")
        }
    }

    /// 备份与恢复：导出备份（JSON）→ 成功提示（本地写文件，确定性）
    func testBackupExportMessage() throws {
        openSettingsEntry("备份与恢复")
        XCTAssertTrue(app.navigationBars["备份与恢复"].waitForExistence(timeout: 5))
        app.buttons["导出备份（JSON）"].tap()
        let message = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '已导出到'")).firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 10), "未显示导出成功提示")
    }

    /// WebDAV 设置：服务器配置输入框 + 操作按钮（结构）
    func testWebDavSettingsStructure() throws {
        openSettingsEntry("WebDAV 同步")
        XCTAssertTrue(app.navigationBars["WebDAV"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.textFields["WebDAV 地址（https://…）"].exists, "地址输入框缺失")
        XCTAssertTrue(app.textFields["用户名"].exists, "用户名输入框缺失")
        XCTAssertTrue(app.secureTextFields["密码"].exists, "密码输入框缺失")
        XCTAssertTrue(app.buttons["测试连接"].exists, "测试连接按钮缺失")
        XCTAssertTrue(app.buttons["上传备份"].exists, "上传备份按钮缺失")
    }

    /// TTS 设置：语速/音调滑块 + 系统朗读引擎（结构）
    func testTTSSettingsStructure() throws {
        openSettingsEntry("TTS 设置")
        XCTAssertTrue(app.navigationBars["TTS 设置"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.sliders.count >= 2, "语速/音调滑块缺失")
        XCTAssertTrue(app.buttons["系统朗读（AVSpeechSynthesizer）"].exists, "系统朗读按钮缺失")
    }

    /// 局域网 Web 服务：开关 → 访问地址与复制按钮 → 关闭
    func testWebServerToggleAndAddress() throws {
        addUIInterruptionMonitor(withDescription: "本地网络权限") { alert in
            if alert.buttons["允许"].exists || alert.buttons["Allow"].exists {
                let allow = alert.buttons["允许"].exists ? alert.buttons["允许"] : alert.buttons["Allow"]
                allow.tap()
                return true
            }
            return false
        }
        openSettingsEntry("局域网 Web 服务")
        XCTAssertTrue(app.navigationBars["局域网 Web 服务"].waitForExistence(timeout: 5))
        let toggle = app.switches["启用 Web 服务"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "Web 服务开关缺失")
        print("WEBSERVER-DIAG: switch value before tap = \(toggle.value as? String ?? "nil")")
        // SwiftUI Toggle 元素中心点击有时不触发，改点开关拇指位置（右侧）
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        let copyButton = app.buttons["复制地址"]
        let address = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'http://'")).firstMatch
        if !copyButton.waitForExistence(timeout: 10) && !address.exists {
            // 诊断：输出开关值与界面当前文本
            let texts = app.staticTexts.allElementsBoundByIndex.map(\.label)
            print("WEBSERVER-DIAG: switch value after tap = \(toggle.value as? String ?? "nil")")
            print("WEBSERVER-DIAG: \(texts)")
            XCTFail("服务器未显示访问地址/复制按钮")
        }
        // 关闭
        let off = app.switches["启用 Web 服务"]
        if off.waitForExistence(timeout: 5) {
            off.tap()
        }
    }

    /// 发现页：预置书源显示（不触发网络探索）
    func testExploreShowsSeededSources() throws {
        relaunch(with: ["-uitest-seed-sources"])
        let tab = app.tabBars.buttons["发现"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10), "发现 Tab 未出现")
        tab.tap()
        XCTAssertTrue(app.staticTexts["UI源A"].waitForExistence(timeout: 5), "发现页未显示 UI源A")
        XCTAssertTrue(app.staticTexts["UI源B"].exists, "发现页未显示 UI源B")
    }

    /// 书源管理：预置书源 → 启停开关切换（开关独立于导航行，可稳定读值）
    func testSourceManagementToggle() throws {
        relaunch(with: ["-uitest-seed-sources"])
        openSourceManagement()
        let toggle = app.switches["启用 UI源A"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), "UI源A 未显示在书源列表")

        let before = toggle.value as? String
        toggle.tap()
        var flipped = false
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline {
            let fresh = app.switches["启用 UI源A"].firstMatch
            if fresh.exists, let v = fresh.value as? String, v != before {
                flipped = true
                break
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        XCTAssertTrue(flipped, "开关状态未变化")
    }

    /// 阅读器：朗读按钮 + 阅读设置面板（字号/行距滑块 + 完成）
    func testReaderSettingsPanelAndTTS() throws {
        relaunch(with: ["-uitest-seed-reader"])
        let bookshelf = app.tabBars.buttons["书架"]
        XCTAssertTrue(bookshelf.waitForExistence(timeout: 10))
        bookshelf.tap()
        let bookRow = app.cells.containing(.staticText, identifier: "UI测试书").firstMatch
        XCTAssertTrue(bookRow.waitForExistence(timeout: 10), "预置书未出现在书架")
        XCTAssertTrue(tapWhenHittable(bookRow), "书架书行不可点击")

        // 阅读器工具栏：目录/朗读/阅读设置
        XCTAssertTrue(app.buttons["目录"].waitForExistence(timeout: 10), "阅读器未打开")
        XCTAssertTrue(app.buttons["朗读"].exists, "TTS 朗读按钮缺失")
        XCTAssertTrue(app.buttons["阅读设置"].exists, "阅读设置按钮缺失")

        // 阅读设置面板
        app.buttons["阅读设置"].tap()
        XCTAssertTrue(app.navigationBars["阅读设置"].waitForExistence(timeout: 5), "设置面板未打开")
        XCTAssertTrue(app.sliders.count >= 2, "字号/行距滑块缺失")
        app.buttons["完成"].tap()
        XCTAssertTrue(app.buttons["目录"].waitForExistence(timeout: 5), "关闭设置后未回到阅读器")

        // 正文（缓存）+ 目录弹层章节行
        XCTAssertTrue(waitForLongText(timeout: 10), "正文未显示（应为本地缓存内容）")
        app.buttons["目录"].tap()
        XCTAssertTrue(app.navigationBars["目录"].waitForExistence(timeout: 5), "目录弹层未打开")
        let chapterRow = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '第'")).firstMatch
        XCTAssertTrue(chapterRow.waitForExistence(timeout: 5), "目录无章节行")
    }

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
        // 文章阅读：正文 + 收藏按钮
        XCTAssertTrue(app.buttons["收藏"].waitForExistence(timeout: 5), "收藏按钮缺失")
        XCTAssertTrue(waitForLongText(timeout: 5), "文章正文未显示")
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

    /// 阅读记录（种子数据，确定性）
    func testReadRecord() throws {
        relaunch(with: ["-uitest-seed-misc"])
        openSettingsEntry("阅读记录")
        XCTAssertTrue(app.navigationBars["阅读记录"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["UI测试书"].waitForExistence(timeout: 5), "阅读记录未显示")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '30 分钟'")).firstMatch.exists,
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
    }    /// 书籍详情页：搜索结果 → 详情（简介/加入书架/开始阅读）（真实网络）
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

        // 点击"开始阅读"应导航到阅读器（详情页元素消失；阅读器呈现加载/目录/错误态任一）
        app.buttons["开始阅读"].firstMatch.tap()
        XCTAssertTrue(app.buttons["加入书架"].waitForNonExistence(timeout: 10),
                      "点击开始阅读未发生导航（详情页仍在）")
        // 阅读器应呈现实际状态：目录（正文就绪）/ 朗读 / 重试（加载失败）/ 暂无章节
        let readerReady = app.buttons["目录"].firstMatch.waitForExistence(timeout: 15)
            || app.buttons["朗读"].exists
            || app.buttons["重试"].exists
            || app.buttons["重新加载"].exists
        XCTAssertTrue(readerReady, "导航后阅读器未呈现任何状态（疑似白屏）")
    }

    // MARK: - 迁移功能（Phase 2）UI 测试

    /// 书源编辑器：滑动编辑 → 改名保存（种子书源，确定性）
    func testBookSourceEdit() throws {
        relaunch(with: ["-uitest-seed-sources"])
        openSourceManagement()
        let row = app.cells.containing(.staticText, identifier: "UI源A").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "UI源A 未显示")
        app.staticTexts["UI源A"].tap() // 点击书名打开编辑器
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
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '版本'")).firstMatch.exists,
                      "版本号未显示")
    }

    // MARK: - 迁移功能（Phase 3）UI 测试

    /// 全文搜索：种子本地书缓存内容 → 关键词命中（确定性）
    func testFullTextSearch() throws {
        relaunch(with: ["-uitest-seed-reader"])
        let tab = app.tabBars.buttons["搜索"]
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
        tab.tap()
        let entry = app.buttons["全文搜索"]
        XCTAssertTrue(entry.waitForExistence(timeout: 5), "全文搜索入口缺失")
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
        XCTAssertTrue(app.staticTexts["登录信息已保存（v1 内存存储）"].waitForExistence(timeout: 5),
                      "登录提示未显示")
    }

    /// 配置中心：搜索线程数调整（确定性，UserDefaults 持久）
    func testConfigSettings() throws {
        openSettingsEntry("配置中心")
        XCTAssertTrue(app.navigationBars["配置中心"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.steppers.firstMatch.exists, "搜索线程数 Stepper 缺失")
        XCTAssertTrue(app.switches["启动时清理过期缓存"].exists, "缓存开关缺失")
        // 调整线程数（点击 + 增量）
        let steppers = app.steppers.firstMatch
        let plus = steppers.buttons["Increment"]
        XCTAssertTrue(plus.waitForExistence(timeout: 3), "增量按钮缺失")
        plus.tap()
        XCTAssertTrue(app.staticTexts["7"].exists, "线程数未更新")
    }

    /// 文件管理：种子文件显示（确定性）
    func testFileManage() throws {
        relaunch(with: ["-uitest-seed-misc"])
        openSettingsEntry("文件管理")
        XCTAssertTrue(app.navigationBars["文件管理"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["uitest.txt"].waitForExistence(timeout: 5), "种子文件未显示")
    }

    /// 欢迎页：首次启动显示 → 开始使用关闭（确定性）
    func testWelcomePage() throws {
        app.terminate()
        app.launchArguments = ["-uitest-reset"] // 不带 -uitest-no-welcome，且重置已清标志
        app.launch()
        XCTAssertTrue(app.staticTexts["欢迎使用 Legado"].waitForExistence(timeout: 10), "欢迎页未显示")
        app.buttons["开始使用"].tap()
        XCTAssertTrue(app.tabBars.buttons["书架"].waitForExistence(timeout: 5), "欢迎页未关闭")
    }

    // MARK: - 未覆盖功能（剩余 Activity）UI 测试

    /// RSS 源编辑：菜单添加 → 表单保存 → 列表出现（种子，确定性）
    func testRSSAddSource() throws {
        relaunch(with: ["-uitest-seed-rss"])
        openSettingsEntry("RSS 订阅")
        XCTAssertTrue(app.navigationBars["RSS 订阅"].waitForExistence(timeout: 5))
        let addMenu = app.buttons["添加"]
        XCTAssertTrue(addMenu.waitForExistence(timeout: 5))
        addMenu.tap()
        let addItem = app.buttons["添加 RSS 源"].firstMatch.exists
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
        let manageItem = app.buttons["书架管理"].firstMatch.exists ? app.buttons["书架管理"]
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
        let item = app.buttons["远程导入"].firstMatch.exists ? app.buttons["远程导入"]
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
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '已保存'")).firstMatch
            .waitForExistence(timeout: 5), "保存提示未显示")
    }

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
        XCTAssertTrue(app.buttons["play.circle.fill"].exists || app.buttons["pause.circle.fill"].exists,
                      "播放控制缺失")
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
        app.launchArguments = ["-uitest-reset", "-uitest-no-welcome",
                               "-uitest-deeplink", "legado://open?url=https://example.com"]
        app.launch()
        XCTAssertTrue(app.staticTexts["打开外部链接？"].waitForExistence(timeout: 10), "确认对话框未出现")
        let cancel = app.buttons["取消"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5), "取消按钮未找到")
        cancel.tap()
        XCTAssertFalse(app.staticTexts["打开外部链接？"].exists, "关闭后对话框未消失")
    }
}
