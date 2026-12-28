import Foundation

// MARK: - Persistent Data Schema (100% compatible with planner-v1.json)

struct PlannerData: Codable, Equatable {
    struct HalfGoal: Codable, Equatable, Identifiable {
        var id: String
        var title: String
        var note: String
        var progress: Double
        var hy: Int
        var hh: Int

        var done: Bool { progress >= 100 }

        init(id: String = UUID().uuidString, title: String, note: String = "", progress: Double = 0, hy: Int, hh: Int) {
            self.id = id
            self.title = title
            self.note = note
            self.progress = progress
            self.hy = hy
            self.hh = hh
        }

        private enum CodingKeys: String, CodingKey {
            case id, title, note, progress, hy, hh
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            title = try c.decode(String.self, forKey: .title)
            note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
            progress = try c.decode(Double.self, forKey: .progress)
            hy = try c.decode(Int.self, forKey: .hy)
            hh = try c.decode(Int.self, forKey: .hh)
        }

        func progressForCompletion(_ completed: Bool) -> Double {
            if done == completed { return progress }
            return completed ? 100 : 0
        }
    }

    struct TaskItem: Codable, Equatable, Identifiable, PlannerTimedTodo {
        var id: String
        var text: String
        var done: Bool
        var recentSince: TimeInterval?
        var finishedAt: TimeInterval?

        init(id: String = UUID().uuidString, text: String, done: Bool = false) {
            self.id = id
            self.text = text
            self.done = done
        }
    }

    struct WeekPlan: Codable, Equatable {
        var goals: [TaskItem]

        init(goals: [TaskItem] = []) {
            self.goals = goals
        }
    }

    struct DayPlan: Codable, Equatable {
        var mit: String

        init(mit: String) {
            self.mit = mit
        }
    }

    struct DayTodos: Codable, Equatable {
        var items: [TaskItem]
        var issued: [String]

        init(items: [TaskItem] = [], issued: [String] = []) {
            self.items = items
            self.issued = issued
        }
    }

    struct RecurringPhase: Codable, Equatable, Identifiable {
        var start: String
        var intervalDays: Int

        var id: String { "\(start)-\(intervalDays)" }
    }

    enum RepeatFrequency: String, Codable, CaseIterable, Identifiable {
        case daily
        case interval
        case weekdays
        case weekly
        case monthly

        var id: String { rawValue }

        var title: String {
            switch self {
            case .daily: return "每天"
            case .interval: return "每 N 天"
            case .weekdays: return "工作日"
            case .weekly: return "每周"
            case .monthly: return "每月"
            }
        }
    }

    struct RecurringRule: Codable, Equatable, Identifiable {
        var id: String
        var text: String
        var frequency: RepeatFrequency
        var start: String
        var intervalDays: Int?
        var phases: [RecurringPhase]?

        init(
            id: String = UUID().uuidString,
            text: String,
            frequency: RepeatFrequency,
            start: String,
            intervalDays: Int? = nil,
            phases: [RecurringPhase]? = nil
        ) {
            self.id = id
            self.text = text
            self.frequency = frequency
            self.start = start
            self.intervalDays = intervalDays
            self.phases = phases
        }

        func frequencyLabel(calendar: Calendar = PlannerCalendar.gregorian()) -> String {
            switch frequency {
            case .daily:
                return "每天"
            case .interval:
                return "每 \(intervalDays ?? 2) 天"
            case .weekdays:
                return "工作日"
            case .weekly:
                if let date = PlannerCalendar.date(fromDayKey: start, calendar: calendar) {
                    return "每周\(PlannerCalendar.weekdayChar(for: date, calendar: calendar))"
                }
                return "每周"
            case .monthly:
                let day = Int(start.suffix(2)) ?? 1
                return "每月 \(day) 日" + (day > 28 ? "（短月取月末）" : "")
            }
        }
    }

    var goals: [HalfGoal]
    var weeks: [String: WeekPlan]
    var days: [String: DayPlan]
    var todosWeek: [String: [TaskItem]]
    var recentOrder: [String]?
    var todosLong: [TaskItem]
    var todosDay: [String: DayTodos]
    var recurringTodos: [RecurringRule]

    static let empty = PlannerData(
        goals: [],
        weeks: [:],
        days: [:],
        todosWeek: [:],
        todosLong: [],
        todosDay: [:],
        recurringTodos: []
    )

    private enum CodingKeys: String, CodingKey {
        case goals, weeks, days, todosWeek, todosLong, todosDay, recurringTodos, recentOrder
    }

    init(
        goals: [HalfGoal] = [],
        weeks: [String: WeekPlan] = [:],
        days: [String: DayPlan] = [:],
        todosWeek: [String: [TaskItem]] = [:],
        todosLong: [TaskItem] = [],
        todosDay: [String: DayTodos] = [:],
        recurringTodos: [RecurringRule] = []
    ) {
        self.goals = goals
        self.weeks = weeks
        self.days = days
        self.todosWeek = todosWeek
        self.todosLong = todosLong
        self.todosDay = todosDay
        self.recurringTodos = recurringTodos
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        goals = try c.decode([HalfGoal].self, forKey: .goals)
        weeks = try c.decode([String: WeekPlan].self, forKey: .weeks)
        days = try c.decode([String: DayPlan].self, forKey: .days)
        todosWeek = try c.decode([String: [TaskItem]].self, forKey: .todosWeek)
        recentOrder = try c.decodeIfPresent([String].self, forKey: .recentOrder)
        todosLong = try c.decode([TaskItem].self, forKey: .todosLong)
        todosDay = try c.decodeIfPresent([String: DayTodos].self, forKey: .todosDay) ?? [:]
        recurringTodos = try c.decodeIfPresent([RecurringRule].self, forKey: .recurringTodos) ?? []
    }
}

enum PlannerDataError: LocalizedError {
    case invalidData

    var errorDescription: String? {
        switch self {
        case .invalidData:
            return "数据格式不完整或不正确，原数据未被覆盖。请检查备份文件。"
        }
    }
}

extension PlannerData {
    static let maxTextLength = 100_000

    func validated(calendar: Calendar = PlannerCalendar.gregorian()) throws -> PlannerData {
        var out = PlannerData.empty

        func validId(_ s: String) -> Bool { !s.isEmpty && s.count <= 200 }
        func validText(_ s: String) -> Bool { s.count <= Self.maxTextLength }

        var goalIds = Set<String>()
        out.goals = try goals.map { g in
            guard validId(g.id), !goalIds.contains(g.id),
                  validText(g.title), validText(g.note),
                  g.progress.isFinite, g.progress >= 0, g.progress <= 100,
                  g.hy >= 1000, g.hy <= 9999,
                  (g.hh == 0 || g.hh == 1) else {
                throw PlannerDataError.invalidData
            }
            goalIds.insert(g.id)
            return g
        }

        func validateTasks(_ items: [TaskItem], sharedIds: inout Set<String>) throws -> [TaskItem] {
            try items.map { item in
                guard validId(item.id), !sharedIds.contains(item.id), validText(item.text) else {
                    throw PlannerDataError.invalidData
                }
                sharedIds.insert(item.id)
                return item
            }
        }

        for (key, week) in weeks {
            guard PlannerCalendar.isValidWeekKey(key) else { throw PlannerDataError.invalidData }
            var localIds = Set<String>()
            out.weeks[key] = WeekPlan(goals: try validateTasks(week.goals, sharedIds: &localIds))
        }

        for (key, day) in days {
            guard PlannerCalendar.isValidDayKey(key, calendar: calendar), validText(day.mit) else {
                throw PlannerDataError.invalidData
            }
            out.days[key] = day
        }

        var todoIds = Set<String>()
        for key in todosWeek.keys.sorted() {
            guard PlannerCalendar.isValidWeekKey(key) else { throw PlannerDataError.invalidData }
            out.todosWeek[key] = try validateTasks(todosWeek[key] ?? [], sharedIds: &todoIds)
        }

        var seen = Set<String>()
        out.recentOrder = recentOrder?.filter { todoIds.contains($0) && seen.insert($0).inserted }
        out.todosLong = try validateTasks(todosLong, sharedIds: &todoIds)

        for key in todosDay.keys.sorted() {
            guard PlannerCalendar.isValidDayKey(key, calendar: calendar),
                  let day = todosDay[key] else { throw PlannerDataError.invalidData }
            guard day.issued.allSatisfy(validId), Set(day.issued).count == day.issued.count else {
                throw PlannerDataError.invalidData
            }
            out.todosDay[key] = DayTodos(
                items: try validateTasks(day.items, sharedIds: &todoIds),
                issued: day.issued
            )
        }

        var ruleIds = Set<String>()
        out.recurringTodos = try recurringTodos.map { rule in
            guard validId(rule.id), !ruleIds.contains(rule.id),
                  validText(rule.text), !rule.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  PlannerCalendar.isValidDayKey(rule.start, calendar: calendar) else {
                throw PlannerDataError.invalidData
            }
            ruleIds.insert(rule.id)
            var clean = RecurringRule(id: rule.id, text: rule.text, frequency: rule.frequency, start: rule.start)
            if rule.frequency == .interval {
                guard let interval = rule.intervalDays, interval > 0 else {
                    throw PlannerDataError.invalidData
                }
                clean.intervalDays = interval
                if let phases = rule.phases, !phases.isEmpty {
                    var previous = rule.start
                    clean.phases = try phases.map { phase in
                        guard PlannerCalendar.isValidDayKey(phase.start, calendar: calendar),
                              phase.start > previous,
                              phase.intervalDays > 0 else {
                            throw PlannerDataError.invalidData
                        }
                        previous = phase.start
                        return phase
                    }
                }
            }
            return clean
        }

        return out
    }
}

// MARK: - Rolling todos

enum TodoList: String, CaseIterable, Identifiable {
    case recent = "近期"
    case long = "长期"
    var id: Self { self }
}

extension PlannerData {
    struct HistoryEntry: Identifiable {
        let item: TaskItem
        let week: String?
        var id: String { item.id }
        var date: Date? {
            item.done ? item.finishedAt.map(Date.init(timeIntervalSince1970:)) : item.fadesAt
        }
    }

    // Legacy files have no creation time. Only this week's open tasks get a
    // fresh window. Never reset a timestamp or manufacture historical dates.
    mutating func prepareRecentTodos(at now: Date, calendar: Calendar = PlannerCalendar.gregorian()) {
        let current = PlannerCalendar.weekKey(from: now, calendar: calendar)
        for key in todosWeek.keys where key >= current {
            guard var tasks = todosWeek[key], let monday = PlannerCalendar.monday(ofWeekKey: key, calendar: calendar) else { continue }
            for index in tasks.indices where !tasks[index].done && tasks[index].recentSince == nil {
                tasks[index].recentSince = (key == current ? now : monday).timeIntervalSince1970
            }
            todosWeek[key] = tasks
        }
        if recentOrder == nil { recentOrder = [] }
    }

    func recentTodos(at date: Date) -> [TaskItem] {
        TaskItem.recent(in: todosWeek, order: recentOrder, at: date)
    }

    func history(completed: Bool, at date: Date) -> [HistoryEntry] {
        var entries: [HistoryEntry] = []
        for week in todosWeek.keys.sorted(by: >) {
            for item in todosWeek[week] ?? [] where item.done == completed {
                if !completed, let end = item.fadesAt, end > date { continue }
                entries.append(HistoryEntry(item: item, week: week))
            }
        }
        if completed {
            entries += todosLong.filter(\.done).map { HistoryEntry(item: $0, week: nil) }
        }
        return entries.sorted {
            ($0.date ?? $0.week.flatMap { PlannerCalendar.monday(ofWeekKey: $0) } ?? .distantPast) >
            ($1.date ?? $1.week.flatMap { PlannerCalendar.monday(ofWeekKey: $0) } ?? .distantPast)
        }
    }

    mutating func editTodo(id: String, change: (inout TaskItem) -> Void) {
        if let i = todosLong.firstIndex(where: { $0.id == id }) {
            change(&todosLong[i])
        } else if let key = todoWeek(id: id), let i = todosWeek[key]?.firstIndex(where: { $0.id == id }) {
            change(&todosWeek[key]![i])
        }
    }

    private func todoWeek(id: String) -> String? {
        todosWeek.first { $0.value.contains { $0.id == id } }?.key
    }

    @discardableResult
    mutating func removeTodo(id: String) -> TaskItem? {
        if let i = todosLong.firstIndex(where: { $0.id == id }) {
            return todosLong.remove(at: i)
        }
        guard let key = todoWeek(id: id), let index = todosWeek[key]?.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = todosWeek[key]?.remove(at: index)
        if todosWeek[key]?.isEmpty == true { todosWeek.removeValue(forKey: key) }
        recentOrder?.removeAll { $0 == id }
        return removed
    }

    mutating func insertTodo(_ item: TaskItem, into list: TodoList, at date: Date) {
        var task = item
        task.done = false
        task.finishedAt = nil
        task.recentSince = list == .recent ? date.timeIntervalSince1970 : nil
        if list == .recent {
            let key = PlannerCalendar.weekKey(from: date)
            todosWeek[key, default: []].insert(task, at: 0)
            recentOrder = [task.id] + (recentOrder ?? [])
        } else {
            todosLong.append(task)
        }
    }

    mutating func moveTodo(id: String, into list: TodoList, at date: Date, text: String? = nil) {
        guard var item = removeTodo(id: id) else { return }
        if let text { item.text = text }
        insertTodo(item, into: list, at: date)
    }

    mutating func moveTodoToTodayFocus(id: String, text: String, replacing expected: String, at date: Date) -> Bool {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = PlannerCalendar.dayKey(from: date)
        // Both the current focus and a recent task's eligibility can change while a dialog is open.
        guard !clean.isEmpty, clean.count <= Self.maxTextLength, (days[key]?.mit ?? "") == expected,
              todosLong.contains(where: { $0.id == id && !$0.done }) ||
              recentTodos(at: date).contains(where: { $0.id == id }) else { return false }
        removeTodo(id: id)
        days[key] = DayPlan(mit: clean)
        return true
    }

    mutating func addGoals(week: String, text: String, fromLong ids: Set<String>) {
        var goals = weeks[week]?.goals ?? []
        if !text.isEmpty { goals.append(TaskItem(text: text)) }
        for item in todosLong where ids.contains(item.id) && !item.done {
            goals.append(TaskItem(text: item.text))
        }
        todosLong.removeAll { ids.contains($0.id) && !$0.done }
        if !goals.isEmpty { weeks[week] = WeekPlan(goals: goals) }
    }
}

// MARK: - Calendar & Time Dimensions

struct PlannerHalfYear: Equatable, Hashable {
    let year: Int
    let half: Int // 0 = H1 (Jan-Jun), 1 = H2 (Jul-Dec)

    var label: String {
        "\(year) \(half == 0 ? "上" : "下")半年"
    }

    var shortCode: String {
        "\(year) · \(half == 0 ? "H1" : "H2")"
    }

    func shifted(by offset: Int) -> PlannerHalfYear {
        var total = year * 2 + half + offset
        let newHalf = ((total % 2) + 2) % 2
        total = (total - newHalf) / 2
        return PlannerHalfYear(year: total, half: newHalf)
    }

    func startDate(calendar: Calendar = PlannerCalendar.gregorian()) -> Date {
        calendar.date(from: DateComponents(year: year, month: half * 6 + 1, day: 1))!
    }

    func exclusiveEndDate(calendar: Calendar = PlannerCalendar.gregorian()) -> Date {
        calendar.date(byAdding: .month, value: 6, to: startDate(calendar: calendar))!
    }

    func lastDay(calendar: Calendar = PlannerCalendar.gregorian()) -> Date {
        calendar.date(byAdding: .day, value: -1, to: exclusiveEndDate(calendar: calendar))!
    }

    func weeks(calendar: Calendar = PlannerCalendar.gregorian()) -> [PlannerWeekInfo] {
        var result: [PlannerWeekInfo] = []
        let end = lastDay(calendar: calendar)
        var monday = PlannerCalendar.monday(of: startDate(calendar: calendar), calendar: calendar)
        while monday <= end {
            let days = (0..<7).map { PlannerCalendar.addDays($0, to: monday, calendar: calendar) }
            let dayKeys = days.map { PlannerCalendar.dayKey(from: $0, calendar: calendar) }
            let thursday = days[3]
            let key = PlannerCalendar.weekKey(from: monday, calendar: calendar)
            let wno = PlannerCalendar.isoWeekNumber(of: monday, calendar: calendar)
            let mStart = calendar.component(.month, from: days[0])
            let dStart = calendar.component(.day, from: days[0])
            let mEnd = calendar.component(.month, from: days[6])
            let dEnd = calendar.component(.day, from: days[6])
            let range = "\(mStart)/\(dStart)–\(mEnd)/\(dEnd)"
            let month = calendar.component(.month, from: thursday)
            result.append(PlannerWeekInfo(
                key: key,
                weekNumber: wno,
                monday: monday,
                days: days,
                dayKeys: dayKeys,
                rangeLabel: range,
                month: month
            ))
            monday = PlannerCalendar.addDays(7, to: monday, calendar: calendar)
        }
        return result
    }
}

struct PlannerWeekInfo: Equatable, Identifiable {
    let key: String
    let weekNumber: Int
    let monday: Date
    let days: [Date]
    let dayKeys: [String]
    let rangeLabel: String
    let month: Int // 1..12

    var id: String { key }
}

// Cache dates only. Goals and completion state always come from the live plan.
struct PlannerHalfWeekCache {
    private var entry: (half: PlannerHalfYear, calendar: Calendar, weeks: [PlannerWeekInfo])?

    mutating func weeks(for half: PlannerHalfYear, calendar: Calendar = PlannerCalendar.gregorian()) -> [PlannerWeekInfo] {
        if let entry, entry.half == half, entry.calendar == calendar {
            return entry.weeks
        }
        let weeks = half.weeks(calendar: calendar)
        entry = (half, calendar, weeks)
        return weeks
    }
}

enum PlannerCalendar {
    static let weekdayChars = ["一", "二", "三", "四", "五", "六", "日"]

    static func gregorian(timeZone: TimeZone = .current) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        return cal
    }

    static func iso8601(timeZone: TimeZone = .current) -> Calendar {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = timeZone
        return cal
    }

    static func dayKey(from date: Date, calendar: Calendar = gregorian()) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 2026, c.month ?? 1, c.day ?? 1)
    }

    static func date(fromDayKey key: String, calendar: Calendar = gregorian()) -> Date? {
        let parts = key.split(separator: "-")
        guard parts.count == 3,
              parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let y = Int(parts[0]), y >= 1000,
              let m = Int(parts[1]), (1...12).contains(m),
              let d = Int(parts[2]), (1...31).contains(d) else {
            return nil
        }
        var comp = DateComponents()
        comp.year = y
        comp.month = m
        comp.day = d
        comp.hour = 0
        comp.minute = 0
        comp.second = 0
        guard let date = calendar.date(from: comp),
              dayKey(from: date, calendar: calendar) == key else {
            return nil
        }
        return date
    }

    static func isValidDayKey(_ key: String, calendar: Calendar = gregorian()) -> Bool {
        date(fromDayKey: key, calendar: calendar) != nil
    }

    static func addDays(_ offset: Int, to date: Date, calendar: Calendar = gregorian()) -> Date {
        calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: date))!
    }

    static func addDays(_ offset: Int, toDayKey key: String, calendar: Calendar = gregorian()) -> String? {
        guard let d = date(fromDayKey: key, calendar: calendar) else { return nil }
        return dayKey(from: addDays(offset, to: d, calendar: calendar), calendar: calendar)
    }

    static func weekdayIndex(for date: Date, calendar: Calendar = gregorian()) -> Int {
        // 0 = Monday ... 6 = Sunday
        (calendar.component(.weekday, from: date) + 5) % 7
    }

    static func weekdayChar(for date: Date, calendar: Calendar = gregorian()) -> String {
        weekdayChars[weekdayIndex(for: date, calendar: calendar)]
    }

    static func monday(of date: Date, calendar: Calendar = gregorian()) -> Date {
        let start = calendar.startOfDay(for: date)
        return addDays(-weekdayIndex(for: start, calendar: calendar), to: start, calendar: calendar)
    }

    static func weekKey(from date: Date, calendar: Calendar = gregorian()) -> String {
        let iso = iso8601(timeZone: calendar.timeZone)
        let y = iso.component(.yearForWeekOfYear, from: date)
        let w = iso.component(.weekOfYear, from: date)
        return String(format: "%04d-W%02d", y, w)
    }

    static func isoWeekNumber(of date: Date, calendar: Calendar = gregorian()) -> Int {
        iso8601(timeZone: calendar.timeZone).component(.weekOfYear, from: date)
    }

    static func monday(ofWeekKey key: String, calendar: Calendar = gregorian()) -> Date? {
        let parts = key.components(separatedBy: "-W")
        guard parts.count == 2,
              parts[0].count == 4, parts[1].count == 2,
              let year = Int(parts[0]), year >= 1000,
              let week = Int(parts[1]), (1...53).contains(week) else {
            return nil
        }
        guard let jan4 = calendar.date(from: DateComponents(year: year, month: 1, day: 4)) else { return nil }
        let firstMonday = monday(of: jan4, calendar: calendar)
        let candidate = addDays((week - 1) * 7, to: firstMonday, calendar: calendar)
        guard weekKey(from: candidate, calendar: calendar) == key else { return nil }
        return candidate
    }

    static func isValidWeekKey(_ key: String, calendar: Calendar = gregorian()) -> Bool {
        monday(ofWeekKey: key, calendar: calendar) != nil
    }

    static func weekInfo(forKey key: String, calendar: Calendar = gregorian()) -> PlannerWeekInfo? {
        guard let mon = monday(ofWeekKey: key, calendar: calendar) else { return nil }
        let days = (0..<7).map { addDays($0, to: mon, calendar: calendar) }
        let dayKeys = days.map { dayKey(from: $0, calendar: calendar) }
        let mStart = calendar.component(.month, from: days[0])
        let dStart = calendar.component(.day, from: days[0])
        let mEnd = calendar.component(.month, from: days[6])
        let dEnd = calendar.component(.day, from: days[6])
        return PlannerWeekInfo(
            key: key,
            weekNumber: isoWeekNumber(of: mon, calendar: calendar),
            monday: mon,
            days: days,
            dayKeys: dayKeys,
            rangeLabel: "\(mStart)/\(dStart)–\(mEnd)/\(dEnd)",
            month: calendar.component(.month, from: days[3])
        )
    }

    static func previousWeekKey(before key: String, calendar: Calendar = gregorian()) -> String? {
        guard let mon = monday(ofWeekKey: key, calendar: calendar) else { return nil }
        return weekKey(from: addDays(-7, to: mon, calendar: calendar), calendar: calendar)
    }

    static func halfYear(for date: Date, offset: Int = 0, calendar: Calendar = gregorian()) -> PlannerHalfYear {
        let y = calendar.component(.year, from: date)
        let m = calendar.component(.month, from: date)
        return PlannerHalfYear(year: y, half: m <= 6 ? 0 : 1).shifted(by: offset)
    }

    static func halfYear(containingWeekKey key: String, calendar: Calendar = gregorian()) -> PlannerHalfYear? {
        guard let mon = monday(ofWeekKey: key, calendar: calendar) else { return nil }
        let thursday = addDays(3, to: mon, calendar: calendar)
        return halfYear(for: thursday, calendar: calendar)
    }

    static func headerDateLabel(for date: Date, calendar: Calendar = gregorian()) -> String {
        let m = calendar.component(.month, from: date)
        let d = calendar.component(.day, from: date)
        return "\(m)月\(d)日 · 周\(weekdayChar(for: date, calendar: calendar))"
    }

    static func shortDayLabel(forDayKey key: String, calendar: Calendar = gregorian()) -> String {
        guard let date = date(fromDayKey: key, calendar: calendar) else { return key }
        let m = calendar.component(.month, from: date)
        let d = calendar.component(.day, from: date)
        return "\(m)月\(d)日 周\(weekdayChar(for: date, calendar: calendar))"
    }

    static func relativeDayTag(forDayKey key: String, relativeTo todayKey: String, calendar: Calendar = gregorian()) -> String? {
        if key == todayKey { return "今天" }
        if addDays(-1, toDayKey: todayKey, calendar: calendar) == key { return "昨天" }
        if addDays(-2, toDayKey: todayKey, calendar: calendar) == key { return "前天" }
        return nil
    }

    static func elapsedProgress(start: Date, end: Date, now: Date) -> (fraction: Double, percent: Int) {
        let total = end.timeIntervalSince(start)
        guard total > 0 else { return (0, 0) }
        let fraction = min(1, max(0, now.timeIntervalSince(start) / total))
        return (fraction, Int((fraction * 100).rounded(.down)))
    }
}

// MARK: - Recurring Habits Engine

enum PlannerRecurrence {
    private static func utcEpochDays(forDayKey key: String) -> Int? {
        let parts = key.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let date = cal.date(from: DateComponents(year: y, month: m, day: d)) else { return nil }
        return Int(floor(date.timeIntervalSince1970 / 86_400))
    }

    static func isDue(_ rule: PlannerData.RecurringRule, on date: Date, dayKey: String, calendar: Calendar = PlannerCalendar.gregorian()) -> Bool {
        if dayKey < rule.start { return false }
        switch rule.frequency {
        case .daily:
            return true
        case .interval:
            var activeStart = rule.start
            var activeInterval = rule.intervalDays ?? 1
            for phase in rule.phases ?? [] {
                if phase.start > dayKey { break }
                activeStart = phase.start
                activeInterval = phase.intervalDays
            }
            guard activeInterval > 0,
                  let targetDays = utcEpochDays(forDayKey: dayKey),
                  let startDays = utcEpochDays(forDayKey: activeStart) else { return false }
            let diff = targetDays - startDays
            return diff >= 0 && diff % activeInterval == 0
        case .weekdays:
            let idx = PlannerCalendar.weekdayIndex(for: date, calendar: calendar)
            return idx >= 0 && idx <= 4
        case .weekly:
            guard let startDate = PlannerCalendar.date(fromDayKey: rule.start, calendar: calendar) else { return false }
            return PlannerCalendar.weekdayIndex(for: date, calendar: calendar) == PlannerCalendar.weekdayIndex(for: startDate, calendar: calendar)
        case .monthly:
            guard let startDay = Int(rule.start.suffix(2)) else { return false }
            let range = calendar.range(of: .day, in: .month, for: date)
            let lastDay = range?.upperBound.advanced(by: -1) ?? 28
            let currentDay = calendar.component(.day, from: date)
            return currentDay == min(startDay, lastDay)
        }
    }

    @discardableResult
    static func issueDueHabits(into data: inout PlannerData, on now: Date, calendar: Calendar = PlannerCalendar.gregorian()) -> Bool {
        let key = PlannerCalendar.dayKey(from: now, calendar: calendar)
        var dayTodos = data.todosDay[key] ?? PlannerData.DayTodos()
        var issuedSet = Set(dayTodos.issued)
        var changed = false

        for rule in data.recurringTodos {
            if issuedSet.contains(rule.id) { continue }
            guard isDue(rule, on: now, dayKey: key, calendar: calendar) else { continue }
            dayTodos.issued.append(rule.id)
            issuedSet.insert(rule.id)
            dayTodos.items.append(PlannerData.TaskItem(id: UUID().uuidString, text: rule.text, done: false))
            changed = true
        }

        if changed {
            data.todosDay[key] = dayTodos
        }
        return changed
    }

    static func previewItemID(dayKey: String, ruleID: String) -> String {
        "preview:\(dayKey):\(ruleID)"
    }

    static func ruleID(fromPreviewItemID id: String, dayKey: String) -> String? {
        let prefix = "preview:\(dayKey):"
        guard id.hasPrefix(prefix) else { return nil }
        return String(id.dropFirst(prefix.count))
    }

    static func habitSnapshot(
        in data: PlannerData,
        forDayKey dayKey: String,
        todayKey: String,
        calendar: Calendar = PlannerCalendar.gregorian()
    ) -> PlannerDailyHabitSnapshot {
        if let recorded = data.todosDay[dayKey] {
            return PlannerDailyHabitSnapshot(dayKey: dayKey, items: recorded.items, isRecorded: true)
        }
        guard dayKey <= todayKey,
              let date = PlannerCalendar.date(fromDayKey: dayKey, calendar: calendar) else {
            return PlannerDailyHabitSnapshot(dayKey: dayKey, items: [], isRecorded: false)
        }
        let previewItems = data.recurringTodos
            .filter { isDue($0, on: date, dayKey: dayKey, calendar: calendar) }
            .map { PlannerData.TaskItem(id: previewItemID(dayKey: dayKey, ruleID: $0.id), text: $0.text, done: false) }
        return PlannerDailyHabitSnapshot(dayKey: dayKey, items: previewItems, isRecorded: false)
    }

    @discardableResult
    static func toggleHabit(
        in data: inout PlannerData,
        id: String,
        forDayKey dayKey: String,
        todayKey: String,
        calendar: Calendar = PlannerCalendar.gregorian()
    ) -> Bool {
        guard dayKey <= todayKey else { return false }
        if var recorded = data.todosDay[dayKey] {
            guard let idx = recorded.items.firstIndex(where: { $0.id == id }) else { return false }
            recorded.items[idx].done.toggle()
            data.todosDay[dayKey] = recorded
            return true
        }
        guard let ruleId = ruleID(fromPreviewItemID: id, dayKey: dayKey),
              let date = PlannerCalendar.date(fromDayKey: dayKey, calendar: calendar) else {
            return false
        }
        issueDueHabits(into: &data, on: date, calendar: calendar)
        guard var materialized = data.todosDay[dayKey],
              let idx = materialized.issued.firstIndex(of: ruleId),
              materialized.items.indices.contains(idx) else {
            return false
        }
        materialized.items[idx].done.toggle()
        data.todosDay[dayKey] = materialized
        return true
    }
}

struct PlannerDailyHabitSnapshot: Equatable {
    let dayKey: String
    let items: [PlannerData.TaskItem]
    let isRecorded: Bool

    var doneCount: Int { items.filter(\.done).count }
    var totalCount: Int { items.count }
    var isAllDone: Bool { totalCount > 0 && doneCount == totalCount }
    var completionFraction: Double {
        guard totalCount > 0 else { return 0 }
        return Double(doneCount) / Double(totalCount)
    }
    var completionPercent: Int {
        guard totalCount > 0 else { return 0 }
        return Int((completionFraction * 100).rounded())
    }
}
