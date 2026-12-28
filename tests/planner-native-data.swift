// Run on macOS with PlannerModels.swift, PlannerWidgetData.swift, and PlannerFiles.swift.
import Foundation

private func expect(_ condition: Bool, _ message: String) {
    if !condition {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}

@main
private enum PlannerNativeDataTests {
    static func main() async throws {
        let cal = PlannerCalendar.gregorian(timeZone: TimeZone(identifier: "Asia/Shanghai")!)
        var checks = 0
        func check(_ cond: Bool, _ msg: String) {
            expect(cond, msg)
            checks += 1
        }

        // 1. Legacy planner-v1.json compatibility (missing todosDay/recurringTodos, partial progress)
        let legacyJSON = """
        {
          "goals": [
            {"id": "g1", "title": "发布 2.0", "note": "年内上线", "progress": 50, "hy": 2026, "hh": 1},
            {"id": "g2", "title": "读完 10 本书", "progress": 100, "hy": 2026, "hh": 1}
          ],
          "weeks": {
            "2026-W48": {"goals": [{"id": "w1", "text": "重构手机端 UI", "done": false}]}
          },
          "days": {
            "2026-11-27": {"mit": "完成 SwiftUI 规划页"}
          },
          "todosWeek": {
            "2026-W47": [{"id": "t-old", "text": "上周未完", "done": false}],
            "2026-W48": [{"id": "t-cur", "text": "买垃圾袋", "done": false}]
          },
          "todosLong": [
            {"id": "tl1", "text": "整理照片", "done": false}
          ]
        }
        """
        var decoded = try JSONDecoder().decode(PlannerData.self, from: Data(legacyJSON.utf8)).validated(calendar: cal)
        check(decoded.goals.count == 2 && !decoded.goals[0].done && decoded.goals[1].done, "half-year goals binary completion")
        check(decoded.goals[0].progressForCompletion(false) == 50, "legacy partial progress preserved when completion unchanged")
        check(decoded.goals[0].progressForCompletion(true) == 100, "completing goal updates progress to 100")
        check(decoded.todosDay.isEmpty && decoded.recurringTodos.isEmpty, "legacy backups without recurring fields decode cleanly")

        // 2. Half-year and ISO week math
        let nov27 = PlannerCalendar.date(fromDayKey: "2026-11-27", calendar: cal)!
        check(PlannerCalendar.weekKey(from: nov27, calendar: cal) == "2026-W48", "ISO week key for 2026-11-27")
        check(PlannerCalendar.previousWeekKey(before: "2026-W48", calendar: cal) == "2026-W47", "previous week key")
        let half = PlannerCalendar.halfYear(for: nov27, calendar: cal)
        check(half == PlannerHalfYear(year: 2026, half: 1) && half.label == "2026 下半年", "half-year label")
        let weeks = half.weeks(calendar: cal)
        check(weeks.count >= 26 && weeks.contains(where: { $0.key == "2026-W48" }), "half-year week list contains current week")
        check(half.shifted(by: 1) == PlannerHalfYear(year: 2027, half: 0), "half-year forward rollover")
        check(half.shifted(by: -2) == PlannerHalfYear(year: 2025, half: 1), "half-year backward shift")

        var weekCache = PlannerHalfWeekCache()
        check(weekCache.weeks(for: half, calendar: cal) == weeks, "initial week strip matches half-year")
        check(weekCache.weeks(for: half, calendar: cal) == weeks, "switching views preserves week dates")
        let pacific = PlannerCalendar.gregorian(timeZone: TimeZone(identifier: "America/Los_Angeles")!)
        let localWeeks = weekCache.weeks(for: half, calendar: pacific)
        check(localWeeks == half.weeks(calendar: pacific) && localWeeks.first?.monday != weeks.first?.monday,
              "time zone change refreshes absolute week dates")
        for offset in [1, 2, 0] {
            let shifted = half.shifted(by: offset)
            check(weekCache.weeks(for: shifted, calendar: pacific) == shifted.weeks(calendar: pacific),
                  "switching half-years refreshes the week strip")
        }

        // 3. Recurring habits engine (daily, weekdays, weekly, monthly short-month, multi-phase interval)
        decoded.recurringTodos = [
            .init(id: "r-daily", text: "喝药", frequency: .daily, start: "2026-11-01"),
            .init(id: "r-wd", text: "站立办公", frequency: .weekdays, start: "2026-11-01"),
            .init(id: "r-weekly", text: "周复盘", frequency: .weekly, start: "2026-11-22"), // Sunday
            .init(id: "r-month", text: "交房租", frequency: .monthly, start: "2026-01-31"),
            .init(
                id: "r-int",
                text: "洗头",
                frequency: .interval,
                start: "2026-11-01",
                intervalDays: 2,
                phases: [.init(start: "2026-11-10", intervalDays: 3)]
            ),
        ]
        decoded = try decoded.validated(calendar: cal)

        let nov03 = PlannerCalendar.date(fromDayKey: "2026-11-03", calendar: cal)!
        let nov04 = PlannerCalendar.date(fromDayKey: "2026-11-04", calendar: cal)!
        let nov10 = PlannerCalendar.date(fromDayKey: "2026-11-10", calendar: cal)!
        let nov13 = PlannerCalendar.date(fromDayKey: "2026-11-13", calendar: cal)!
        let feb28 = PlannerCalendar.date(fromDayKey: "2026-02-28", calendar: cal)!
        let nov29Sun = PlannerCalendar.date(fromDayKey: "2026-11-29", calendar: cal)!

        check(PlannerRecurrence.isDue(decoded.recurringTodos[4], on: nov03, dayKey: "2026-11-03", calendar: cal), "interval every 2 days hits day +2")
        check(!PlannerRecurrence.isDue(decoded.recurringTodos[4], on: nov04, dayKey: "2026-11-04", calendar: cal), "interval skips odd day")
        check(PlannerRecurrence.isDue(decoded.recurringTodos[4], on: nov10, dayKey: "2026-11-10", calendar: cal), "phase 2 starts on phase start date")
        check(PlannerRecurrence.isDue(decoded.recurringTodos[4], on: nov13, dayKey: "2026-11-13", calendar: cal), "phase 2 every 3 days hits +3")
        check(PlannerRecurrence.isDue(decoded.recurringTodos[3], on: feb28, dayKey: "2026-02-28", calendar: cal), "monthly 31st clamps to Feb 28")
        check(PlannerRecurrence.isDue(decoded.recurringTodos[2], on: nov29Sun, dayKey: "2026-11-29", calendar: cal), "weekly matches Sunday")
        check(!PlannerRecurrence.isDue(decoded.recurringTodos[1], on: nov29Sun, dayKey: "2026-11-29", calendar: cal), "weekdays skips Sunday")

        // Issuing receipt prevents duplicate issuance if user skips/deletes today's habit
        let issuedFirst = PlannerRecurrence.issueDueHabits(into: &decoded, on: nov27, calendar: cal)
        check(issuedFirst && decoded.todosDay["2026-11-27"]?.items.count == 2, "issues daily + weekdays on Friday Nov 27")
        decoded.todosDay["2026-11-27"]?.items.removeAll()
        let issuedSecond = PlannerRecurrence.issueDueHabits(into: &decoded, on: nov27, calendar: cal)
        check(!issuedSecond && (decoded.todosDay["2026-11-27"]?.items.isEmpty ?? false), "receipt prevents re-issuing deleted habit on same day")

        // 3.5. Past daily habit snapshots, relative labels & retroactive check-in (补签)
        check(PlannerCalendar.relativeDayTag(forDayKey: "2026-11-29", relativeTo: "2026-11-29", calendar: cal) == "今天", "relative tag today")
        check(PlannerCalendar.relativeDayTag(forDayKey: "2026-11-28", relativeTo: "2026-11-29", calendar: cal) == "昨天", "relative tag yesterday")
        check(PlannerCalendar.relativeDayTag(forDayKey: "2026-11-27", relativeTo: "2026-11-29", calendar: cal) == "前天", "relative tag two days ago")
        check(PlannerCalendar.relativeDayTag(forDayKey: "2026-11-26", relativeTo: "2026-11-29", calendar: cal) == nil, "relative tag older day is nil")

        // Skipped recorded day does NOT resurrect removed items
        let skippedSnap = PlannerRecurrence.habitSnapshot(in: decoded, forDayKey: "2026-11-27", todayKey: "2026-11-29", calendar: cal)
        check(skippedSnap.isRecorded && skippedSnap.items.isEmpty, "skipped recorded past day stays empty")

        // Unrecorded past day (Sat Nov 28: daily 喝药 + interval 洗头 since 11-10 + 18 = 11-28)
        let unrecordedSnap = PlannerRecurrence.habitSnapshot(in: decoded, forDayKey: "2026-11-28", todayKey: "2026-11-29", calendar: cal)
        check(!unrecordedSnap.isRecorded && unrecordedSnap.totalCount == 2 && unrecordedSnap.doneCount == 0, "unrecorded past day previews due habits")
        check(unrecordedSnap.items.map(\.text) == ["喝药", "洗头"], "unrecorded past day lists expected due rules")

        // Retroactive toggle materializes the day cleanly and marks only tapped item done
        let firstPreviewId = unrecordedSnap.items[0].id
        let toggledPreview = PlannerRecurrence.toggleHabit(in: &decoded, id: firstPreviewId, forDayKey: "2026-11-28", todayKey: "2026-11-29", calendar: cal)
        check(toggledPreview, "retroactive toggle succeeds on unrecorded past day")
        let afterRetroSnap = PlannerRecurrence.habitSnapshot(in: decoded, forDayKey: "2026-11-28", todayKey: "2026-11-29", calendar: cal)
        check(afterRetroSnap.isRecorded && afterRetroSnap.doneCount == 1 && afterRetroSnap.totalCount == 2, "retroactive toggle persists recorded day with 1/2 done")
        check(afterRetroSnap.items[0].text == "喝药" && afterRetroSnap.items[0].done && !afterRetroSnap.items[1].done, "exact tapped habit is marked done")

        // Toggling recorded past day item again works directly
        let toggledSecond = PlannerRecurrence.toggleHabit(in: &decoded, id: afterRetroSnap.items[1].id, forDayKey: "2026-11-28", todayKey: "2026-11-29", calendar: cal)
        check(toggledSecond && PlannerRecurrence.habitSnapshot(in: decoded, forDayKey: "2026-11-28", todayKey: "2026-11-29", calendar: cal).isAllDone, "toggling second past habit reaches all done")

        // Future day snapshot is empty and refuses toggle
        let futureSnap = PlannerRecurrence.habitSnapshot(in: decoded, forDayKey: "2026-11-30", todayKey: "2026-11-29", calendar: cal)
        check(!futureSnap.isRecorded && futureSnap.items.isEmpty, "future day habit snapshot is empty")
        let futureToggle = PlannerRecurrence.toggleHabit(in: &decoded, id: PlannerRecurrence.previewItemID(dayKey: "2026-11-30", ruleID: "r-daily"), forDayKey: "2026-11-30", todayKey: "2026-11-29", calendar: cal)
        check(!futureToggle, "future day toggle is rejected")

        decoded = try decoded.validated(calendar: cal)

        // 4. Pre-upgrade persistence and widget projection
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("planner-native-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: scratch) }
        let appDir = scratch.appendingPathComponent("app")
        let widgetDir = scratch.appendingPathComponent("widget")
        let files = PlannerFiles(directory: appDir, widgetDirectory: widgetDir)

        let jsonStr = String(decoding: try JSONEncoder().encode(decoded), as: UTF8.self)
        try await files.write(jsonStr)
        let readBack = try await files.read()
        check(readBack != nil, "persisted JSON readable")
        let redecoded = try JSONDecoder().decode(PlannerData.self, from: Data(readBack!.utf8)).validated(calendar: cal)
        check(redecoded == decoded, "full PlannerData round-trip matches")

        let widgetData = try PlannerWidgetStore.read(from: widgetDir)
        let widgetSummary = widgetData.summary(at: nov27, timeZone: cal.timeZone)
        check(widgetSummary.today == "完成 SwiftUI 规划页", "widget syncs daily MIT")
        check(widgetSummary.week.map(\.text) == ["重构手机端 UI"], "widget syncs weekly goals")
        check(widgetSummary.todos.map(\.text) == ["买垃圾袋"], "widget shows only current week todos (no rollover)")

        try await files.preserveBeforeUpgrade()
        var migrated = decoded
        migrated.todosLong.append(.init(id: "ldone", text: "长期已完成", done: true))
        migrated.todosWeek["2026-W47"]!.append(.init(id: "oldDone", text: "上周已完成", done: true))
        migrated.prepareRecentTodos(at: nov27, calendar: cal)
        let monday = nov27.addingTimeInterval(4 * 86400)
        let end = nov27.addingTimeInterval(168 * 3600)
        let initial = migrated
        migrated.prepareRecentTodos(at: monday, calendar: cal)
        check(migrated == initial, "reloading after Monday does not reset timestamps")
        check(migrated.goals == decoded.goals && migrated.weeks == decoded.weeks && migrated.days == decoded.days &&
              migrated.todosDay == decoded.todosDay && migrated.recurringTodos == decoded.recurringTodos,
              "migration leaves planning records and habit history unchanged")
        check(migrated.recentTodos(at: monday).map(\.id) == ["t-cur"], "open legacy tasks remain active across Monday")
        check(migrated.history(completed: false, at: monday).map(\.id) == ["t-old"], "older tasks retained as faded")
        check(Set(migrated.history(completed: true, at: monday).map(\.id)) == ["ldone", "oldDone"], "both completed lists retained")
        migrated.insertTodo(.init(id: "new", text: "下周的事情"), into: .recent, at: monday)
        migrated.recentOrder = ["t-cur", "new"]
        migrated.editTodo(id: "t-cur") { $0.text = "更新标题" }
        check(migrated.recentTodos(at: end.addingTimeInterval(-1)).map(\.id) == ["t-cur", "new"], "cross-bucket order and edits survive")
        check(migrated.recentTodos(at: end).map(\.id) == ["new"], "editing or reordering never extends 168 hours")
        check(migrated.history(completed: false, at: end).map(\.id) == ["t-cur", "t-old"], "faded history newest first")
        let encoded = try JSONEncoder().encode(migrated.validated())
        try await files.write(String(decoding: encoded, as: UTF8.self))
        try await files.preserveBeforeUpgrade()
        let preUpgrade = try Data(contentsOf: appDir.appendingPathComponent("planner-v1.pre-rolling.json"))
        check(preUpgrade == Data(jsonStr.utf8), "original v1 bytes retained even after subsequent writes")
        let reloaded = try JSONDecoder().decode(PlannerData.self, from: encoded).validated()
        check(reloaded == migrated, "rolling metadata survives validation and relaunch")
        let rollingWidget = try PlannerWidgetStore.read(from: widgetDir)
        check(rollingWidget.summary(at: monday).todos.map(\.id) == ["t-cur", "new"], "widget matches cross-week order")
        check(rollingWidget.refreshDates(from: monday).contains(end) &&
              rollingWidget.summary(at: end).todos.map(\.id) == ["new"], "widget schedules exact fade time")

        var focus = migrated
        let today = PlannerCalendar.dayKey(from: monday)
        for id in ["missing", "ldone", "oldDone", "t-cur"] {
            check(!focus.moveTodoToTodayFocus(id: id, text: "不可移入", replacing: "", at: end) && focus == migrated,
                  "missing, completed and expired tasks cannot move to focus: \(id)")
        }
        for invalid in [" \n", String(repeating: "A", count: PlannerData.maxTextLength + 1)] {
            check(!focus.moveTodoToTodayFocus(id: "tl1", text: invalid, replacing: "", at: monday) && focus == migrated,
                  "invalid edits do not consume a todo")
        }
        check(focus.moveTodoToTodayFocus(id: "t-cur", text: "  更新后的焦点  ", replacing: "", at: monday) &&
              focus.days[today]?.mit == "更新后的焦点" && focus.recentOrder == ["new"] &&
              focus.todosWeek["2026-W48"] == nil, "moving an active prior-week task clears its bucket and order")
        try await files.write(String(decoding: JSONEncoder().encode(focus.validated()), as: UTF8.self))
        let focusedWidget = try PlannerWidgetStore.read(from: widgetDir).summary(at: monday)
        check(focusedWidget.today == "更新后的焦点" && focusedWidget.todos.map(\.id) == ["new"],
              "one save updates both focus and recent widgets")
        check(!focus.moveTodoToTodayFocus(id: "tl1", text: "整理照片", replacing: "", at: monday) &&
              focus.days[today]?.mit == "更新后的焦点", "stale confirmation cannot overwrite a different focus")
        check(focus.moveTodoToTodayFocus(id: "tl1", text: "整理照片", replacing: "更新后的焦点", at: monday) &&
              focus.days[today]?.mit == "整理照片" && focus.todosLong.map(\.id) == ["ldone"] &&
              focus.days["2026-11-27"] == migrated.days["2026-11-27"] && focus.weeks == migrated.weeks,
              "moving a long task replaces only today's focus and removes just the chosen todo")

        migrated.moveTodo(id: "t-cur", into: .recent, at: end)
        check(migrated.recentTodos(at: end).first?.recentSince == end.timeIntervalSince1970, "recovery starts a new window")
        migrated.moveTodo(id: "t-cur", into: .long, at: end)
        check(migrated.todosLong.last?.recentSince == nil && migrated.recentTodos(at: end).count == 1, "transfer to long removes expiry and source")
        migrated.addGoals(week: "2026-W49", text: "直接输入", fromLong: ["tl1", "t-cur"])
        check(migrated.weeks["2026-W49"]?.goals.map(\.text) == ["直接输入", "整理照片", "更新标题"] &&
              migrated.todosLong.map(\.id) == ["ldone"], "goal promotion moves selected active tasks without duplicates")
        let la = PlannerCalendar.gregorian(timeZone: TimeZone(identifier: "America/Los_Angeles")!)
        let dst = PlannerCalendar.date(fromDayKey: "2026-03-06", calendar: la)!
        var spring = PlannerData.empty
        spring.insertTodo(.init(text: "跨夏令时"), into: .recent, at: dst)
        check(spring.recentTodos(at: PlannerCalendar.addDays(7, to: dst, calendar: la)).count == 1 &&
              spring.recentTodos(at: dst.addingTimeInterval(604800)).isEmpty, "DST changes do not shorten 168 hours")

        // 5. Reject invalid phases (phase start <= previous start)
        var bad = PlannerData.empty
        bad.recurringTodos = [
            .init(
                id: "bad",
                text: "无效阶段",
                frequency: .interval,
                start: "2026-11-10",
                intervalDays: 2,
                phases: [.init(start: "2026-11-10", intervalDays: 3)]
            )
        ]
        do {
            _ = try bad.validated(calendar: cal)
            expect(false, "should reject non-ascending phase start")
        } catch {
            checks += 1
        }

        print("Planner native data tests passed: \(checks) checks.")
    }
}
