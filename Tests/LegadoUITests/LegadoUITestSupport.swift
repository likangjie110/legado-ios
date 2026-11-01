import XCTest

/// App UI 层自动化（XCUITest）。
/// 约定：每个测试以 `-uitest-reset` 启动 App（清空数据库与章节缓存），保证状态确定性。
/// 结构/本地流/阅读器（预置本地书）测试不依赖网络；两个 EndToEnd 测试走真实网络（书源 CDN + 多源搜索）。
final class LegadoUITests: XCTestCase {

    var app: XCUIApplication!

    /// 6.1 英文 UI 校对白名单：专有名词/特殊术语（en 下仍含 CJK 属合理），以及确定性种子用户数据（中文书名/作者/内容，非 UI 文案）。
    let englishCJKAllowlist: [String] = [
        // 语言选项 / 专有名词（en 下保留中文原样）
        "中文", "English",
        // 种子用户内容：中文书籍/书源/RSS/规则/章节/正文
        "UI测试书", "UI音频书", "UI漫画书", "UI视频书", "UI坏源书",
        "UI源A", "UI源B", "UI登录源", "UI测试RSS源",
        "消消乐听书",  // 内置真实书源名称（用户数据）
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
        app.launchArguments = ["-uitest-reset", "-uitest-no-welcome", "-AppleLanguages", "(zh-Hans)"]
        app.launch()
        // 托管 runner 冷启动明显慢于本地；Tab 栏是所有用例的公共入口。
        // 失败时输出元素树，便于区分「启动慢」与「停在欢迎/错误页」。
        XCTAssertTrue(
            app.tabBars.firstMatch.waitForExistence(timeout: 30),
            "Tab 栏未出现；app=\(app.debugDescription)")
    }

    // MARK: - 导航辅助

    /// 我的 Tab → 书源管理（滚动查找）
    func openSourceManagement() {
        let myTab = app.tabBars.buttons["我的"]
        XCTAssertTrue(myTab.waitForExistence(timeout: 30), "我的 Tab 未出现")
        myTab.tap()
        let text = app.staticTexts["书源管理"].firstMatch
        XCTAssertTrue(scrollUntilFound(text), "书源管理入口未出现")
        text.tap()
        XCTAssertTrue(app.navigationBars["书源管理"].waitForExistence(timeout: 5), "书源管理页未打开")
    }

    /// 我的 Tab → 指定设置入口（支持滚动查找）
    func openSettingsEntry(_ name: String) {
        let myTab = app.tabBars.buttons["我的"]
        XCTAssertTrue(myTab.waitForExistence(timeout: 30), "我的 Tab 未出现")
        myTab.tap()
        let text = app.staticTexts[name].firstMatch
        XCTAssertTrue(scrollUntilFound(text), "设置入口「\(name)」未出现")
        text.tap()
    }

    /// 以额外启动参数重新启动 App（种子数据）
    func relaunch(with extraArguments: [String]) {
        app.terminate()
        app.launchArguments = ["-uitest-reset", "-uitest-no-welcome", "-AppleLanguages", "(zh-Hans)"] + extraArguments
        app.launch()
    }

    /// 在列表中滚动直到元素出现（List 懒加载，折叠区外元素不在无障碍树）
    @discardableResult
    func scrollUntilFound(_ element: XCUIElement, maxSwipes: Int = 8) -> Bool {
        for _ in 0..<maxSwipes {
            if element.exists && element.isHittable { return true }
            app.swipeUp()
        }
        return element.exists
    }

    /// 等待元素可点击后点击（列表加载动画/冷启动期间元素存在但不可点）
    @discardableResult
    func tapWhenHittable(_ element: XCUIElement, timeout: TimeInterval = 15) -> Bool {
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
    func importViaNetworkMirrors() -> Bool {
        let mirrors = [
            "https://bitbucket.org/xiu2/yuedu/raw/master/shuyuan",
            "https://jsd.onmicrosoft.cn/gh/XIU2/Yuedu/shuyuan",
            "https://cdn.jsdmirror.com/gh/XIU2/Yuedu/shuyuan",
            "https://wget.la/https://raw.githubusercontent.com/XIU2/Yuedu/master/shuyuan",
            "https://ghfast.top/https://raw.githubusercontent.com/XIU2/Yuedu/master/shuyuan",
            "https://gh.catmak.name/https://raw.githubusercontent.com/XIU2/Yuedu/master/shuyuan",
            "https://cdn.gh-proxy.org/https://raw.githubusercontent.com/XIU2/Yuedu/master/shuyuan",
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
            dismissToast()  // 失败（或超时）：换下一个镜像
        }
        return false
    }

    /// 打开右上角 ⋮ 菜单并点击某项（SwiftUI Menu 项可能是 button 或 menuItem）
    func openMenuAndTap(_ item: String) {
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
    func toastMessage() -> String? {
        let toast = app.staticTexts["toastMessage"]
        guard toast.waitForExistence(timeout: 10) else { return nil }
        return toast.label
    }

    /// 非模态 toast 自动消失，无需点击；等待其消失避免残留遮挡后续操作
    func dismissToast() {
        let toast = app.staticTexts["toastMessage"]
        _ = toast.waitForNonExistence(timeout: 4)
    }

    /// 清空文本输入框并输入新文本：长按唤出编辑菜单 → 「全选」→ 输入（zh 全选 / en Select All；无菜单则逐字删除兜底）。
    func clearAndType(_ field: XCUIElement, _ text: String) {
        field.tap()
        field.press(forDuration: 1.0)
        let selectAll =
            app.menuItems["全选"].exists
            ? app.menuItems["全选"]
            : (app.buttons["全选"].exists
                ? app.buttons["全选"]
                : (app.menuItems["Select All"].exists ? app.menuItems["Select All"] : app.buttons["Select All"]))
        if selectAll.waitForExistence(timeout: 2) {
            selectAll.tap()
        } else {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 300))
        }
        field.typeText(text)
    }
}
