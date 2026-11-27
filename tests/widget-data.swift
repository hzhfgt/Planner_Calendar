import Foundation

private final class ReloadCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func increment() { lock.lock(); defer { lock.unlock() }; count += 1 }
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
}

@main
private enum WidgetDataTests {
    static func main() async throws {
        let utc = TimeZone(secondsFromGMT: 0)!
        let la = TimeZone(identifier: "America/Los_Angeles")!
        let formatter = ISO8601DateFormatter()
        func date(_ text: String) -> Date { formatter.date(from: text)! }
        var checks = 0
        func check(_ value: Bool, _ name: String) {
            precondition(value, name)
            checks += 1
        }
        check(PlannerWidgetPeriod.allCases == [.today, .week, .half, .todos], "gallery order preserves installed goal cards")
        check(PlannerWidgetPeriod.today.rawValue == "PlannerGoals", "existing widget kind is preserved")
        check(Set(PlannerWidgetPeriod.allCases.map(\.rawValue)).count == 4, "four distinct widget kinds")
        check(PlannerWidgetPeriod.todos.visibleLimit(large: false) == 3 && PlannerWidgetPeriod.todos.visibleLimit(large: true) == 4,
              "weekly todo card has bounded row counts")
        check(PlannerWidgetPeriod.week.visibleLimit(large: false) == 3 && PlannerWidgetPeriod.half.visibleLimit(large: false) == 3,
              "medium cards have bounded row counts")
        check(PlannerWidgetPeriod.week.visibleLimit(large: true) == 4 && PlannerWidgetPeriod.half.visibleLimit(large: true) == 4,
              "large cards have bounded row counts")
        let json = """
        {"goals":[
          {"id":"old","title":"Old half","note":"private note","progress":100,"hy":2026,"hh":0},
          {"id":"current","title":"半年目标","note":"","progress":42.5,"hy":2026,"hh":1},
          {"id":"next","title":"Next year","note":"","progress":0,"hy":2027,"hh":0}
        ],"weeks":{
          "2026-W27":{"goals":[{"id":"june","text":"June / July week","done":false}]},
          "2026-W53":{"goals":[{"id":"a","text":"First","done":true},{"id":"b","text":"Second","done":false}]},
          "2027-W01":{"goals":[{"id":"c","text":"New week","done":false}]}
        },"days":{"2026-12-31":{"mit":"Year end"},"2027-01-01":{"mit":"New year"}},
        "todosWeek":{},"todosLong":[{"id":"private","text":"Not for widgets","done":false}]}
        """
        let data = try JSONDecoder().decode(PlannerWidgetData.self, from: Data(json.utf8))
        let oldSnapshot = "{\"goals\":[],\"weeks\":{},\"days\":{}}"
        check(try JSONDecoder().decode(PlannerWidgetData.self, from: Data(oldSnapshot.utf8)) == .empty,
              "goal-only widget snapshots remain readable")
        var todoData = data
        todoData.todosWeek = [
            "2026-W52": [.init(id: "old-done", text: "History", done: true), .init(id: "carry", text: "Carry", done: false)],
            "2026-W53": [.init(id: "new", text: "Newest", done: false), .init(id: "checked", text: "Checked", done: true),
                         .init(id: "earlier", text: "Earlier", done: false)],
            "2027-W01": [.init(id: "future", text: "Future", done: false)]
        ]
        let todoSummary = todoData.summary(at: date("2026-12-31T23:59:59Z"), timeZone: utc)
        check(todoSummary.todos.map(\.id) == ["new", "checked", "earlier", "carry"], "todo order matches app, no completion sorting")
        check(todoSummary.todos[1].done, "todo completion preserved")
        check(todoData.summary(at: date("2027-01-04T00:00:00Z"), timeZone: utc).todos.map(\.id) == ["future", "carry", "new", "earlier"],
              "Monday rollover without launching app matches JS sorted-week append order")
        check(todoData.summary(at: date("2027-01-04T01:00:00Z"), timeZone: la).todos.map(\.id) == todoSummary.todos.map(\.id),
              "todo rollover uses device timezone")
        let end = data.summary(at: date("2026-12-31T23:59:59Z"), timeZone: utc)
        check(end.today == "Year end", "daily goal")
        check(end.week.map(\.id) == ["a", "b"] && end.week[0].done, "week order and completion preserved")
        check(end.half.map(\.id) == ["current"] && !end.half[0].done && end.half[0].progress == 42.5,
              "legacy partial goals stay unchecked without losing stored values")
        check(data.goals[0].done && !data.goals[2].done, "half goals use binary completion")
        check(end.halfTime.percent == 99, "unfinished half never rounds to 100 percent")
        let newYear = data.summary(at: date("2027-01-01T00:00:00Z"), timeZone: utc)
        check(newYear.today == "New year" && newYear.weekKey == "2026-W53", "ISO week uses week-year")
        check(newYear.half.map(\.id) == ["next"], "half rolls over at new year")
        check(newYear.halfTime.percent == 0 && newYear.weekTime.percent > 0, "half resets without resetting ISO week")
        check(data.summary(at: date("2027-01-04T00:00:00Z"), timeZone: utc).week.map(\.id) == ["c"], "week changes Monday")
        check(data.summary(at: date("2026-06-30T23:59:59Z"), timeZone: utc).half.map(\.id) == ["old"], "June is first half")
        let july = data.summary(at: date("2026-07-01T00:00:00Z"), timeZone: utc)
        check(july.half.map(\.id) == ["current"] && july.weekKey == "2026-W27", "July half boundary preserves week")
        check(july.halfTime.fraction == 0 && july.halfTime.end == date("2027-01-01T00:00:00Z"), "half is July through exclusive January")
        let monday = data.summary(at: date("2026-11-02T00:00:00Z"), timeZone: utc)
        check(monday.weekTime.percent == 0 && monday.weekTime.end == date("2026-11-09T00:00:00Z"), "week begins Monday and ends next Monday")
        check(data.summary(at: date("2026-11-05T12:00:00Z"), timeZone: utc).weekTime.percent == 50, "week midpoint is 50 percent")
        let leap = data.summary(at: date("2028-04-01T00:00:00Z"), timeZone: utc)
        check(leap.halfTime.percent == 50 && leap.halfTime.end.timeIntervalSince(leap.halfTime.start) == 182 * 86400,
              "leap first half uses 182 real calendar days")
        let clipped = PlannerTimeProgress(start: date("2026-01-01T00:00:00Z"), end: date("2026-07-01T00:00:00Z"), now: date("2027-01-01T00:00:00Z"))
        check(clipped.percent == 100 && clipped.fraction == 1, "past periods clamp to 100 percent")
        let local = data.summary(at: date("2027-01-01T01:00:00Z"), timeZone: la)
        check(local.dayKey == "2026-12-31" && local.today == "Year end", "device local date, not UTC")
        check(data.summary(at: date("2027-02-01T00:00:00Z"), timeZone: utc).today.isEmpty, "never carry yesterday's goal forward")
        let empty = PlannerWidgetData.empty.summary(at: Date())
        check(empty.today.isEmpty && empty.week.isEmpty && empty.half.isEmpty, "empty state is not demo data")

        for (start, hours) in [("2026-03-08T08:30:00Z", 23.0), ("2026-11-01T07:30:00Z", 25.0)] {
            let now = date(start)
            let timeline = PlannerWidgetData.timelineDates(from: now, timeZone: la)
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = la
            check(timeline.count >= 31 && timeline[0] == now && timeline == Array(Set(timeline)).sorted(), "unique hourly entries and midnight fallbacks")
            let midnights = timeline.dropFirst().filter { calendar.component(.hour, from: $0) == 0 }
            check(midnights.first!.timeIntervalSince(calendar.startOfDay(for: now)) == hours * 3600, "DST midnight, not 24-hour arithmetic")
            check(midnights.count == 7 && timeline.dropFirst().allSatisfy { calendar.component(.minute, from: $0) == 0 }, "seven fallback midnights and whole-hour updates")
            let span = data.summary(at: now, timeZone: la).weekTime
            check(span.end.timeIntervalSince(span.start) == (6 * 24 + hours) * 3600, "elapsed week respects DST hours")
        }

        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("PlannerWidgetTests-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let app = scratch.appendingPathComponent("app")
        let shared = scratch.appendingPathComponent("shared")
        let counter = ReloadCounter()
        let files = PlannerFiles(directory: app, widgetDirectory: shared, onWidgetChange: { counter.increment() })
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        // Simulate upgrading the previous app: only its original private file exists.
        let original = app.appendingPathComponent("planner-v1.json")
        try Data(json.utf8).write(to: original)
        let read = try await files.read()
        let originalBytes = try Data(contentsOf: original)
        check(read == json && originalBytes == Data(json.utf8), "opening old app data never rewrites or moves it")
        check(try PlannerWidgetStore.read(from: shared) == data, "opening publishes existing goals without an edit")
        check(counter.value == 1, "publishing requests a reload")
        _ = try await files.read()
        check(counter.value == 1, "unchanged data does not reload")
        let cached = try String(contentsOf: shared.appendingPathComponent(PlannerWidgetStore.filename), encoding: .utf8)
        check(!cached.contains("todosLong") && !cached.contains("private note"), "projection omits unrelated tasks and notes")

        let backup = try await files.makeExport(json)
        defer { try? FileManager.default.removeItem(at: backup.deletingLastPathComponent()) }
        let imported = try await files.readBackup(backup)
        check(imported == json && counter.value == 1, "merely selecting an import does not publish it")
        let replacement = "{\"goals\":[],\"weeks\":{},\"days\":{},\"todosWeek\":{},\"todosLong\":[]}"
        try await files.write(replacement)
        check(try PlannerWidgetStore.read(from: shared) == .empty, "import/deletion clears stale widget goals")
        check(counter.value == 2, "replacement requests a reload")

        let encoder = JSONEncoder()
        try await files.write(String(decoding: encoder.encode(todoData), as: UTF8.self))
        check(try PlannerWidgetStore.read(from: shared).todosWeek == todoData.todosWeek, "todo additions published in app order")
        todoData.todosWeek["2026-W53"]!.swapAt(0, 2)
        try await files.write(String(decoding: encoder.encode(todoData), as: UTF8.self))
        check(try PlannerWidgetStore.read(from: shared).summary(at: date("2026-12-31T23:59:59Z"), timeZone: utc).todos.map(\.id) == ["earlier", "checked", "new", "carry"],
              "manual todo reorder reaches the shared snapshot")
        try await files.write(replacement)
        check(try PlannerWidgetStore.read(from: shared).todosWeek.isEmpty, "clearing todos removes stale widget content")
        check(counter.value == 5, "todo add, reorder and clear each trigger reload")

        let blocked = scratch.appendingPathComponent("blocked")
        try Data("file, not directory".utf8).write(to: blocked)
        let retryFiles = PlannerFiles(directory: app, widgetDirectory: blocked, onWidgetChange: { counter.increment() })
        try await retryFiles.write(json)
        check(try String(contentsOf: original, encoding: .utf8) == json, "widget failure does not fail a successful app save")
        try FileManager.default.removeItem(at: blocked)
        _ = try await retryFiles.read()
        check(try PlannerWidgetStore.read(from: blocked) == data, "next read repairs a failed widget sync")
        check(counter.value == 6, "retry requests reload only after successful publication")

        let corrupt = scratch.appendingPathComponent("corrupt")
        try FileManager.default.createDirectory(at: corrupt, withIntermediateDirectories: true)
        try Data("not JSON".utf8).write(to: corrupt.appendingPathComponent(PlannerWidgetStore.filename))
        do {
            _ = try PlannerWidgetStore.read(from: corrupt)
            preconditionFailure("Corrupt cache must report an error rather than fabricated goals")
        } catch { checks += 1 }
        print("Widget data tests passed: \(checks) checks (dates, DST, projection, upgrade, save/import/delete, retry).")
    }
}
