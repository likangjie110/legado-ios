import XCTest

extension LegadoUITests {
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
        XCTAssertTrue(
            app.buttons["https://bitbucket.org/xiu2/yuedu/raw/master/shuyuan"].firstMatch.exists,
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
        app.typeText(
            #"[{"bookSourceUrl":"https://uitest-a.com/c.json","bookSourceName":"UIA"},{"bookSourceUrl":"https://uitest-b.com/c.json","bookSourceName":"UIB"}]"#
        )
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
        let readButton =
            app.buttons["开始阅读"].firstMatch.exists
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
        let readButton =
            app.buttons["开始阅读"].firstMatch.exists
            ? app.buttons["开始阅读"].firstMatch
            : app.staticTexts["开始阅读"].firstMatch
        XCTAssertTrue(readButton.waitForExistence(timeout: 10), "详情页开始阅读按钮缺失")
        readButton.tap()

        // 5) 等正文加载完成（顶部工具栏默认隐藏，用正文出现确认；再给渲染一点时间）
        XCTAssertTrue(waitForLongText(timeout: 60), "阅读器未打开")
        sleep(2)
        XCTAssertGreaterThan(contentTextPixelRatio(), 0.01, "网络书首页为空白，正文像素占比过低")
    }

}
