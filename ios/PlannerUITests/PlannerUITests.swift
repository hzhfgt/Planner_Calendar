import XCTest
import Vision

final class PlannerUITests: XCTestCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        continueAfterFailure = false
        #if !targetEnvironment(simulator)
        throw XCTSkip("Run on a simulator, not on a personal planner.")
        #endif
    }

    @MainActor
    func testNativePlannerRowsRespondAcrossTheirFullWidth() {
        let app = XCUIApplication()
        app.launch()
        for (name, destination) in [("今日例行", "往日例行"), ("近期待办", "待办历史")] {
            let row = app.buttons[name].firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            XCTAssertGreaterThanOrEqual(row.frame.height.rounded(), 44)
            // Tap the empty area beside the title, not the glyphs.
            row.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
            XCTAssertTrue(app.buttons[destination].waitForExistence(timeout: 3), name)
            app.navigationBars.buttons.firstMatch.tap()
        }
    }

    @MainActor
    func testHealthReturnsToTodayOnReopen() {
        let app = XCUIApplication()
        app.launch()
        app.tabBars.buttons["健康"].tap()
        let decline = app.buttons["UIA.Health.DoNotAllow.Button"]
        if decline.waitForExistence(timeout: 3) {
            decline.tap()
        }
        XCTAssertTrue(app.staticTexts["今日饮食"].waitForExistence(timeout: 10))
        app.buttons["前一天"].tap()
        XCTAssertTrue(app.staticTexts["当日饮食"].waitForExistence(timeout: 2))

        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.staticTexts["今日饮食"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["后一天"].isEnabled)

        // The tab may be offscreen when the new session begins.
        app.buttons["前一天"].tap()
        app.tabBars.buttons["规划"].tap()
        XCUIDevice.shared.press(.home)
        app.activate()
        let healthTab = app.tabBars.buttons["健康"]
        XCTAssertTrue(healthTab.wait(for: \.isHittable, toEqual: true, timeout: 3))
        healthTab.tap()
        XCTAssertTrue(app.staticTexts["今日饮食"].waitForExistence(timeout: 3))

        // Reset the dashboard, not the date of an unfinished entry.
        app.buttons["前一天"].tap()
        app.buttons["healthLogWeightButton"].tap()
        let yesterday = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "昨天 · ")).firstMatch
        XCTAssertTrue(yesterday.waitForExistence(timeout: 3))
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(yesterday.waitForExistence(timeout: 3))
        app.buttons["取消"].tap()
        XCTAssertTrue(app.staticTexts["今日饮食"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testNativePlannerRoutes() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        func tap(_ id: String) {
            let button = app.buttons[id].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 5), id)
            button.tap()
        }
        func back() { app.navigationBars.buttons.firstMatch.tap() }
        func swipeBack() {
            let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.5))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
            edge.press(forDuration: 0.05, thenDragTo: end)
        }
        let home = app.textFields["todoInput"]
        XCTAssertTrue(home.waitForExistence(timeout: 8))
        tap("近期待办")
        tap("待办历史")
        XCTAssertTrue(app.segmentedControls.buttons["已淡出"].waitForExistence(timeout: 4))
        back()
        back()
        XCTAssertTrue(home.waitForExistence(timeout: 4))
        tap("本周目标")
        tap("新增周目标")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '从长期待办移入'")).firstMatch.waitForExistence(timeout: 4))
        tap("取消")
        swipeBack()
        XCTAssertTrue(home.waitForExistence(timeout: 4))
        tap("更多")
        tap("周全景与复盘")
        let week = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'overview-'")).firstMatch
        XCTAssertTrue(week.waitForExistence(timeout: 4))
        week.tap()
        XCTAssertTrue(app.buttons["新增周目标"].waitForExistence(timeout: 4))
        swipeBack()
        XCTAssertTrue(week.waitForExistence(timeout: 4))
        back()
        XCTAssertTrue(home.waitForExistence(timeout: 4))
        tap("更多")
        tap("半年目标")
        XCTAssertTrue(app.buttons["前半年"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["周全景与复盘"].exists)
        back()
        app.tabBars.buttons["健康"].tap()
        tap("健康趋势")
        XCTAssertTrue(app.staticTexts["体重趋势"].waitForExistence(timeout: 4))
    }

    @MainActor
    func testNativeCaptureAndPromote() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let name = "Task" + String(UUID().uuidString.prefix(5))
        func tap(_ title: String) {
            let element = app.buttons[title].firstMatch
            XCTAssertTrue(element.waitForExistence(timeout: 5), title)
            element.tap()
        }
        let input = app.textFields["todoInput"]
        XCTAssertTrue(input.waitForExistence(timeout: 8))
        app.segmentedControls.buttons["长期"].tap()
        input.tap()
        input.typeText(name + "\n")
        XCTAssertTrue(app.segmentedControls.buttons["近期"].isSelected)
        tap("本周目标")
        tap("新增周目标")
        tap(name)
        tap("添加")
        let goalRow = app.cells.containing(.button, identifier: name).firstMatch
        XCTAssertTrue(goalRow.buttons["未完成"].waitForExistence(timeout: 4))
        app.terminate()
        app.launch()
        XCTAssertTrue(goalRow.waitForExistence(timeout: 5))
        XCTAssertFalse(goalRow.buttons["未完成"].exists)
        tap(name)
        XCTAssertTrue(app.switches["已完成"].waitForExistence(timeout: 4))
        tap("移入长期待办")
        tap("更多")
        tap("长期待办")
        XCTAssertTrue(app.buttons[name].firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == %@", name)).count, 1)
        tap(name)
        tap("移入近期待办")
        app.navigationBars.buttons.firstMatch.tap()
        tap(name)
        tap("删除待办")
        tap("删除")
    }

    @MainActor
    func testNativeMoveTodosToFocus() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        func tap(_ title: String) {
            let button = app.buttons[title].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 5), title)
            button.tap()
        }
        let focus = app.buttons["todayFocus"]
        XCTAssertTrue(focus.waitForExistence(timeout: 8))
        try XCTSkipUnless(focus.label == "轻点设定今日焦点", "Only run with an unset daily focus.")
        XCTAssertGreaterThanOrEqual(focus.frame.height, 80)
        let recent = "Recent" + UUID().uuidString.prefix(5)
        let long = "Long" + UUID().uuidString.prefix(5)
        let input = app.textFields["todoInput"]
        input.tap()
        input.typeText(recent + "\n")
        app.segmentedControls.buttons["长期"].tap()
        input.typeText(long + "\n")

        focus.tap()
        let sources = app.segmentedControls
        XCTAssertTrue(sources.buttons["近期待办"].waitForExistence(timeout: 4))
        sources.buttons["长期待办"].tap()
        let longChoice = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", long)).firstMatch
        XCTAssertTrue(longChoice.waitForExistence(timeout: 3))
        sources.buttons["近期待办"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", recent)).firstMatch.tap()
        tap("移入今日焦点")
        XCTAssertTrue(focus.wait(for: \.label, toEqual: recent, timeout: 4))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == %@", recent)).count, 1)

        tap("更多")
        tap("长期待办")
        tap(long)
        tap("移入今日焦点")
        XCTAssertTrue(app.buttons["替换今日焦点"].waitForExistence(timeout: 4))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.2)).tap()
        tap("移入今日焦点")
        tap("替换今日焦点")
        XCTAssertTrue(app.buttons[long].waitForNonExistence(timeout: 4))
        app.terminate()
        app.launch()
        XCTAssertTrue(focus.wait(for: \.label, toEqual: long, timeout: 5))
        focus.tap()
        tap("清空这一天")
        tap("保存")
        XCTAssertTrue(focus.wait(for: \.label, toEqual: "轻点设定今日焦点", timeout: 4))
    }

    @MainActor
    func testNativeDragAndRestore() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        let prefix = "Drag" + UUID().uuidString.prefix(5)
        func tap(_ title: String) {
            let button = app.buttons[title].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 5), title)
            button.tap()
        }
        tap("近期待办")
        let input = app.textFields["todoInput"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText(prefix + "A\n")
        input.typeText(prefix + "B\n")
        let a = app.buttons[prefix + "A"]
        let b = app.buttons[prefix + "B"]
        XCTAssertTrue(b.waitForExistence(timeout: 5))
        XCTAssertLessThan(b.frame.midY, a.frame.midY)
        func position(x: CGFloat, row: XCUIElement) -> XCUICoordinate {
            app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: row.frame.midY / app.frame.height))
        }
        position(x: 0.93, row: b).press(forDuration: 0.6, thenDragTo: position(x: 0.93, row: a))
        XCTAssertLessThan(a.frame.midY, b.frame.midY)
        position(x: 0.08, row: a).tap()
        XCTAssertFalse(a.exists)
        tap("待办历史")
        tap("已完成")
        let archived = app.buttons.containing(NSPredicate(format: "label BEGINSWITH %@", prefix + "A")).firstMatch
        XCTAssertTrue(archived.waitForExistence(timeout: 4))
        archived.tap()
        tap("取回到近期 · 重新保留 7 天")
        app.navigationBars.buttons.firstMatch.tap()
        for name in [prefix + "A", prefix + "B"] {
            tap(name)
            tap("删除待办")
            tap("删除")
        }
    }

    @MainActor
    func testInstalledGoalWidgetStack() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PLANNER_WIDGET_STACK_TEST"] == "1",
                          "Opt in on a simulator with the prepared Today / Week / Half stack.")
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 20))
        XCUIDevice.shared.press(.home)
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCTAssertTrue(home.wait(for: .runningForeground, timeout: 10))
        // Resolve by identity each time; SpringBoard changes icon indexes after app transitions.
        let stacks = home.descendants(matching: .any).matching(NSPredicate(
            format: "identifier == %@ AND value CONTAINS[c] %@", "拾光计划", "Stack"))
        let stack = stacks.firstMatch
        for _ in 0..<3 where !stack.exists || !stack.isHittable { home.swipeRight() }
        XCTAssertEqual(stacks.count, 1, "Prepare exactly one goal stack on this Home Screen page.")
        XCTAssertTrue(stack.isHittable)
        XCTAssertGreaterThan(stack.frame.width, 250)
        func normalized(_ text: String) -> String { text.filter { !$0.isWhitespace }.lowercased() }
        // SpringBoard exposes the stack as one icon; OCR checks what the user actually sees.
        func renderedText() throws -> String {
            let request = VNRecognizeTextRequest()
            request.recognitionLanguages = ["zh-Hans", "en-US"]
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            let image = try XCTUnwrap(stack.screenshot().image.cgImage)
            try VNImageRequestHandler(cgImage: image).perform([request])
            return normalized((request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " "))
        }
        func expectText(_ text: String, present: Bool = true) {
            let condition = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                guard let actual = try? renderedText() else { return false }
                return actual.contains(normalized(text)) == present
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [condition], timeout: 20), .completed,
                           "Widget text \(present ? "missing" : "stale"): \(text)")
        }
        func swipe(up: Bool) {
            let lower = stack.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.70))
            let upper = stack.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15))
            (up ? lower : upper).press(forDuration: 0.05, thenDragTo: up ? upper : lower)
        }
        func capture(_ name: String) {
            let attachment = XCTAttachment(screenshot: stack.screenshot())
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        for _ in 0..<3 {
            if try renderedText().contains("今日目标") { break }
            swipe(up: false)
        }
        expectText("今日目标")
        capture("01 Today")
        swipe(up: true)
        expectText("本周目标")
        expectText("本周已过")
        capture("02 Week")
        swipe(up: true)
        expectText("半年目标")
        expectText("半年已过")
        capture("03 Half year")
        swipe(up: false)
        expectText("本周目标")
        swipe(up: false)
        expectText("今日目标")

        app.terminate()
        swipe(up: true)
        expectText("本周目标")
        capture("04 App terminated")

        app.launch()
        let week = Calendar(identifier: .iso8601).component(.weekOfYear, from: Date())
        let field = app.webViews.textFields["添加 W\(week) 周目标"]
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        var goal = "Widget sync " + String(Int.random(in: 200000...999999))
        var remove: XCUIElement { app.webViews.buttons["删除目标：" + goal] }
        var originalToday: String?
        let day = DateFormatter()
        day.calendar = Calendar(identifier: .gregorian)
        day.locale = Locale(identifier: "en_US_POSIX")
        day.dateFormat = "yyyy-MM-dd"
        let dailyLabel = "编辑 \(day.string(from: Date())) 最重要的事"
        var halfGoal = "Half sync " + String(Int.random(in: 200000...999999))
        func reveal(_ element: XCUIElement, up: Bool) {
            XCTAssertTrue(element.waitForExistence(timeout: 5))
            for _ in 0..<7 where !element.isHittable {
                let upward = element.frame.isEmpty ? up : element.frame.midY > app.frame.midY
                if upward { app.swipeUp() } else { app.swipeDown() }
            }
            XCTAssertTrue(element.isHittable)
        }
        func replaceInline(_ label: String, with text: String) -> String {
            let button = app.webViews.buttons[label]
            reveal(button, up: false)
            button.tap()
            let editor = app.webViews.textFields[label]
            XCTAssertTrue(editor.waitForExistence(timeout: 5))
            let old = editor.value as? String ?? ""
            // The inline editor selects its old text when it opens.
            editor.typeText(XCUIKeyboardKey.delete.rawValue + text)
            return old
        }
        defer {
            if app.state != .runningForeground { app.activate() }
            if remove.waitForExistence(timeout: 2) { reveal(remove, up: false); remove.tap() }
            if let originalToday {
                _ = replaceInline(dailyLabel, with: originalToday + "\n")
            }
            let halfEdit = app.webViews.buttons["编辑半年目标：" + halfGoal]
            if halfEdit.exists {
                reveal(halfEdit, up: true)
                halfEdit.tap()
                app.webViews.buttons["删除"].tap()
                if app.alerts["拾光计划"].waitForExistence(timeout: 5) {
                    app.alerts["拾光计划"].buttons["确定"].tap()
                }
            }
            XCUIDevice.shared.press(.home)
        }
        field.tap()
        field.typeText(goal + "\n")
        XCTAssertTrue(remove.waitForExistence(timeout: 10))
        XCUIDevice.shared.press(.home)
        expectText("本周目标")
        expectText(goal)
        capture("05 Saved goal synced")
        app.activate()
        let edited = "Updated week " + String(Int.random(in: 200000...999999))
        _ = replaceInline("点击编辑，按住拖动排序：" + goal, with: edited)
        // No Return or tap outside: this previously left the edit only in the web view.
        XCUIDevice.shared.press(.home)
        goal = edited
        expectText("本周目标")
        expectText(goal)
        capture("06 Weekly inline edit synced on Home")
        app.activate()
        XCTAssertTrue(remove.waitForExistence(timeout: 10))
        remove.tap()
        XCTAssertTrue(remove.waitForNonExistence(timeout: 10))
        XCUIDevice.shared.press(.home)
        expectText("本周目标")
        expectText(goal, present: false)
        capture("07 Deleted goal cleared")
        swipe(up: false)
        expectText("今日目标")

        app.activate()
        let dailyGoal = "Today sync " + String(Int.random(in: 200000...999999))
        originalToday = replaceInline(dailyLabel, with: dailyGoal)
        XCUIDevice.shared.press(.home)
        expectText("今日目标")
        expectText(dailyGoal)
        capture("08 Today inline edit synced on Home")

        app.activate()
        let addHalf = app.webViews.buttons["添加半年目标"]
        reveal(addHalf, up: true)
        addHalf.tap()
        let title = app.webViews.textFields["目标名称"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.typeText(halfGoal)
        app.webViews.buttons["保存"].tap()
        let editHalf = app.webViews.buttons["编辑半年目标：" + halfGoal]
        XCTAssertTrue(editHalf.waitForExistence(timeout: 10))
        editHalf.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: halfGoal.count))
        halfGoal = "Updated half " + String(Int.random(in: 200000...999999))
        title.typeText(halfGoal)
        app.webViews.buttons["保存"].tap()
        XCUIDevice.shared.press(.home)
        swipe(up: true)
        expectText("本周目标")
        swipe(up: true)
        expectText("半年目标")
        expectText(halfGoal)
        capture("09 Half edit synced on Home")
        app.terminate()
        expectText(halfGoal)
        capture("10 Updated half retained without app")
        swipe(up: false)
        swipe(up: false)
        expectText("今日目标")
    }

    @MainActor
    func testExportedBackupCanReachImportConfirmation() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let web = app.webViews.firstMatch
        XCTAssertTrue(web.waitForExistence(timeout: 20))
        func openPicker(_ label: String) {
            let link = web.links[label]
            for _ in 0..<4 where !link.isHittable {
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.91))
                let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.28))
                start.press(forDuration: 0.05, thenDragTo: end)
            }
            XCTAssertTrue(link.isHittable)
            link.tap()
        }
        openPicker("导出数据")
        let name = "Planner-test-" + UUID().uuidString.prefix(8).lowercased()
        let filename = app.textFields["DOCPicker.filenameTextField"]
        XCTAssertTrue(filename.waitForExistence(timeout: 15))
        let oldName = try XCTUnwrap(filename.value as? String)
        filename.tap()
        filename.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: oldName.count) + name)
        let save = app.buttons.matching(NSPredicate(format: "label IN %@", ["Save", "存储", "保存"])).firstMatch
        save.tap()
        XCTAssertTrue(filename.waitForNonExistence(timeout: 10))

        openPicker("导入")
        let backup = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH[c] %@", name)).firstMatch
        XCTAssertTrue(backup.waitForExistence(timeout: 15), app.debugDescription)
        backup.tap()
        let confirm = app.alerts["拾光计划"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 10), app.debugDescription)
        // Read and validate the exported file, but never replace someone's simulator data.
        confirm.buttons["取消"].tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 10))
    }

    @MainActor
    func testHalfGoalCompletionSurvivesRelaunch() throws {
        let app = XCUIApplication()
        app.launch()
        let addGoal = app.webViews.buttons["添加半年目标"]
        XCTAssertTrue(addGoal.waitForExistence(timeout: 20))
        for _ in 0..<5 where !addGoal.isHittable { app.swipeUp() }
        addGoal.tap()
        let title = app.webViews.textFields["目标名称"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        XCTAssertEqual(app.webViews.sliders.count, 0, "Half goals no longer use percentage sliders.")
        let goal = "Half checklist " + UUID().uuidString.prefix(6).lowercased()
        title.tap()
        title.typeText(goal)
        app.webViews.buttons["保存"].tap()
        let checkbox = app.webViews.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "完成：" + goal)).firstMatch
        XCTAssertTrue(checkbox.waitForExistence(timeout: 10))
        defer {
            app.webViews.buttons["编辑半年目标：" + goal].tap()
            app.webViews.buttons["删除"].tap()
            if app.alerts["拾光计划"].waitForExistence(timeout: 5) {
                app.alerts["拾光计划"].buttons["确定"].tap()
            }
        }
        checkbox.tap()
        XCTAssertEqual(checkbox.value as? String, "1")
        app.terminate()
        app.launch()
        XCTAssertTrue(checkbox.waitForExistence(timeout: 20))
        XCTAssertEqual(checkbox.value as? String, "1")
        for _ in 0..<5 where !checkbox.isHittable { app.swipeUp() }
        checkbox.tap()
        XCTAssertEqual(checkbox.value as? String, "0")
    }

    @MainActor
    func testMultipleTodosStayVisibleAndReorder() {
        let app = XCUIApplication()
        app.launch()
        let token = "Todo " + UUID().uuidString.prefix(5).lowercased()
        var added: [String] = []
        func reveal(_ element: XCUIElement) {
            XCTAssertTrue(element.waitForExistence(timeout: 15))
            for _ in 0..<8 where !element.isHittable {
                let up = element.frame.midY > app.frame.midY
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: up ? 0.8 : 0.25))
                let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: up ? 0.3 : 0.8))
                start.press(forDuration: 0.05, thenDragTo: end)
            }
            XCTAssertTrue(element.isHittable)
        }
        func switchTodoTab(_ label: String) {
            let tabs = app.webViews.otherElements["待办周期"]
            let tab = tabs.buttons[label].exists ? tabs.buttons[label] : app.webViews.buttons.matching(identifier: label).element(boundBy: label == "长期" ? 0 : 1)
            reveal(tab)
            tab.tap()
        }
        defer {
            for (kind, tabLabel) in [("Week", "本周"), ("Long", "长期")] {
                switchTodoTab(tabLabel)
                for text in added where text.contains(" \(kind) ") {
                    let remove = app.webViews.buttons["删除待办：" + text]
                    if remove.exists { reveal(remove); remove.tap() }
                }
            }
        }
        for (label, kind, tabLabel) in [("添加所选周待办", "Week", "本周"), ("添加长期清单事项", "Long", "长期")] {
            switchTodoTab(tabLabel)
            let field = app.webViews.textFields[label]
            for index in 1...3 {
                if !field.exists || !field.isHittable {
                    let add = app.webViews.buttons[kind == "Week" ? "新增周待办" : "新增长期事项"]
                    reveal(add); add.tap()
                }
                reveal(field)
                field.tap()
                let text = "\(token) \(kind) \(index)"
                field.typeText(text + "\n")
                added.append(text)
                XCTAssertTrue(app.webViews.buttons["删除待办：" + text].waitForExistence(timeout: 10))
            }
            XCUIDevice.shared.press(.home)
            app.activate()
            let rows = (1...3).map { app.webViews.buttons["编辑待办：\(token) \(kind) \($0)"] }
            for row in rows { reveal(row) }
            XCTAssertEqual(Set(rows.map { $0.frame.minY }).count, 3, "Every todo must occupy its own row.")
            let first = rows[kind == "Week" ? 2 : 0], last = rows[kind == "Week" ? 0 : 2]
            XCTAssertLessThan(first.frame.minY, last.frame.minY, "New week todos start at the top; long list keeps insertion order.")
            first.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
                .press(forDuration: 0.5, thenDragTo: last.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.95)))
            let ordered = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                first.frame.minY > last.frame.minY
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [ordered], timeout: 10), .completed, "Long press reorders without opening the editor.")
            XCTAssertFalse(app.webViews.textFields[first.label].exists)
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = kind + " todos after long press"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        app.terminate()
        app.launch()
        for (kind, tabLabel) in [("Week", "本周"), ("Long", "长期")] {
            switchTodoTab(tabLabel)
            for text in added where text.contains(" \(kind) ") {
                XCTAssertTrue(app.webViews.buttons["删除待办：" + text].waitForExistence(timeout: 20))
            }
            let first = app.webViews.buttons["编辑待办：\(token) \(kind) \(kind == "Week" ? 3 : 1)"]
            let last = app.webViews.buttons["编辑待办：\(token) \(kind) \(kind == "Week" ? 1 : 3)"]
            XCTAssertGreaterThan(first.frame.minY, last.frame.minY, "Manual order survives app relaunch.")
        }
    }

    @MainActor
    func testWeekTodoLinkAndAutosave() throws {
        guard #available(iOS 16.4, *) else { throw XCTSkip("Opening URLs in XCTest needs iOS 16.4") }
        let app = XCUIApplication(), link = try XCTUnwrap(URL(string: "shiguangplanner://todos/current-week"))
        let web = app.webViews.firstMatch
        let add = web.buttons["新增周待办"]
        func expectDestination() {
            let reached = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                let nav = web.buttons["选择周"]
                return add.exists && add.isHittable && web.staticTexts["本周待办"].firstMatch.isHittable &&
                    add.frame.minY >= nav.frame.maxY && add.frame.minY < nav.frame.maxY + 64
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [reached], timeout: 15), .completed)
        }
        app.terminate(); app.open(link); expectDestination()
        add.tap()
        let field = web.textFields["添加所选周待办"]
        let text = "Auto " + UUID().uuidString.prefix(6)
        field.typeText(text)
        XCUIDevice.shared.press(.home)
        app.open(link); expectDestination()
        let remove = web.buttons["删除待办：" + text]
        XCTAssertTrue(remove.waitForExistence(timeout: 8))
        defer { if remove.exists { remove.tap() } }
        web.buttons["上一个半年"].tap()
        app.open(link); expectDestination()
        XCTAssertTrue(remove.isHittable)
    }

    @MainActor
    func testOverviewSwipeDoubleTapAndPinnedWeekNavigation() throws {
        let app = XCUIApplication()
        app.launch()
        let web = app.webViews.firstMatch
        let nav = web.buttons["⌖ 回到本周"], picker = web.buttons["选择周"]
        XCTAssertTrue(nav.waitForExistence(timeout: 15))
        let daily = web.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "月", "日 · 周")).firstMatch
        XCTAssertTrue(daily.waitForExistence(timeout: 10))
        let initial = nav.frame
        let point = daily.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        point.doubleTap()
        func checkNav() {
            XCTAssertTrue(nav.isHittable)
            XCTAssertTrue(picker.isHittable)
            XCTAssertEqual(nav.frame.width, initial.width, accuracy: 1)
            XCTAssertEqual(nav.frame.minY, initial.minY, accuracy: 1)
        }
        checkNav()
        let right = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: web.frame.maxX - 44, dy: daily.frame.midY + 18))
        let left = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: web.frame.minX + 44, dy: daily.frame.midY + 18))
        right.press(forDuration: 0.05, thenDragTo: left)
        let week = web.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@", "第 ", " 周 · ")).firstMatch
        XCTAssertTrue(week.waitForExistence(timeout: 5))
        right.press(forDuration: 0.05, thenDragTo: left)
        XCTAssertTrue(web.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]{4} · [上下]半年")).firstMatch.waitForExistence(timeout: 5))
        let low = app.coordinate(withNormalizedOffset: CGVector(dx: 0.015, dy: 0.84))
        let high = app.coordinate(withNormalizedOffset: CGVector(dx: 0.015, dy: 0.28))
        low.press(forDuration: 0.05, thenDragTo: high)
        let overview = web.staticTexts["目标一览"]
        XCTAssertFalse(overview.isHittable)
        checkNav()
        picker.tap()
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM"
        let month = web.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", format.string(from: Date()) + "-"))
        let day = try XCTUnwrap(month.allElementsBoundByIndex.first(where: { $0.isHittable }))
        day.tap()
        checkNav()
        nav.tap()
        let currentWeek = Calendar(identifier: .iso8601).component(.weekOfYear, from: Date())
        let field = web.textFields["添加 W\(currentWeek) 周目标"]
        let visible = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in field.isHittable }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [visible], timeout: 5), .completed)
        checkNav()
    }

    @MainActor
    func testWeeklyGoalSurvivesRelaunch() {
        let app = XCUIApplication()
        app.launch()
        let week = Calendar(identifier: .iso8601).component(.weekOfYear, from: Date())
        let field = app.webViews.textFields["添加 W\(week) 周目标"]
        XCTAssertTrue(field.waitForExistence(timeout: 20))
        field.tap()
        let goal = "Simulator " + UUID().uuidString.prefix(6).lowercased()
        field.typeText(goal + "\n")

        let remove = app.webViews.buttons["删除目标：" + goal]
        XCTAssertTrue(remove.waitForExistence(timeout: 10))
        app.terminate()
        app.launch()
        XCTAssertTrue(remove.waitForExistence(timeout: 20))
        remove.tap()
        XCTAssertTrue(remove.waitForNonExistence(timeout: 10))
    }
}
