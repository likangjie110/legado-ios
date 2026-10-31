import XCTest

extension LegadoUITests {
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
    func testWebDavInsecureHTTPRejected() throws {
        openSettingsEntry("WebDAV 同步")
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
        XCTAssertTrue(
            lookup.waitForExistence(timeout: 5) || speak.waitForExistence(timeout: 5),
            "长按未出现选词菜单")
    }

}
