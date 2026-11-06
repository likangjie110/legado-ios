import XCTest

extension LegadoUITests {
    // MARK: - 2026-08-12 新功能回归（确定性：seed 本地书）

    /// 打开 seed 阅读器，返回已进入阅读器的状态（复用）
    @discardableResult
    private func openSeededReader() -> Bool {
        let bookshelf = app.tabBars.buttons["书架"]
        guard bookshelf.waitForExistence(timeout: 10) else { return false }
        bookshelf.tap()
        let row = app.cells.containing(.staticText, identifier: "UI测试书").firstMatch
        guard tapWhenHittable(row) else { return false }
        // 分页模式正文是 UITextView；滚动模式正文是 ScrollView 内的 SwiftUI Text
        if waitForLongText(timeout: 10) { return true }
        return app.scrollViews.firstMatch.waitForExistence(timeout: 5)
    }

    /// 点中区唤出顶部/底部菜单（顶部工具栏默认隐藏）
    func revealReaderChrome() {
        let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42))
        center.tap()
    }

    /// 设置面板关闭后 chrome 的可见状态不稳定：仅在 chrome 显示时点中区收起，
    /// 否则一次「右区点击」会先被 showChrome 分支吞掉，表现为翻页失败。
    private func collapseReaderChromeIfNeeded() {
        let chrome = app.buttons["Aa"]
        for _ in 0..<3 where chrome.exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42)).tap()
            _ = chrome.waitForNonExistence(timeout: 2)
        }
    }

    /// 取最长正文 staticText 的 label（正文变化检测）
    private func longestTextLabel() -> String {
        // 只读首个元素，避免慢 runner 上遍历元素树时读取已消失元素抛错。
        var best = ""
        let firstStatic = app.staticTexts.firstMatch
        if firstStatic.exists {
            best = firstStatic.label
        }
        let textView = app.textViews.firstMatch
        if textView.exists, let v = textView.value as? String, v.count > best.count {
            best = v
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
    func contentTextPixelRatio() -> CGFloat {
        let shot = XCUIScreen.main.screenshot()
        guard let cg = shot.image.cgImage else { return 0 }
        let w = cg.width
        let h = cg.height
        let rect = CGRect(x: 0, y: Int(Double(h) * 0.15), width: w, height: Int(Double(h) * 0.6))
        guard let crop = cg.cropping(to: rect) else { return 0 }
        let cw = crop.width
        let ch = crop.height
        guard
            let ctx = CGContext(
                data: nil, width: cw, height: ch, bitsPerComponent: 8,
                bytesPerRow: cw * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let ptr = ctx.data
        else { return 0 }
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
            NSPredicate(format: "label CONTAINS '页' AND label CONTAINS '/'")
        ).firstMatch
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
            NSPredicate(format: "label CONTAINS '章' AND label CONTAINS '/'")
        ).firstMatch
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

        // 关闭设置后 chrome 可能仍展开；仅在显示时收起，避免右区点击被「收起 chrome」吃掉
        collapseReaderChromeIfNeeded()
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

        collapseReaderChromeIfNeeded()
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
        let s2t =
            app.buttons["繁简 · 简→繁"].firstMatch.exists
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
        let addBm =
            app.buttons["添加书签"].firstMatch.exists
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
        let bmTab =
            app.buttons["书签（2）"].firstMatch.exists
            ? app.buttons["书签（2）"].firstMatch
            : app.buttons.matching(NSPredicate(format: "label BEGINSWITH '书签（'")).firstMatch
        XCTAssertTrue(bmTab.waitForExistence(timeout: 5), "书签 Tab 缺失")
        bmTab.tap()

        // 长按书签行 → 编辑书签
        let bmRow = app.cells.containing(.staticText, identifier: "第一章 测试").firstMatch
        XCTAssertTrue(bmRow.waitForExistence(timeout: 5), "书签行未显示")
        bmRow.press(forDuration: 1.0)
        let edit =
            app.buttons["编辑书签"].firstMatch.exists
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
        let detail =
            app.buttons["查看详情"].firstMatch.exists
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
            let item =
                app.buttons[label].firstMatch.exists
                ? app.buttons[label].firstMatch
                : app.menuItems[label].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 4), "菜单项「\(label)」缺失")
        }

        let urlItem =
            app.buttons["网址导入"].firstMatch.exists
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
