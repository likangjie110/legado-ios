import XCTest

extension LegadoUITests {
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
    func waitForLongText(timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            // 只取首个匹配元素，避免遍历时元素树变化导致读取已消失元素抛错。
            // 阅读器正文为 UITextView，RSS 正文为 WKWebView。
            let textView = app.textViews.firstMatch
            if textView.exists, let value = textView.value as? String, value.count > 20 {
                return true
            }
            let firstStatic = app.staticTexts.firstMatch
            if firstStatic.exists, firstStatic.label.count > 20 {
                return true
            }
            if app.webViews.firstMatch.exists {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(1))
        }
        return false
    }

}
