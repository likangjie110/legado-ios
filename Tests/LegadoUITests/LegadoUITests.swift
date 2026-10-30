import XCTest

/// App UI 层自动化（XCUITest）。
/// 约定：每个测试以 `-uitest-reset` 启动 App（清空数据库与章节缓存），保证状态确定性。
/// 结构/本地流/阅读器（预置本地书）测试不依赖网络；两个 EndToEnd 测试走真实网络（书源 CDN + 多源搜索）。
final class LegadoUITests: XCTestCase {

    private var app: XCUIApplication!

    /// 6.1 英文 UI 校对白名单：专有名词/特殊术语（en 下仍含 CJK 属合理），以及确定性种子用户数据（中文书名/作者/内容，非 UI 文案）。
    private let englishCJKAllowlist: [String] = [
        // 语言选项 / 专有名词（en 下保留中文原样）
        "中文", "English",
        // 种子用户内容：中文书籍/书源/RSS/规则/章节/正文
        "UI测试书", "UI音频书", "UI漫画书", "UI视频书", "UI坏源书",
        "UI源A", "UI源B", "UI登录源", "UI测试RSS源",
        "消消乐听书", // 内置真实书源名称（用户数据）
        "组A源", "组B源", "无组源",
        "RSS测试文章",
        "测试作者", "第一章 测试", "第二章 测试",
        "第一章 音频", "第二章 音频", "第一章 漫画", "第二章 漫画", "第一章 视频", "第二章 视频",
        "演示音频书", "完美世界", "夜已深",
        "UI测试规则", "这是书签摘录内容", "这是第一篇文章的简介", "这是第二篇文章的简介",
        "缓存值", "已过期",
    ]

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uitest-reset", "-uitest-no-welcome"]
        app.launch()
    }

    func testDatabaseFailureShowsRetryWithoutWritableShelf() throws {
        relaunch(with: ["-uitest-database-failure"])
        let failure = app.staticTexts["无法打开阅读数据"]
        XCTAssertTrue(failure.waitForExistence(timeout: 10))
        XCTAssertFalse(app.tabBars.buttons["书架"].exists)
        app.buttons["重试"].tap()
        XCTAssertTrue(failure.waitForExistence(timeout: 5))
        XCTAssertFalse(app.tabBars.buttons["书架"].exists)
        app.terminate()
        app.launchArguments = ["-uitest-no-welcome"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["书架"].waitForExistence(timeout: 10))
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

    /// 清空文本输入框并输入新文本：长按唤出编辑菜单 → 「全选」→ 输入（zh 全选 / en Select All；无菜单则逐字删除兜底）。
    private func clearAndType(_ field: XCUIElement, _ text: String) {
        field.tap()
        field.press(forDuration: 1.0)
        let selectAll = app.menuItems["全选"].exists
            ? app.menuItems["全选"]
            : (app.buttons["全选"].exists ? app.buttons["全选"]
               : (app.menuItems["Select All"].exists ? app.menuItems["Select All"] : app.buttons["Select All"]))
        if selectAll.waitForExistence(timeout: 2) {
            selectAll.tap()
        } else {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 300))
        }
        field.typeText(text)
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

    /// 搜索端到端（真实网络）：网络导入 → 搜索 → 结果列表出现。
    /// 成功用例只断言成功路径：网络受限/书源失效时测试失败，
    /// 不再把「搜索失败/无结果」当作通过（失败提示的覆盖见 Core `WebBookSearchTests`）。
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

        // 3) 结果列表出现（多源搜索，最长 90s）
        let addButton = app.buttons["加入书架"].firstMatch
        XCTAssertTrue(addButton.waitForExistence(timeout: 90), "搜索结果未出现（网络受限或书源失效）")
    }

    /// 搜索 → 加入书架（行按钮可再点移除）→ 详情页状态同步 → 详情页移除
    func testSearchShelfToggleAndDetailState() throws {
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

        // 3) 结果行：加入书架 → 行按钮变「已在书架」；再点 → 恢复「加入书架」
        let addButton = app.buttons["加入书架"].firstMatch
        XCTAssertTrue(addButton.waitForExistence(timeout: 90), "搜索结果未出现加入书架")
        addButton.tap()
        XCTAssertTrue(app.buttons["已在书架"].firstMatch.waitForExistence(timeout: 5), "加入后行按钮未变为已在书架")
        let rowAdded = app.buttons["已在书架"].firstMatch
        rowAdded.tap()
        XCTAssertTrue(app.buttons["加入书架"].firstMatch.waitForExistence(timeout: 5), "行按钮再次点击未移出书架")

        // 4) 重新加入，打开详情页：详情应反映「已在书架」
        app.buttons["加入书架"].firstMatch.tap()
        XCTAssertTrue(app.buttons["已在书架"].firstMatch.waitForExistence(timeout: 5), "重新加入失败")
        app.staticTexts["完美世界"].firstMatch.tap()
        let readButton = app.buttons["开始阅读"].firstMatch.exists
            ? app.buttons["开始阅读"].firstMatch
            : app.staticTexts["开始阅读"].firstMatch
        XCTAssertTrue(readButton.waitForExistence(timeout: 10), "详情页未打开（开始阅读缺失）")
        XCTAssertTrue(app.buttons["已在书架"].waitForExistence(timeout: 5), "详情页未反映已在书架状态")

        // 5) 详情页点击「已在书架」→ 移出书架
        app.buttons["已在书架"].firstMatch.tap()
        XCTAssertTrue(app.buttons["加入书架"].waitForExistence(timeout: 5), "详情页移出书架失败")
    }

    /// 书详情页增强：封面模糊背景 + 底部操作菜单 + 目录区（网络书）
    func testBookDetailEnhancements() throws {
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

        let title = app.staticTexts["完美世界"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 90), "搜索结果未出现")
        title.tap()

        // 底部操作菜单
        XCTAssertTrue(app.buttons["开始阅读"].waitForExistence(timeout: 10), "开始阅读缺失")
        XCTAssertTrue(app.buttons["分享"].exists, "分享缺失")
        XCTAssertTrue(app.buttons["刷新"].exists, "刷新缺失")
        XCTAssertTrue(app.buttons["加入书架"].exists, "加入书架缺失")

        // 封面模糊背景（accessibility 标识）
        let blur = app.otherElements["封面模糊背景"].exists || app.staticTexts["封面模糊背景"].exists
        XCTAssertTrue(blur, "封面模糊背景缺失")

        // 目录区（网络拉取后出现，给足网络余量）
        let tocHeader = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '目录（前'")).firstMatch
        XCTAssertTrue(tocHeader.waitForExistence(timeout: 60), "目录区未出现")
        XCTAssertTrue(app.buttons["查看全部目录"].exists, "查看全部目录缺失")

        // 长按封面 → 全屏看原图
        let cover = app.descendants(matching: .any)["封面原图"].firstMatch
        XCTAssertTrue(cover.waitForExistence(timeout: 5), "详情页封面缺失")
        cover.press(forDuration: 1.0)
        XCTAssertTrue(app.buttons["关闭原图"].waitForExistence(timeout: 5), "长按封面未弹出原图")
        app.buttons["关闭原图"].tap()
        XCTAssertTrue(app.buttons["关闭原图"].waitForNonExistence(timeout: 4), "原图未关闭")
    }

    /// 网络书首次打开（无缓存）首页应渲染正文（像素检测，杜绝 UIPageViewController 首屏空白）
    func testNetworkBookFirstPageShowsText() throws {
        // 1) 网络导入书源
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

        // 3) 打开第一个结果详情（点书名文本，避开行内加入书架按钮）
        let titleText = app.staticTexts["完美世界"].firstMatch
        XCTAssertTrue(titleText.waitForExistence(timeout: 90), "搜索结果未出现")
        titleText.tap()

        // 4) 开始阅读（无缓存网络书；「开始阅读」仅详情页存在）
        let readButton = app.buttons["开始阅读"].firstMatch.exists
            ? app.buttons["开始阅读"].firstMatch
            : app.staticTexts["开始阅读"].firstMatch
        XCTAssertTrue(readButton.waitForExistence(timeout: 10), "详情页开始阅读按钮缺失")
        readButton.tap()

        // 5) 等正文加载完成（顶部工具栏默认隐藏，用正文出现确认；再给渲染一点时间）
        XCTAssertTrue(waitForLongText(timeout: 60), "阅读器未打开")
        sleep(2)
        XCTAssertGreaterThan(contentTextPixelRatio(), 0.01, "网络书首页为空白，正文像素占比过低")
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

    /// 轮询直到出现长度 > 20 的 staticText / textView（正文，最多等待 wait 秒）
    /// 注：阅读器正文为 UITextView（SelectablePageView），XCUITest 中暴露为 textView 而非 staticText。
    /// RSS 正文为 WKWebView，正文断言单独用 webViews.firstMatch（此处不查 web 子树，避免快照崩溃）。
    private func waitForLongText(timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let longStatic = app.staticTexts.allElementsBoundByIndex.contains { $0.label.count > 20 }
            let longText = app.textViews.allElementsBoundByIndex.contains {
                ($0.value as? String)?.count ?? 0 > 20
            }
            if longStatic || longText {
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
        relaunch(with: [])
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
        XCTAssertTrue(app.switches["允许 HTTP 明文连接"].exists, "明文 HTTP 开关缺失")
    }

    /// Share 收件箱：主 App 前台消费 App Group 任务文件并入库
    func testShareImportInboxConsumption() throws {
        relaunch(with: ["-uitest-seed-share"])
        openSettingsEntry("书源管理")
        XCTAssertTrue(app.staticTexts["分享源"].waitForExistence(timeout: 10), "Share 收件箱内容未导入")
    }

    /// WebDAV 传输安全：http:// 地址默认在发请求前被拒绝（Basic 凭证不明文传输）
    func testWebDavInsecureHTTPRejected() throws {        openSettingsEntry("WebDAV 同步")
        XCTAssertTrue(app.navigationBars["WebDAV"].waitForExistence(timeout: 5))
        let address = app.textFields["WebDAV 地址（https://…）"]
        XCTAssertTrue(address.waitForExistence(timeout: 5), "地址输入框缺失")
        clearAndType(address, "http://dav.example.com")
        XCTAssertEqual(address.value as? String, "http://dav.example.com")
        app.buttons["测试连接"].tap()
        let message = app.staticTexts.matching(NSPredicate(format: "label CONTAINS '不安全'")).firstMatch
        XCTAssertTrue(scrollUntilFound(message, maxSwipes: 6), "明文 HTTP 未在发请求前被拒绝")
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
        // 鉴权：设置页应展示访问令牌与复制令牌入口
        XCTAssertTrue(app.staticTexts["访问令牌"].waitForExistence(timeout: 5), "访问令牌行缺失")
        XCTAssertTrue(app.buttons["复制令牌"].exists, "复制令牌按钮缺失")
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
        XCTAssertTrue(waitForLongText(timeout: 10), "阅读器未打开")
        revealReaderChrome()

        // 底部图标栏：目录/听书/Aa（随中央唤出）
        XCTAssertTrue(app.buttons["目录"].waitForExistence(timeout: 10), "目录按钮未随菜单唤出")
        XCTAssertTrue(app.buttons["听书"].exists, "听书按钮缺失")
        XCTAssertTrue(app.buttons["Aa"].exists, "Aa 设置按钮缺失")

        // 阅读设置面板（底部 Aa 打开）
        app.buttons["Aa"].tap()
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

    /// 阅读器：长按正文出现选词菜单（查词/朗读选中/复制）（种子，确定性）
    func testReaderWordSelectionMenu() throws {
        relaunch(with: ["-uitest-seed-reader"])
        let bookshelf = app.tabBars.buttons["书架"]
        XCTAssertTrue(bookshelf.waitForExistence(timeout: 10))
        bookshelf.tap()
        let bookRow = app.cells.containing(.staticText, identifier: "UI测试书").firstMatch
        XCTAssertTrue(bookRow.waitForExistence(timeout: 10), "预置书未出现在书架")
        XCTAssertTrue(tapWhenHittable(bookRow), "书架书行不可点击")
        XCTAssertTrue(waitForLongText(timeout: 10), "阅读器未打开")

        // 选词视图（UITextView）存在；长按正文中心触发编辑/选词菜单
        let textView = app.textViews.firstMatch
        XCTAssertTrue(textView.waitForExistence(timeout: 5), "选词视图不存在")
        let coord = textView.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4))
        coord.press(forDuration: 1.2)

        // 自定义菜单项：查词 / 朗读选中（XCUITest 可能暴露为 menuItem 或 button）
        let lookup = app.menuItems["查词"].firstMatch.exists ? app.menuItems["查词"].firstMatch : app.buttons["查词"].firstMatch
        let speak = app.menuItems["朗读选中"].firstMatch.exists ? app.menuItems["朗读选中"].firstMatch : app.buttons["朗读选中"].firstMatch
        XCTAssertTrue(lookup.waitForExistence(timeout: 5) || speak.waitForExistence(timeout: 5),
                      "长按未出现选词菜单")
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
        XCTAssertTrue(app.buttons["播放倍速"].waitForExistence(timeout: 5), "倍速控件缺失")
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

        // 点击"开始阅读"应导航到阅读器（详情页元素消失；阅读器呈现正文或错误态任一）
        app.buttons["开始阅读"].firstMatch.tap()
        XCTAssertTrue(app.buttons["加入书架"].waitForNonExistence(timeout: 10),
                      "点击开始阅读未发生导航（详情页仍在）")
        // 顶部工具栏默认隐藏，用正文出现 / 重试 / 重新加载任一状态确认阅读器就绪
        let readerReady = waitForLongText(timeout: 15)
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
        let entry = app.menuItems["全文搜索"].firstMatch.exists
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
        XCTAssertTrue(app.staticTexts["已保存登录信息（未设置 Cookie）"].waitForExistence(timeout: 5),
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
        XCTAssertTrue(app.staticTexts["Mock 书源登录页"].waitForExistence(timeout: 12),
                      "登录页 WebView 未出现")
        // 登录表单可交互（用户名 / 验证码输入框 + 登录按钮）
        XCTAssertTrue(app.textFields["用户名"].exists, "登录页用户名输入框缺失")
        XCTAssertTrue(app.buttons["登录"].exists, "登录页登录按钮缺失")
        //「完成登录（抓取 Cookie）」按钮存在
        let finish = app.buttons["完成登录（抓取 Cookie）"]
        XCTAssertTrue(finish.waitForExistence(timeout: 5), "完成登录按钮缺失")
        finish.tap()
        // file:// 页无 HTTP Cookie → 抓取为空 → 落空态提示（消息在表单下方，需滚动）
        XCTAssertTrue(scrollUntilFound(app.staticTexts["已保存登录信息（未设置 Cookie）"], maxSwipes: 8),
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

    /// S4 语言切换：`-app_language en` 首启写持久域 AppleLanguages，二次启动读英文 → 断言英文 Tab 与入口文案
    func testEnglishLanguageSwitch() throws {
        // 首次启动：写入 app_language/AppleLanguages（en）
        app.launchArguments = ["-uitest-no-welcome", "-app_language", "en"]
        app.launch()
        app.terminate()
        // 二次启动：按持久域 AppleLanguages=en 解析
        app.launchArguments = ["-uitest-no-welcome"]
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
    private func relaunchEnglish(_ seeds: [String]) {
        app.terminate()
        app.launchArguments = ["-uitest-no-welcome", "-app_language", "en"] + seeds
        app.launch()
        app.terminate()
        app.launchArguments = ["-uitest-no-welcome"]
        app.launch()
    }

    /// 用英文 label 打开「我的」下的设置入口（滚动查找）。
    private func openEnSettings(_ englishLabel: String) {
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
                && { seen.insert(label); return true }()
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
    private func waitForNav(_ title: String) {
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
                    || app.buttons.matching(pred).firstMatch.exists {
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
        XCTAssertTrue(placeholder.contains(expected),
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

    /// 文件管理：种子文件显示（确定性）
    func testFileManage() throws {
        relaunch(with: ["-uitest-seed-misc"])
        openSettingsEntry("文件管理")
        XCTAssertTrue(app.navigationBars["文件管理"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["uitest.txt"].waitForExistence(timeout: 5), "种子文件未显示")
    }

    /// 首启流程：隐私协议 → 同意 → 欢迎页 → 开始使用（确定性）
    func testWelcomePage() throws {
        app.terminate()
        app.launchArguments = ["-uitest-reset"] // 无 -uitest-no-welcome：隐私协议 → 欢迎页
        app.launch()
        XCTAssertTrue(app.navigationBars["隐私与免责声明"].waitForExistence(timeout: 10), "隐私协议未显示")
        app.buttons["同意并继续"].tap()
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
        app.launchArguments = ["-uitest-reset", "-uitest-no-welcome",
                               "-uitest-deeplink", "legado://open?url=https://example.com"]
        app.launch()
        XCTAssertTrue(app.staticTexts["打开外部链接？"].waitForExistence(timeout: 10), "确认对话框未出现")
        let cancel = app.buttons["取消"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5), "取消按钮未找到")
        cancel.tap()
        XCTAssertFalse(app.staticTexts["打开外部链接？"].exists, "关闭后对话框未消失")
    }

    // MARK: - 2026-08-12 新功能回归（确定性：seed 本地书）

    /// 打开 seed 阅读器，返回已进入阅读器的状态（复用）
    @discardableResult
    private func openSeededReader() -> Bool {
        let bookshelf = app.tabBars.buttons["书架"]
        guard bookshelf.waitForExistence(timeout: 10) else { return false }
        bookshelf.tap()
        let row = app.cells.containing(.staticText, identifier: "UI测试书").firstMatch
        guard tapWhenHittable(row) else { return false }
        // 顶部工具栏默认隐藏，改用正文出现确认已进入阅读器
        return waitForLongText(timeout: 10)
    }

    /// 点中区唤出顶部/底部菜单（顶部工具栏默认隐藏）
    private func revealReaderChrome() {
        let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42))
        center.tap()
    }

    /// 取最长正文 staticText 的 label（正文变化检测）
    private func longestTextLabel() -> String {
        var best = ""
        for el in app.staticTexts.allElementsBoundByIndex {
            if el.label.count > best.count { best = el.label }
        }
        // 正文为 UITextView（SelectablePageView）：XCUITest 中 value 即文本，需一并参与比较
        for el in app.textViews.allElementsBoundByIndex {
            if let v = el.value as? String, v.count > best.count { best = v }
        }
        return best
    }

    /// 轮询直到最长正文 label 变化（超时返回 false）
    private func waitForBodyChange(from old: String, timeout: TimeInterval = 8) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if longestTextLabel() != old { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        return false
    }

    /// 取「x/y 单位」中的 y（末段数字）
    private func lastSlashNumber(in text: String) -> Int {
        let last = text.split(separator: "/").last ?? ""
        return Int(last.filter(\.isNumber)) ?? 0
    }

    /// 正文区暗像素占比：用于检测首页是否渲染出文字（空白页 ≈ 0）
    private func contentTextPixelRatio() -> CGFloat {
        let shot = XCUIScreen.main.screenshot()
        guard let cg = shot.image.cgImage else { return 0 }
        let w = cg.width, h = cg.height
        let rect = CGRect(x: 0, y: Int(Double(h) * 0.15), width: w, height: Int(Double(h) * 0.6))
        guard let crop = cg.cropping(to: rect) else { return 0 }
        let cw = crop.width, ch = crop.height
        guard let ctx = CGContext(data: nil, width: cw, height: ch, bitsPerComponent: 8,
                                  bytesPerRow: cw * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let ptr = ctx.data else { return 0 }
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: cw, height: ch))
        let bytes = ptr.assumingMemoryBound(to: UInt8.self)
        var dark = 0
        var total = 0
        for y in stride(from: 0, to: ch, by: 3) {
            for x in stride(from: 0, to: cw, by: 3) {
                let i = (y * cw + x) * 4
                if Int(bytes[i]) + Int(bytes[i + 1]) + Int(bytes[i + 2]) < 150 { dark += 1 }
                total += 1
            }
        }
        return CGFloat(dark) / CGFloat(max(total, 1))
    }

    /// 点击区 + 进度条：中区展开（slider 出现）、右区翻页/切章（正文变化）
    func testReaderTapZonesAndProgress() throws {
        relaunch(with: ["-uitest-seed-reader"])
        XCTAssertTrue(openSeededReader(), "阅读器未打开")
        XCTAssertTrue(waitForLongText(timeout: 10), "正文未显示")

        // 中区点击 → 展开进度条（slider）
        let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42))
        center.tap()
        XCTAssertTrue(app.sliders.firstMatch.waitForExistence(timeout: 4), "中区点击未展开进度条")
        // 再次点击中区 → 收起进度条（修复：chrome 展开后点正文可隐藏）
        center.tap()
        XCTAssertTrue(app.sliders.firstMatch.waitForNonExistence(timeout: 4), "再次点击中区未收起进度条")
        // 重新展开，再用关闭按钮关闭（保留原有关闭路径覆盖）
        center.tap()
        XCTAssertTrue(app.sliders.firstMatch.waitForExistence(timeout: 4), "重新展开进度条失败")
        let closeBtn = app.buttons["关闭"].firstMatch
        if closeBtn.exists { closeBtn.tap() }

        // 右区点击 → 下一页/下一章 → 正文变化
        let bodyBefore = longestTextLabel()
        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
        right.tap()
        XCTAssertTrue(waitForBodyChange(from: bodyBefore), "右区点击未翻页/切章")
    }

    /// 按页进度显示全书页数：切换到按章后对比，全书页数应大于本章页数
    func testReaderWholeBookPages() throws {
        relaunch(with: ["-uitest-seed-reader"])
        XCTAssertTrue(openSeededReader(), "阅读器未打开")
        XCTAssertTrue(waitForLongText(timeout: 10), "正文未显示")

        let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42))
        center.tap()
        XCTAssertTrue(app.sliders.firstMatch.waitForExistence(timeout: 4), "中区点击未展开进度条")

        // 显式选中「按页」→ 标签「X/全书页数 页」
        let pageSeg: XCUIElement
        if app.segmentedControls.buttons["按页"].exists {
            pageSeg = app.segmentedControls.buttons["按页"]
        } else {
            pageSeg = app.buttons["按页"]
        }
        XCTAssertTrue(pageSeg.waitForExistence(timeout: 4), "按页切换项缺失")
        pageSeg.tap()

        let pageLabel = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS '页' AND label CONTAINS '/'")).firstMatch
        XCTAssertTrue(pageLabel.waitForExistence(timeout: 4), "按页进度标签缺失")
        let totalBookPages = lastSlashNumber(in: pageLabel.label)

        // 切到按章：标签「1/2 章 · X/本章页数」
        let chapterSeg: XCUIElement
        if app.segmentedControls.buttons["按章"].exists {
            chapterSeg = app.segmentedControls.buttons["按章"]
        } else {
            chapterSeg = app.buttons["按章"]
        }
        XCTAssertTrue(chapterSeg.waitForExistence(timeout: 4), "按章切换项缺失")
        chapterSeg.tap()

        let chapterLabel = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS '章' AND label CONTAINS '/'")).firstMatch
        XCTAssertTrue(chapterLabel.waitForExistence(timeout: 4), "按章进度标签缺失")
        let chapterPages = lastSlashNumber(in: chapterLabel.label)

        XCTAssertGreaterThan(totalBookPages, chapterPages, "按页应显示全书页数，不应等于本章页数")
    }

    /// 覆盖翻页：设置切到「覆盖」后，右区点击仍可翻页（正文变化）
    func testReaderCoverPageMode() throws {
        relaunch(with: ["-uitest-seed-reader"])
        XCTAssertTrue(openSeededReader(), "阅读器未打开")
        revealReaderChrome()

        // 打开设置 → 选择「覆盖」翻页动画
        app.buttons["Aa"].tap()
        XCTAssertTrue(app.navigationBars["阅读设置"].waitForExistence(timeout: 5), "设置面板未打开")
        let cover = app.buttons["覆盖"].firstMatch
        for _ in 0..<3 where !cover.exists {
            app.swipeUp()
        }
        XCTAssertTrue(cover.waitForExistence(timeout: 5), "覆盖翻页选项缺失")
        cover.tap()
        app.buttons["完成"].tap()
        XCTAssertTrue(app.navigationBars["阅读设置"].waitForNonExistence(timeout: 5), "设置面板未关闭")

        // 关闭设置后 chrome 仍展开，先点中区收起，避免右区点击被「收起 chrome」吃掉
        revealReaderChrome()
        // 右区点击 → 覆盖翻页 → 正文变化
        let before = longestTextLabel()
        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
        right.tap()
        XCTAssertTrue(waitForBodyChange(from: before), "覆盖模式下右区点击未翻页")
    }

    /// 无动画翻页：设置切「无动画」后右区点击仍翻页（正文变化）
    func testReaderNoAnimationPageMode() throws {
        relaunch(with: ["-uitest-seed-reader"])
        XCTAssertTrue(openSeededReader(), "阅读器未打开")
        revealReaderChrome()

        app.buttons["Aa"].tap()
        XCTAssertTrue(app.navigationBars["阅读设置"].waitForExistence(timeout: 5), "设置面板未打开")
        let noAnim = app.buttons["无动画"].firstMatch
        for _ in 0..<3 where !noAnim.exists { app.swipeUp() }
        XCTAssertTrue(noAnim.waitForExistence(timeout: 5), "无动画选项缺失")
        noAnim.tap()
        app.buttons["完成"].tap()
        XCTAssertTrue(app.navigationBars["阅读设置"].waitForNonExistence(timeout: 5), "设置面板未关闭")

        revealReaderChrome()  // 收起 chrome
        let before = longestTextLabel()
        let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
        right.tap()
        XCTAssertTrue(waitForBodyChange(from: before), "无动画模式下右区点击未翻页")
    }

    func testReaderScrollFeedTracksVisibleChapterInBothDirections() throws {
        relaunch(with: ["-uitest-seed-reader", "-uitest-reader-long-feed", "-reader_page_mode", "1"])
        XCTAssertTrue(openSeededReader(), "滚动阅读器未打开")
        revealReaderChrome()
        let first = app.staticTexts["1/2 章 · 滚动"]
        let second = app.staticTexts["2/2 章 · 滚动"]
        XCTAssertTrue(first.waitForExistence(timeout: 5), "预取不能提前改变当前章节")
        let scroll = app.scrollViews.firstMatch
        XCTAssertTrue(scroll.exists)
        for _ in 0..<10 where !second.exists { scroll.swipeUp() }
        XCTAssertTrue(second.waitForExistence(timeout: 5), "滚动到第二章后进度应同步")
        for _ in 0..<10 where !first.exists { scroll.swipeDown() }
        XCTAssertTrue(first.waitForExistence(timeout: 5), "回滚到第一章应恢复其正文身份")
    }

    /// TTS 朗读控制条：听书起播后出现「上一段/下一段」
    func testReaderTTSControls() throws {
        relaunch(with: ["-uitest-seed-reader"])
        XCTAssertTrue(openSeededReader(), "阅读器未打开")
        revealReaderChrome()

        let listen = app.buttons["听书"]
        XCTAssertTrue(listen.waitForExistence(timeout: 5), "听书按钮缺失")
        listen.tap()
        XCTAssertTrue(app.buttons["上一段"].waitForExistence(timeout: 5), "上一段按钮未出现")
        XCTAssertTrue(app.buttons["下一段"].exists, "下一段按钮未出现")
    }

    /// 自动翻页：▶ 开始 → 徽标出现 → 停止 → 徽标消失
    func testReaderAutoPage() throws {
        relaunch(with: ["-uitest-seed-reader"])
        XCTAssertTrue(openSeededReader(), "阅读器未打开")
        revealReaderChrome()

        let auto = app.buttons["自动"]
        XCTAssertTrue(auto.waitForExistence(timeout: 5), "自动翻页按钮缺失")
        auto.tap()
        let badge = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '自动翻页'")).firstMatch
        XCTAssertTrue(badge.waitForExistence(timeout: 5), "自动翻页徽标未出现")

        let stop = app.buttons["停自动"]
        XCTAssertTrue(stop.waitForExistence(timeout: 5), "停止按钮缺失")
        stop.tap()
        XCTAssertTrue(badge.waitForNonExistence(timeout: 4), "停止后徽标仍在")
    }

    /// 繁简转换：更多 → 繁简 → 简→繁 → 正文出现繁体字
    func testReaderChineseConvert() throws {
        relaunch(with: ["-uitest-seed-reader"])
        XCTAssertTrue(openSeededReader(), "阅读器未打开")
        XCTAssertTrue(waitForLongText(timeout: 10), "正文未显示")
        revealReaderChrome()

        let more = app.buttons["更多"]
        XCTAssertTrue(more.waitForExistence(timeout: 5), "更多菜单缺失")
        more.tap()
        let s2t = app.buttons["繁简 · 简→繁"].firstMatch.exists
            ? app.buttons["繁简 · 简→繁"].firstMatch
            : app.menuItems["繁简 · 简→繁"].firstMatch
        XCTAssertTrue(s2t.waitForExistence(timeout: 4), "简→繁 菜单项缺失")
        s2t.tap()

        // 正文应出现繁体（宁静→寧靜 / 测试→測試 / 万→萬）
        XCTAssertTrue(waitForLongText(timeout: 5), "转换后正文消失")
        let tradFound = app.staticTexts.allElementsBoundByIndex.contains {
            $0.label.contains("寧") || $0.label.contains("測") || $0.label.contains("萬")
        }
        XCTAssertTrue(tradFound, "简→繁 后未出现繁体字")
    }

    /// 目录书签 Tab：添加书签 → 长按 → 编辑对话框 → 保存
    func testTOCBookmarkEdit() throws {
        relaunch(with: ["-uitest-seed-reader", "-uitest-seed-misc"])
        XCTAssertTrue(openSeededReader(), "阅读器未打开")
        revealReaderChrome()

        // 添加书签（更多菜单）
        let more = app.buttons["更多"]
        XCTAssertTrue(more.waitForExistence(timeout: 5))
        more.tap()
        let addBm = app.buttons["添加书签"].firstMatch.exists
            ? app.buttons["添加书签"].firstMatch
            : app.menuItems["添加书签"].firstMatch
        XCTAssertTrue(addBm.waitForExistence(timeout: 4), "添加书签菜单项缺失")
        addBm.tap()

        // B7：添加书签 → 编辑框 → 保存入库
        XCTAssertTrue(app.navigationBars["编辑书签"].waitForExistence(timeout: 5), "添加书签未弹出编辑框")
        app.buttons["保存"].tap()
        XCTAssertTrue(app.navigationBars["编辑书签"].waitForNonExistence(timeout: 5), "保存后未关闭编辑框")

        // 目录 → 书签 Tab
        app.buttons["目录"].tap()
        let bmTab = app.buttons["书签（2）"].firstMatch.exists
            ? app.buttons["书签（2）"].firstMatch
            : app.buttons.matching(NSPredicate(format: "label BEGINSWITH '书签（'")).firstMatch
        XCTAssertTrue(bmTab.waitForExistence(timeout: 5), "书签 Tab 缺失")
        bmTab.tap()

        // 长按书签行 → 编辑书签
        let bmRow = app.cells.containing(.staticText, identifier: "第一章 测试").firstMatch
        XCTAssertTrue(bmRow.waitForExistence(timeout: 5), "书签行未显示")
        bmRow.press(forDuration: 1.0)
        let edit = app.buttons["编辑书签"].firstMatch.exists
            ? app.buttons["编辑书签"].firstMatch
            : app.menuItems["编辑书签"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 4), "编辑书签菜单项缺失")
        edit.tap()
        XCTAssertTrue(app.navigationBars["编辑书签"].waitForExistence(timeout: 5), "编辑对话框未打开")
        let save = app.buttons["保存"]
        XCTAssertTrue(save.exists, "保存按钮缺失")
        save.tap()
        XCTAssertTrue(app.navigationBars["编辑书签"].waitForNonExistence(timeout: 5), "保存后未关闭对话框")
    }

    /// 书架长按 → 查看详情 sheet
    func testBookshelfLongPressDetail() throws {
        relaunch(with: ["-uitest-seed-reader"])
        let bookshelf = app.tabBars.buttons["书架"]
        XCTAssertTrue(bookshelf.waitForExistence(timeout: 10))
        bookshelf.tap()
        let row = app.cells.containing(.staticText, identifier: "UI测试书").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "书行未显示")
        row.press(forDuration: 1.0)
        let detail = app.buttons["查看详情"].firstMatch.exists
            ? app.buttons["查看详情"].firstMatch
            : app.menuItems["查看详情"].firstMatch
        XCTAssertTrue(detail.waitForExistence(timeout: 4), "长按菜单未出现")
        detail.tap()
        XCTAssertTrue(app.buttons["关闭"].waitForExistence(timeout: 5), "详情 sheet 未打开")
        XCTAssertTrue(app.buttons["继续阅读"].exists, "详情缺继续阅读按钮")
        app.buttons["关闭"].tap()
        XCTAssertTrue(app.buttons["关闭"].waitForNonExistence(timeout: 4), "详情 sheet 未关闭")
    }

    /// 书架导入菜单新项：网址导入 sheet + 导出/导入书架 JSON 入口
    func testBookshelfImportMenuNewEntries() throws {
        relaunch(with: ["-uitest-seed-reader"])
        let bookshelf = app.tabBars.buttons["书架"]
        XCTAssertTrue(bookshelf.waitForExistence(timeout: 10))
        bookshelf.tap()
        let menu = app.buttons["导入"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "导入菜单缺失")
        menu.tap()

        for label in ["网址导入", "导出书架 JSON", "导入书架 JSON"] {
            let item = app.buttons[label].firstMatch.exists
                ? app.buttons[label].firstMatch
                : app.menuItems[label].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 4), "菜单项「\(label)」缺失")
        }

        let urlItem = app.buttons["网址导入"].firstMatch.exists
            ? app.buttons["网址导入"].firstMatch
            : app.menuItems["网址导入"].firstMatch
        urlItem.tap()
        XCTAssertTrue(app.navigationBars["网址导入"].waitForExistence(timeout: 5), "网址导入 sheet 未打开")
        XCTAssertTrue(app.buttons["导入并加入书架"].exists, "导入按钮缺失")
    }

    /// 书架顶栏补全：搜索框 + 更新目录/缓存管理菜单项 + 未读角标
    func testBookshelfTopMenuEntries() throws {
        relaunch(with: ["-uitest-seed-reader"])
        let bookshelf = app.tabBars.buttons["书架"]
        XCTAssertTrue(bookshelf.waitForExistence(timeout: 10))
        bookshelf.tap()

        // 书架内搜索框
        XCTAssertTrue(app.searchFields["搜索书架"].waitForExistence(timeout: 5), "书架搜索框缺失")

        // 未读角标（seed 书 totalChapterNum=2, durChapterIndex=0 → 未读 1）
        XCTAssertTrue(app.staticTexts["未读 1"].waitForExistence(timeout: 5), "未读角标缺失")

        // 导入菜单新增项
        let menu = app.buttons["导入"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5), "导入菜单缺失")
        menu.tap()
        XCTAssertTrue(app.buttons["更新目录"].waitForExistence(timeout: 5), "更新目录菜单项缺失")
        XCTAssertTrue(app.buttons["缓存管理"].exists, "缓存管理菜单项缺失")
    }
}
