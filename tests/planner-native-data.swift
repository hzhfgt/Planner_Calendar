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

        // 4. Persistence & Widget projection round-trip (weekly todos do NOT roll over!)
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
