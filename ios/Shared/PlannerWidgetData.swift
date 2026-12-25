import Foundation

// Both the app and WidgetKit project the same rolling list from the v1 week buckets.
protocol PlannerTimedTodo {
    var id: String { get }
    var done: Bool { get }
    var recentSince: TimeInterval? { get }
}

extension PlannerTimedTodo {
    var fadesAt: Date? {
        recentSince.map { Date(timeIntervalSince1970: $0 + 168 * 3600) }
    }

    static func recent(in buckets: [String: [Self]], order: [String]?, at date: Date) -> [Self] {
        let visible = buckets.keys.sorted(by: >).flatMap { buckets[$0] ?? [] }.filter { task in
            guard !task.done, let start = task.recentSince, let end = task.fadesAt else { return false }
            return start <= date.timeIntervalSince1970 && date < end
        }
        guard let order, !order.isEmpty else { return visible }
        var remaining = Dictionary(visible.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return order.compactMap { remaining.removeValue(forKey: $0) } + visible.filter { remaining[$0.id] != nil }
    }
}

enum PlannerLink {
    static let currentWeekTodos = URL(string: "shiguangplanner://todos/current-week")!
}

enum PlannerWidgetPeriod: String, CaseIterable {
    // Preserve the original kind so installed widgets become the today card.
    case today = "PlannerGoals"
    case week = "PlannerWeekGoals"
    case half = "PlannerHalfGoals"
    case todos = "PlannerWeekTodos"

    var title: String {
        switch self {
        case .today: return "今日目标"
        case .week: return "本周目标"
        case .half: return "半年目标"
        case .todos: return "近期待办"
        }
    }

    func visibleLimit(large: Bool) -> Int {
        switch self {
        case .today: return 1
        case .week: return large ? 4 : 3
        case .half: return large ? 4 : 3
        case .todos: return large ? 4 : 3
        }
    }
}

// A read-only projection. The app's original planner-v1.json remains authoritative.
struct PlannerWidgetData: Codable, Equatable {
    struct Goal: Codable, Equatable, Identifiable {
        let id: String
        let title: String
        let progress: Double
        let hy: Int
        let hh: Int

        var done: Bool { progress >= 100 }
    }

    struct Task: Codable, Equatable, Identifiable, PlannerTimedTodo {
        let id: String
        let text: String
        let done: Bool
        var recentSince: TimeInterval?
    }

    struct Week: Codable, Equatable { let goals: [Task] }
    struct Day: Codable, Equatable { let mit: String }

    var goals: [Goal]
    var weeks: [String: Week]
    var days: [String: Day]
    var todosWeek: [String: [Task]] = [:]
    var recentOrder: [String]?

    static let empty = PlannerWidgetData(goals: [], weeks: [:], days: [:])

    func summary(at date: Date, timeZone: TimeZone = .current) -> PlannerWidgetSummary {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var iso = Calendar(identifier: .iso8601)
        iso.timeZone = timeZone
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)
        let day = calendar.component(.day, from: date)
        let half = month <= 6 ? 0 : 1
        let dayKey = String(format: "%04d-%02d-%02d", year, month, day)
        let weekKey = String(format: "%04d-W%02d", iso.component(.yearForWeekOfYear, from: date),
                             iso.component(.weekOfYear, from: date))
        let weekInterval = iso.dateInterval(of: .weekOfYear, for: date)!
        let halfStart = calendar.date(from: DateComponents(year: year, month: half * 6 + 1, day: 1))!
        let halfEnd = calendar.date(byAdding: .month, value: 6, to: halfStart)!
        return PlannerWidgetSummary(date: date, dayKey: dayKey, weekKey: weekKey,
                                    dateLabel: "\(month)月\(day)日",
                                    halfLabel: "\(year) \(half == 0 ? "上" : "下")半年",
                                    today: days[dayKey]?.mit ?? "",
                                    week: weeks[weekKey]?.goals ?? [],
                                    half: goals.filter { $0.hy == year && $0.hh == half },
                                    todos: recentOrder == nil ? (todosWeek[weekKey] ?? []) :
                                        Task.recent(in: todosWeek, order: recentOrder, at: date),
                                    weekTime: PlannerTimeProgress(start: weekInterval.start, end: weekInterval.end, now: date),
                                    halfTime: PlannerTimeProgress(start: halfStart, end: halfEnd, now: date))
    }

    func refreshDates(from now: Date) -> [Date] {
        let changes = Task.recent(in: todosWeek, order: recentOrder, at: now).compactMap(\.fadesAt)
        return Array(Set(Self.timelineDates(from: now) + changes)).sorted()
    }

    static func timelineDates(from now: Date, timeZone: TimeZone = .current) -> [Date] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let start = calendar.startOfDay(for: now)
        let hour = calendar.dateInterval(of: .hour, for: now)!.start
        // Hourly time progress, plus midnight fallbacks if a daily reload is delayed.
        let hours = (1...24).compactMap { calendar.date(byAdding: .hour, value: $0, to: hour) }
        let midnights = (1...7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        return Array(Set([now] + hours + midnights)).sorted()
    }

    static func example(at date: Date) -> PlannerWidgetData {
        let period = empty.summary(at: date)
        let calendar = Calendar(identifier: .gregorian)
        return PlannerWidgetData(
            goals: [.init(id: "sample-half", title: "完成个人作品集", progress: 0,
                          hy: calendar.component(.year, from: date),
                          hh: calendar.component(.month, from: date) <= 6 ? 0 : 1)],
            weeks: [period.weekKey: .init(goals: [
                .init(id: "sample-week-1", text: "整理项目思路", done: true),
                .init(id: "sample-week-2", text: "完成第一版设计", done: false)
            ])],
            days: [period.dayKey: .init(mit: "专注完成最重要的一件事")],
            todosWeek: [period.weekKey: [
                .init(id: "sample-todo-2", text: "预约本周的时间", done: false),
                .init(id: "sample-todo-1", text: "整理待办清单", done: false)
            ]])
    }
}

extension PlannerWidgetData {
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        goals = try values.decode([Goal].self, forKey: .goals)
        weeks = try values.decode([String: Week].self, forKey: .weeks)
        days = try values.decode([String: Day].self, forKey: .days)
        // Installed goal-only snapshots predate the weekly todo widget.
        todosWeek = try values.decodeIfPresent([String: [Task]].self, forKey: .todosWeek) ?? [:]
        recentOrder = try values.decodeIfPresent([String].self, forKey: .recentOrder)
    }
}

struct PlannerWidgetSummary {
    let date: Date
    let dayKey: String
    let weekKey: String
    let dateLabel: String
    let halfLabel: String
    let today: String
    let week: [PlannerWidgetData.Task]
    let half: [PlannerWidgetData.Goal]
    let todos: [PlannerWidgetData.Task]
    let weekTime: PlannerTimeProgress
    let halfTime: PlannerTimeProgress
}

struct PlannerTimeProgress {
    let start: Date
    let end: Date
    let fraction: Double

    init(start: Date, end: Date, now: Date) {
        self.start = start
        self.end = end
        fraction = min(1, max(0, now.timeIntervalSince(start) / end.timeIntervalSince(start)))
    }

    var percent: Int { Int((fraction * 100).rounded(.down)) }
}

enum PlannerWidgetStore {
    static let filename = "widget-goals-v1.json"

    static var directory: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "PlannerAppGroup") as? String,
              !group.isEmpty else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    }

    static func read(from directory: URL) throws -> PlannerWidgetData {
        let data = try Data(contentsOf: directory.appendingPathComponent(filename))
        return try JSONDecoder().decode(PlannerWidgetData.self, from: data)
    }

    @discardableResult
    static func publish(_ json: String?, to directory: URL) throws -> Bool {
        let projection = try json.map { try JSONDecoder().decode(PlannerWidgetData.self, from: Data($0.utf8)) } ?? .empty
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(projection)
        let url = directory.appendingPathComponent(filename)
        if (try? Data(contentsOf: url)) == data { return false }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: url, options: .atomic)
        #endif
        return true
    }
}
