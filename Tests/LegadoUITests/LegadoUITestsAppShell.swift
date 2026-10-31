import XCTest

extension LegadoUITests {
    // MARK: - App 壳层稳定性（启动/深链/前后台）

    /// 深链选择 Tab：`legado://search` 启动后直接落在搜索 Tab。
    func testAppShellDeepLinkSelectsSearchTab() throws {
        relaunch(with: ["-uitest-deeplink", "legado://search"])
        let searchTab = app.tabBars.buttons["搜索"]
        XCTAssertTrue(searchTab.waitForExistence(timeout: 10), "Tab 栏未出现")
        XCTAssertTrue(searchTab.isSelected, "深链未切到搜索 Tab")
    }

    /// 深链 `legado://settings` 落在「我的」Tab（设置入口所在）。
    func testAppShellDeepLinkSelectsSettingsTab() throws {
        relaunch(with: ["-uitest-deeplink", "legado://settings"])
        let myTab = app.tabBars.buttons["我的"]
        XCTAssertTrue(myTab.waitForExistence(timeout: 10), "Tab 栏未出现")
        XCTAssertTrue(myTab.isSelected, "深链未切到我的 Tab")
    }

    /// 前后台切换不重置导航状态：在我的 Tab 退到后台再回前台，仍停留在我的 Tab。
    func testAppShellForegroundKeepsSelectedTab() throws {
        let myTab = app.tabBars.buttons["我的"]
        XCTAssertTrue(myTab.waitForExistence(timeout: 10), "Tab 栏未出现")
        myTab.tap()
        XCTAssertTrue(myTab.isSelected)

        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.tabBars.buttons["我的"].waitForExistence(timeout: 10), "回前台后 Tab 栏未恢复")
        XCTAssertTrue(app.tabBars.buttons["我的"].isSelected, "回前台后 Tab 选择被重置")
    }
}
