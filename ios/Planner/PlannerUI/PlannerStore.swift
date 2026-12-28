import Foundation
import SwiftUI
import UIKit
import WidgetKit

enum PlannerAssignDayMode {
    case replace
    case append
}

@MainActor
final class PlannerStore: ObservableObject {
    @Published private(set) var data: PlannerData = .empty
    @Published private(set) var now: Date = Date()
    @Published var weekTodoScrollTrigger: UUID?
    @Published private(set) var undoCompletionID: String?
    @Published var bannerError: String?
    @Published var toastMessage: String?

    private let files: PlannerFiles
    @Published private(set) var hasLoadedFromDisk = false
    private var loadTask: Task<Void, Never>?
    private var saveFailed = false
    private var saveTail: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var clockTask: Task<Void, Never>?
    private var currentWeeksCache = PlannerHalfWeekCache()
    private var otherWeeksCache = PlannerHalfWeekCache()

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    private static let decoder = JSONDecoder()

    init(files: PlannerFiles? = nil) {
        self.files = files ?? PlannerFiles(widgetDirectory: PlannerWidgetStore.directory, onWidgetChange: {
            WidgetCenter.shared.reloadAllTimelines()
        })
    }

    // MARK: - Derived Time Context

    var todayKey: String {
        PlannerCalendar.dayKey(from: now)
    }

    var yesterdayKey: String {
        PlannerCalendar.addDays(-1, toDayKey: todayKey) ?? todayKey
    }

    var currentWeekKey: String {
        PlannerCalendar.weekKey(from: now)
    }

    var currentWeekInfo: PlannerWeekInfo {
        let key = currentWeekKey
        let weeks = weeks(in: currentHalfYear)
        return weeks.first { $0.key == key } ?? PlannerCalendar.weekInfo(forKey: key) ?? weeks.first!
    }

    func weeks(in half: PlannerHalfYear) -> [PlannerWeekInfo] {
        half == currentHalfYear ? currentWeeksCache.weeks(for: half) : otherWeeksCache.weeks(for: half)
    }

    var currentHalfYear: PlannerHalfYear {
        PlannerCalendar.halfYear(for: now)
    }

    // MARK: - Derived Data Slices

    var todayMIT: String {
        data.days[todayKey]?.mit ?? ""
    }

    func dayMIT(for dayKey: String) -> String {
        data.days[dayKey]?.mit ?? ""
    }

    func weekGoals(for weekKey: String) -> [PlannerData.TaskItem] {
        data.weeks[weekKey]?.goals ?? []
    }

    var currentWeekGoals: [PlannerData.TaskItem] {
        weekGoals(for: currentWeekKey)
    }

    func halfGoals(for half: PlannerHalfYear) -> [PlannerData.HalfGoal] {
        data.goals.filter { $0.hy == half.year && $0.hh == half.half }
    }

    var todayHabits: [PlannerData.TaskItem] {
        data.todosDay[todayKey]?.items ?? []
    }

    func habitSnapshot(forDayKey dayKey: String) -> PlannerDailyHabitSnapshot {
        PlannerRecurrence.habitSnapshot(in: data, forDayKey: dayKey, todayKey: todayKey)
    }

    func habitFrequencyBadge(for item: PlannerData.TaskItem) -> String? {
        if let match = data.recurringTodos.first(where: { $0.text == item.text }) {
            return match.frequencyLabel()
        }
        return nil
    }

    var recentTodos: [PlannerData.TaskItem] { data.recentTodos(at: now) }
    var longTodos: [PlannerData.TaskItem] { data.todosLong.filter { !$0.done } }

    // MARK: - Lifecycle & Sync

    func loadIfNeeded() async {
        if hasLoadedFromDisk {
            await handleForegroundRefresh()
            return
        }
        if let existing = loadTask {
            await existing.value
            return
        }
        let task = Task { [weak self] in
            guard let self else { return }
            self.now = Date()
            do {
                if let raw = try await self.files.read() {
                    var parsed = try Self.decoder.decode(PlannerData.self, from: Data(raw.utf8)).validated()
                    let upgrading = parsed.recentOrder == nil
                    if upgrading {
                        try await self.files.preserveBeforeUpgrade()
                        parsed.prepareRecentTodos(at: self.now)
                    }
                    let issued = PlannerRecurrence.issueDueHabits(into: &parsed, on: self.now)
                    if issued || upgrading {
                        try await self.write(parsed)
                    }
                    self.data = parsed
                } else {
                    self.data = .empty
                    self.data.prepareRecentTodos(at: self.now)
                }
                self.hasLoadedFromDisk = true
                self.bannerError = nil
            } catch {
                self.bannerError = "未能读取本地计划数据：\(error.localizedDescription)"
            }
        }
        loadTask = task
        await task.value
        loadTask = nil
        if hasLoadedFromDisk {
            startClockLoop()
        }
    }

    func handleForegroundRefresh() async {
        guard hasLoadedFromDisk else { return }
        tickClock()
        await saveTail?.value
        // Keep widget snapshot fresh on foreground/day rollover.
        _ = try? await files.read()
        WidgetCenter.shared.reloadAllTimelines()
    }

    func handleBackgroundSync() {
        Task {
            await saveTail?.value
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    private func startClockLoop() {
        clockTask?.cancel()
        clockTask = Task { [weak self] in
            while !Task.isCancelled {
                let nextExpiry = self?.recentTodos.compactMap(\.fadesAt).min()
                let delay = max(0.1, min(60, nextExpiry?.timeIntervalSinceNow ?? 60))
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                guard !Task.isCancelled else { break }
                self?.tickClock()
            }
        }
    }

    private func tickClock() {
        let oldDay = todayKey
        now = Date()
        if todayKey != oldDay || data.todosDay[todayKey] == nil {
            mutate { draft in
                PlannerRecurrence.issueDueHabits(into: &draft, on: now)
            }
        }
    }

    func openCurrentWeekTodos() {
        tickClock()
        weekTodoScrollTrigger = UUID()
    }

    // MARK: - Day MIT (Daily Focus)

    func setDayMIT(_ text: String, for dayKey: String) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        mutate { draft in
            if cleaned.isEmpty {
                draft.days.removeValue(forKey: dayKey)
            } else {
                draft.days[dayKey] = PlannerData.DayPlan(mit: cleaned)
            }
        }
    }

    func assignGoal(_ goalText: String, toDayKey dayKey: String, mode: PlannerAssignDayMode) {
        let cleaned = goalText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        mutate(toast: "已安排到 \(PlannerCalendar.shortDayLabel(forDayKey: dayKey))") { draft in
            let existing = (draft.days[dayKey]?.mit ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            switch mode {
            case .replace:
                draft.days[dayKey] = PlannerData.DayPlan(mit: cleaned)
            case .append:
                if existing.isEmpty {
                    draft.days[dayKey] = PlannerData.DayPlan(mit: cleaned)
                } else {
                    draft.days[dayKey] = PlannerData.DayPlan(mit: "\(existing) · \(cleaned)")
                }
            }
        }
    }

    // MARK: - Week Goals

    func addWeekGoals(_ text: String = "", weekKey: String, fromLong ids: Set<String> = []) {
        mutate { draft in
            draft.addGoals(week: weekKey, text: text.trimmingCharacters(in: .whitespacesAndNewlines), fromLong: ids)
        }
    }

    func moveGoalToLong(id: String, text: String, weekKey: String) {
        mutate(toast: "已移入长期待办") { draft in
            guard let index = draft.weeks[weekKey]?.goals.firstIndex(where: { $0.id == id }) else { return }
            draft.weeks[weekKey]?.goals.remove(at: index)
            draft.todosLong.append(.init(text: text))
        }
    }

    func toggleWeekGoal(id: String, weekKey: String) {
        lightHaptic()
        mutate { draft in
            guard var plan = draft.weeks[weekKey],
                  let idx = plan.goals.firstIndex(where: { $0.id == id }) else { return }
            plan.goals[idx].done.toggle()
            draft.weeks[weekKey] = plan
        }
    }

    func updateWeekGoal(id: String, text: String, done: Bool, weekKey: String) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        mutate { draft in
            guard var plan = draft.weeks[weekKey],
                  let idx = plan.goals.firstIndex(where: { $0.id == id }) else { return }
            plan.goals[idx].text = cleaned
            plan.goals[idx].done = done
            draft.weeks[weekKey] = plan
        }
    }

    func deleteWeekGoal(id: String, weekKey: String) {
        mutate { draft in
            guard var plan = draft.weeks[weekKey] else { return }
            plan.goals.removeAll { $0.id == id }
            if plan.goals.isEmpty {
                draft.weeks.removeValue(forKey: weekKey)
            } else {
                draft.weeks[weekKey] = plan
            }
        }
    }

    func moveWeekGoals(weekKey: String, from source: IndexSet, to destination: Int) {
        mutate(toast: "已调整周目标顺序") { draft in
            guard var plan = draft.weeks[weekKey] else { return }
            plan.goals.move(fromOffsets: source, toOffset: destination)
            draft.weeks[weekKey] = plan
        }
    }

    // MARK: - Half-Year Goals

    func addHalfGoal(title: String, note: String, half: PlannerHalfYear) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        let cleanNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        mutate(toast: "已添加半年目标") { draft in
            draft.goals.append(PlannerData.HalfGoal(
                title: cleanTitle,
                note: cleanNote,
                progress: 0,
                hy: half.year,
                hh: half.half
            ))
        }
    }

    func updateHalfGoal(id: String, title: String, note: String, done: Bool) {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        let cleanNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        mutate(toast: "已保存半年目标") { draft in
            guard let idx = draft.goals.firstIndex(where: { $0.id == id }) else { return }
            draft.goals[idx].title = cleanTitle
            draft.goals[idx].note = cleanNote
            draft.goals[idx].progress = draft.goals[idx].progressForCompletion(done)
        }
    }

    func toggleHalfGoal(id: String) {
        lightHaptic()
        mutate { draft in
            guard let idx = draft.goals.firstIndex(where: { $0.id == id }) else { return }
            let target = !draft.goals[idx].done
            draft.goals[idx].progress = draft.goals[idx].progressForCompletion(target)
        }
    }

    func deleteHalfGoal(id: String) {
        mutate(toast: "已删除半年目标") { draft in
            draft.goals.removeAll { $0.id == id }
        }
    }

    // MARK: - Daily Habits (今日例行 & 往日记录)

    func toggleTodayHabit(id: String) {
        toggleHabit(id: id, forDayKey: todayKey)
    }

    func toggleHabit(id: String, forDayKey dayKey: String) {
        lightHaptic()
        let currentToday = todayKey
        mutate { draft in
            PlannerRecurrence.toggleHabit(in: &draft, id: id, forDayKey: dayKey, todayKey: currentToday)
        }
    }

    func skipTodayHabit(id: String) {
        let key = todayKey
        mutate(toast: "已从今日例行移除") { draft in
            guard var day = draft.todosDay[key] else { return }
            day.items.removeAll { $0.id == id }
            draft.todosDay[key] = day
        }
    }

    func saveRecurringRule(_ rule: PlannerData.RecurringRule) {
        let currentNow = Date()
        now = currentNow
        mutate(toast: "习惯规则已保存") { draft in
            if let idx = draft.recurringTodos.firstIndex(where: { $0.id == rule.id }) {
                draft.recurringTodos[idx] = rule
            } else {
                draft.recurringTodos.append(rule)
            }
            PlannerRecurrence.issueDueHabits(into: &draft, on: currentNow)
        }
    }

    func deleteRecurringRule(id: String) {
        mutate(toast: "已停止该习惯重复") { draft in
            draft.recurringTodos.removeAll { $0.id == id }
        }
    }

    // MARK: - Todos

    func addTodo(_ text: String, to list: TodoList) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        tickClock()
        mutate(toast: list == .long ? "已记入长期待办" : nil) { draft in
            draft.insertTodo(.init(text: clean), into: list, at: now)
        }
    }

    func completeTodo(id: String) {
        lightHaptic()
        mutate { draft in
            draft.editTodo(id: id) { item in
                item.done = true
                item.finishedAt = Date().timeIntervalSince1970
            }
        }
        showToast("已完成", undoID: id)
    }

    func undoCompletion() {
        guard let id = undoCompletionID else { return }
        mutate(toast: "已撤销") { draft in
            draft.editTodo(id: id) { item in
                item.done = false
                item.finishedAt = nil
            }
        }
    }

    func editTodo(id: String, text: String) {
        mutate { draft in draft.editTodo(id: id) { $0.text = text } }
    }

    func deleteTodo(id: String) {
        mutate { draft in draft.removeTodo(id: id) }
    }

    func transferTodo(id: String, to list: TodoList, text: String? = nil) {
        tickClock()
        mutate(toast: "已移入\(list.rawValue)待办") { draft in
            draft.moveTodo(id: id, into: list, at: now, text: text)
        }
    }

    func moveTodoToTodayFocus(id: String, text: String, replacing expected: String) -> Bool {
        tickClock()
        var moved = false
        mutate(toast: "已移入今日焦点") { draft in
            moved = draft.moveTodoToTodayFocus(id: id, text: text, replacing: expected, at: now)
        }
        return moved
    }

    func promoteToGoal(id: String, text: String) {
        let key = currentWeekKey
        mutate(toast: "已转为本周目标") { draft in
            guard draft.removeTodo(id: id) != nil else { return }
            draft.addGoals(week: key, text: text, fromLong: [])
        }
    }

    func reorderTodos(_ list: TodoList, visible: [PlannerData.TaskItem], from: IndexSet, to: Int) {
        var items = visible
        items.move(fromOffsets: from, toOffset: to)
        let ids = Set(items.map(\.id))
        mutate { draft in
            if list == .recent {
                draft.recentOrder = items.map(\.id)
            } else {
                var ordered = items.makeIterator()
                draft.todosLong = draft.todosLong.map { ids.contains($0.id) ? ordered.next() ?? $0 : $0 }
            }
        }
    }

    // MARK: - Backup Export & Import

    func ensureLoadedAndFlushed() async throws {
        if !hasLoadedFromDisk {
            await loadIfNeeded()
        }
        guard hasLoadedFromDisk else {
            throw PlannerDataError.invalidData
        }
        await saveTail?.value
        if saveFailed { throw PlannerDataError.invalidData }
    }

    func applyMergedBackup(_ merged: PlannerData) async throws {
        try await ensureLoadedAndFlushed()
        var clean = try merged.validated()
        clean.prepareRecentTodos(at: Date())
        try await write(clean)
        data = clean
        now = Date()
        bannerError = nil
    }

    // MARK: - Persistence & Feedback

    private func mutate(toast: String? = nil, _ work: (inout PlannerData) -> Void) {
        guard hasLoadedFromDisk else { return }
        var next = data
        work(&next)
        guard next != data else { return }
        data = next
        if let toast {
            showToast(toast)
        }
        let snapshot = next
        let previous = saveTail
        saveTail = Task { [weak self] in
            await previous?.value
            await self?.persist(snapshot)
        }
    }

    private func write(_ snapshot: PlannerData) async throws {
        let encoded = try Self.encoder.encode(snapshot.validated())
        try await files.write(String(decoding: encoded, as: UTF8.self))
    }

    func retrySave() async {
        await saveTail?.value
        if saveFailed { await persist(data) }
    }

    private func persist(_ snapshot: PlannerData) async {
        do {
            try await write(snapshot)
            saveFailed = false
            bannerError = nil
        } catch {
            saveFailed = true
            bannerError = "保存失败：\(error.localizedDescription)"
        }
    }

    func showToast(_ message: String, undoID: String? = nil) {
        undoCompletionID = undoID
        toastTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) {
            toastMessage = message
        }
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.2)) {
                self?.toastMessage = nil
            }
        }
    }

    private func lightHaptic() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}
