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
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        app.tabBars.buttons["健康"].tap()
        let decline = app.buttons["UIA.Health.DoNotAllow.Button"]
        if decline.waitForExistence(timeout: 3) {
            decline.tap()
        }
        XCTAssertTrue(app.staticTexts["今日饮食"].waitForExistence(timeout: 10))
        let mealButton = app.buttons["healthLogMealButton"]
        let weightButton = app.buttons["healthLogWeightButton"]
        XCTAssertGreaterThanOrEqual(mealButton.frame.height, 44)
        XCTAssertFalse(mealButton.frame.intersects(weightButton.frame))
        mealButton.tap()
        XCTAssertTrue(app.navigationBars["记一餐"].waitForExistence(timeout: 3))
        app.buttons["取消"].tap()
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
        XCTAssertTrue(app.descendants(matching: .any)["weekGoalInput"].firstMatch.waitForExistence(timeout: 4))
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
        app.buttons["长期"].tap()
        input.tap()
        input.typeText(name + "\n")
        XCTAssertTrue(app.buttons["近期"].isSelected)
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
        try XCTSkipUnless(focus.label == "今天最想做成什么？", "Only run with an unset daily focus.")
        XCTAssertGreaterThanOrEqual(focus.frame.height, 80)
        let recent = "Recent" + UUID().uuidString.prefix(5)
        let long = "Long" + UUID().uuidString.prefix(5)
        let input = app.textFields["todoInput"]
        input.tap()
        input.typeText(recent + "\n")
        app.buttons["长期"].tap()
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
        XCTAssertTrue(focus.wait(for: \.label, toEqual: "今天最想做成什么？", timeout: 4))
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
        XCTAssertTrue(app.buttons["todayFocus"].waitForExistence(timeout: 10))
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
        let token = String(Int.random(in: 200000...999999))
        let goal = "Week " + token
        func tap(_ label: String) {
            let button = app.buttons[label].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 5), label)
            button.tap()
        }
        tap("本周目标")
        tap("新增周目标")
        let editor = app.descendants(matching: .any)["weekGoalInput"].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText(goal)
        tap("添加")
        XCTAssertTrue(app.buttons[goal].waitForExistence(timeout: 5))
        XCUIDevice.shared.press(.home)
        expectText(goal)
        capture("05 Saved week goal")

        app.activate()
        tap(goal)
        tap("删除目标")
        tap("删除")
        XCTAssertTrue(app.buttons[goal].waitForNonExistence(timeout: 5))
        XCUIDevice.shared.press(.home)
        expectText(goal, present: false)
        capture("06 Deleted week goal")
        swipe(up: false)
        expectText("今日目标")
    }

    @MainActor
    func testNativeTodoWidgetLink() throws {
        guard #available(iOS 16.4, *) else { throw XCTSkip("Opening URLs in XCTest needs iOS 16.4") }
        let app = XCUIApplication()
        let url = try XCTUnwrap(URL(string: "shiguangplanner://todos/current-week"))
        func checkDestination() {
            XCTAssertTrue(app.navigationBars["近期待办"].waitForExistence(timeout: 8))
            XCTAssertTrue(app.buttons["待办历史"].isHittable)
            XCTAssertTrue(app.textFields["todoInput"].isHittable)
        }
        app.terminate()
        app.open(url)
        checkDestination()
        app.tabBars.buttons["健康"].tap()
        XCTAssertTrue(app.buttons["healthLogMealButton"].waitForExistence(timeout: 5))
        app.open(url)
        checkDestination()
    }

    @MainActor
    func testNativeHalfGoalCompletionSurvivesRelaunch() {
        let app = XCUIApplication()
        let goal = "Half" + UUID().uuidString.prefix(6)
        func openGoals() {
            app.launch()
            XCTAssertTrue(app.buttons["更多"].waitForExistence(timeout: 8))
            app.buttons["更多"].tap()
            app.buttons["半年目标"].tap()
            XCTAssertTrue(app.buttons["前半年"].waitForExistence(timeout: 5))
        }
        openGoals()
        app.buttons["添加半年目标"].firstMatch.tap()
        let title = app.textFields.firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText(goal)
        app.buttons["保存"].tap()
        let row = app.cells.containing(.button, identifier: goal).firstMatch
        XCTAssertTrue(row.buttons["未完成"].waitForExistence(timeout: 5))
        row.buttons["未完成"].tap()
        XCTAssertTrue(row.buttons["已完成"].waitForExistence(timeout: 5))
        app.terminate()
        openGoals()
        XCTAssertTrue(row.buttons["已完成"].waitForExistence(timeout: 5))
        app.buttons[goal].tap()
        app.buttons["删除这个半年目标"].tap()
        app.alerts.buttons["删除"].tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: 5))
    }
}
