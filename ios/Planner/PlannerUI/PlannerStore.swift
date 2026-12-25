import Foundation
import SwiftUI
import UIKit
import WidgetKit

enum PlannerSegment: String, CaseIterable, Identifiable {
    case today = "今日"
    case week = "周规划"
    case half = "半年"

    var id: String { rawValue }
}

enum PlannerTodoScope: String, CaseIterable, Identifiable {
    case week = "本周"
    case long = "长期"

    var id: String { rawValue }
}

enum PlannerAssignDayMode {
    case replace
    case append
}

@MainActor
final class PlannerStore: ObservableObject {
    @Published private(set) var data: PlannerData = .empty
    @Published var activeSegment: PlannerSegment = .today
    @Published var todoScope: PlannerTodoScope = .week
    @Published var selectedWeekKey: String
    @Published var halfOffset: Int = 0
    @Published private(set) var now: Date = Date()
    @Published var weekTodoScrollTrigger: UUID?
    @Published var dismissedPreviousWeekBannerFor: String?
    @Published var bannerError: String?
    @Published var toastMessage: String?

    private let files: PlannerFiles
    private var hasLoadedFromDisk = false
    private var loadTask: Task<Void, Never>?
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

    private static let prettyEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    private static let decoder = JSONDecoder()

    init(files: PlannerFiles? = nil) {
        self.files = files ?? PlannerFiles(widgetDirectory: PlannerWidgetStore.directory, onWidgetChange: {
            WidgetCenter.shared.reloadAllTimelines()
        })
        let initialNow = Date()
        self.now = initialNow
        self.selectedWeekKey = PlannerCalendar.weekKey(from: initialNow)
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
        let weeks = currentHalfWeeks
        return weeks.first { $0.key == key } ?? PlannerCalendar.weekInfo(forKey: key) ?? weeks.first!
    }

    var currentHalfYear: PlannerHalfYear {
        PlannerCalendar.halfYear(for: now)
    }

    var viewedHalfYear: PlannerHalfYear {
        PlannerCalendar.halfYear(for: now, offset: halfOffset)
    }

    private var currentHalfWeeks: [PlannerWeekInfo] {
        currentWeeksCache.weeks(for: currentHalfYear)
    }

    var viewedHalfWeeks: [PlannerWeekInfo] {
        halfOffset == 0 ? currentHalfWeeks : otherWeeksCache.weeks(for: viewedHalfYear)
    }

    var selectedWeekInfo: PlannerWeekInfo {
        viewedHalfWeeks.first { $0.key == selectedWeekKey }
            ?? PlannerCalendar.weekInfo(forKey: selectedWeekKey)
            ?? currentWeekInfo
    }

    var isViewingCurrentWeek: Bool {
        selectedWeekKey == currentWeekKey
    }

    var isViewingPastWeek: Bool {
        selectedWeekKey < currentWeekKey
    }

    var isViewingFutureWeek: Bool {
        selectedWeekKey > currentWeekKey
    }

    /// Position of the current week inside the current half-year (1-based)
    var currentHalfWeekPosition: (index: Int, total: Int, remaining: Int) {
        let weeks = currentHalfWeeks
        let key = currentWeekKey
        let idx = weeks.firstIndex(where: { $0.key == key }) ?? 0
        let pos = idx + 1
        return (pos, weeks.count, max(0, weeks.count - pos))
    }

    /// Position of the selected week inside the viewed half-year (1-based)
    var viewedHalfWeekStats: (passed: Int, total: Int, remaining: Int, currentIndex: Int?) {
        let weeks = viewedHalfWeeks
        let cur = currentWeekKey
        let curIdx = weeks.firstIndex(where: { $0.key == cur })
        if let curIdx {
            return (curIdx + 1, weeks.count, max(0, weeks.count - (curIdx + 1)), curIdx)
        }
        if viewedHalfYear.exclusiveEndDate() <= now {
            return (weeks.count, weeks.count, 0, nil)
        }
        return (0, weeks.count, weeks.count, nil)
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

    var selectedWeekGoals: [PlannerData.TaskItem] {
        weekGoals(for: selectedWeekKey)
    }

    func halfGoals(for half: PlannerHalfYear) -> [PlannerData.HalfGoal] {
        data.goals.filter { $0.hy == half.year && $0.hh == half.half }
    }

    var currentHalfGoals: [PlannerData.HalfGoal] {
        halfGoals(for: currentHalfYear)
    }

    var viewedHalfGoals: [PlannerData.HalfGoal] {
        halfGoals(for: viewedHalfYear)
    }

    var todayHabits: [PlannerData.TaskItem] {
        data.todosDay[todayKey]?.items ?? []
    }

    func habitSnapshot(forDayKey dayKey: String) -> PlannerDailyHabitSnapshot {
        PlannerRecurrence.habitSnapshot(in: data, forDayKey: dayKey, todayKey: todayKey)
    }

    var yesterdayHabitSnapshot: PlannerDailyHabitSnapshot {
        habitSnapshot(forDayKey: yesterdayKey)
    }

    var hasAnyPastHabitHistory: Bool {
        data.todosDay.keys.contains { $0 < todayKey } || !data.recurringTodos.isEmpty
    }

    func habitFrequencyBadge(for item: PlannerData.TaskItem) -> String? {
        if let match = data.recurringTodos.first(where: { $0.text == item.text }) {
            return match.frequencyLabel()
        }
        return nil
    }

    var currentWeekTodos: [PlannerData.TaskItem] {
        data.todosWeek[currentWeekKey] ?? []
    }

    var longTodos: [PlannerData.TaskItem] {
        data.todosLong
    }

    var previousWeekKey: String? {
        PlannerCalendar.previousWeekKey(before: currentWeekKey)
    }

    var previousWeekUnfinishedTodos: [PlannerData.TaskItem] {
        guard let prev = previousWeekKey else { return [] }
        return (data.todosWeek[prev] ?? []).filter { !$0.done }
    }

    var shouldShowPreviousWeekHint: Bool {
        !previousWeekUnfinishedTodos.isEmpty && dismissedPreviousWeekBannerFor != currentWeekKey
    }

    /// Finds the first day key in `week` whose MIT contains/matches the given goal text.
    func assignedDayIndex(forGoalText text: String, in week: PlannerWeekInfo) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return week.dayKeys.firstIndex { dayKey in
            let mit = (data.days[dayKey]?.mit ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !mit.isEmpty else { return false }
            return mit == trimmed || mit.contains(trimmed)
        }
    }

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
            self.selectedWeekKey = PlannerCalendar.weekKey(from: self.now)
            do {
                if let raw = try await self.files.read(), !raw.isEmpty {
                    var parsed = try Self.decoder.decode(PlannerData.self, from: Data(raw.utf8)).validated()
                    let issued = PlannerRecurrence.issueDueHabits(into: &parsed, on: self.now)
                    self.data = parsed
                    self.hasLoadedFromDisk = true
                    if issued {
                        await self.persist(parsed)
                    }
                } else {
                    self.data = .empty
                    self.hasLoadedFromDisk = true
                }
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
        let oldDay = PlannerCalendar.dayKey(from: now)
        let oldWeek = PlannerCalendar.weekKey(from: now)
        let freshNow = Date()
        now = freshNow
        let newDay = PlannerCalendar.dayKey(from: freshNow)
        let newWeek = PlannerCalendar.weekKey(from: freshNow)

        if selectedWeekKey == oldWeek && newWeek != oldWeek {
            selectedWeekKey = newWeek
        }
        if newDay != oldDay {
            var next = data
            if PlannerRecurrence.issueDueHabits(into: &next, on: freshNow) {
                data = next
                await persist(next)
            }
        }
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
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                guard !Task.isCancelled else { break }
                await self?.tickClock()
            }
        }
    }

    private func tickClock() async {
        let oldDay = PlannerCalendar.dayKey(from: now)
        let oldWeek = PlannerCalendar.weekKey(from: now)
        let freshNow = Date()
        now = freshNow
        if PlannerCalendar.weekKey(from: freshNow) != oldWeek, selectedWeekKey == oldWeek {
            selectedWeekKey = PlannerCalendar.weekKey(from: freshNow)
        }
        if PlannerCalendar.dayKey(from: freshNow) != oldDay {
            var next = data
            if PlannerRecurrence.issueDueHabits(into: &next, on: freshNow) {
                data = next
                await persist(next)
            }
        }
    }

    // MARK: - Navigation Helpers

    func openWeek(_ weekKey: String, switchToWeekTab: Bool = true) {
        selectedWeekKey = weekKey
        if let targetHalf = PlannerCalendar.halfYear(containingWeekKey: weekKey) {
            let cur = currentHalfYear
            halfOffset = (targetHalf.year - cur.year) * 2 + (targetHalf.half - cur.half)
        }
        if switchToWeekTab {
            activeSegment = .week
        }
    }

    func jumpToCurrentWeek() {
        now = Date()
        halfOffset = 0
        selectedWeekKey = currentWeekKey
    }

    func shiftHalf(by delta: Int) {
        halfOffset += delta
        let weeks = viewedHalfWeeks
        if !weeks.contains(where: { $0.key == selectedWeekKey }) {
            if let cur = weeks.first(where: { $0.key == currentWeekKey }) {
                selectedWeekKey = cur.key
            } else if let first = weeks.first {
                selectedWeekKey = first.key
            }
        }
    }

    func jumpToCurrentHalf() {
        halfOffset = 0
        selectedWeekKey = currentWeekKey
    }

    func openCurrentWeekTodos() {
        now = Date()
        activeSegment = .today
        todoScope = .week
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

    func addWeekGoal(_ text: String, weekKey: String) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        mutate { draft in
            var plan = draft.weeks[weekKey] ?? PlannerData.WeekPlan()
            plan.goals.append(PlannerData.TaskItem(text: cleaned, done: false))
            draft.weeks[weekKey] = plan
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

    func updateWeekGoal(id: String, text: String, weekKey: String) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        mutate { draft in
            guard var plan = draft.weeks[weekKey],
                  let idx = plan.goals.firstIndex(where: { $0.id == id }) else { return }
            plan.goals[idx].text = cleaned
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

    // MARK: - Weekly Todos (短期待办 · 每周刷新)

    func addCurrentWeekTodo(_ text: String) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        let weekKey = currentWeekKey
        mutate { draft in
            var list = draft.todosWeek[weekKey] ?? []
            list.insert(PlannerData.TaskItem(text: cleaned, done: false), at: 0)
            draft.todosWeek[weekKey] = list
        }
    }

    func toggleCurrentWeekTodo(id: String) {
        lightHaptic()
        let weekKey = currentWeekKey
        mutate { draft in
            guard var list = draft.todosWeek[weekKey],
                  let idx = list.firstIndex(where: { $0.id == id }) else { return }
            list[idx].done.toggle()
            draft.todosWeek[weekKey] = list
        }
    }

    func updateCurrentWeekTodo(id: String, text: String) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        let weekKey = currentWeekKey
        mutate { draft in
            guard var list = draft.todosWeek[weekKey],
                  let idx = list.firstIndex(where: { $0.id == id }) else { return }
            list[idx].text = cleaned
            draft.todosWeek[weekKey] = list
        }
    }

    func deleteCurrentWeekTodo(id: String) {
        let weekKey = currentWeekKey
        mutate { draft in
            guard var list = draft.todosWeek[weekKey] else { return }
            list.removeAll { $0.id == id }
            if list.isEmpty {
                draft.todosWeek.removeValue(forKey: weekKey)
            } else {
                draft.todosWeek[weekKey] = list
            }
        }
    }

    func moveCurrentWeekTodos(from source: IndexSet, to destination: Int) {
        let weekKey = currentWeekKey
        mutate(toast: "已调整待办顺序") { draft in
            guard var list = draft.todosWeek[weekKey] else { return }
            list.move(fromOffsets: source, toOffset: destination)
            draft.todosWeek[weekKey] = list
        }
    }

    func pullPreviousWeekTodo(id: String) {
        guard let prev = previousWeekKey else { return }
        let cur = currentWeekKey
        mutate(toast: "已移入本周待办") { draft in
            guard var prevList = draft.todosWeek[prev],
                  let idx = prevList.firstIndex(where: { $0.id == id }) else { return }
            let item = prevList.remove(at: idx)
            if prevList.isEmpty {
                draft.todosWeek.removeValue(forKey: prev)
            } else {
                draft.todosWeek[prev] = prevList
            }
            var curList = draft.todosWeek[cur] ?? []
            curList.insert(PlannerData.TaskItem(text: item.text, done: false), at: 0)
            draft.todosWeek[cur] = curList
        }
    }

    func dismissPreviousWeekTodo(id: String) {
        guard let prev = previousWeekKey else { return }
        mutate { draft in
            guard var prevList = draft.todosWeek[prev] else { return }
            prevList.removeAll { $0.id == id }
            if prevList.isEmpty {
                draft.todosWeek.removeValue(forKey: prev)
            } else {
                draft.todosWeek[prev] = prevList
            }
        }
    }

    func dismissPreviousWeekBanner() {
        dismissedPreviousWeekBannerFor = currentWeekKey
    }

    // MARK: - Long-Term Todos (长期待办 · 持续累积)

    func addLongTodo(_ text: String) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        mutate { draft in
            draft.todosLong.append(PlannerData.TaskItem(text: cleaned, done: false))
        }
    }

    func toggleLongTodo(id: String) {
        lightHaptic()
        mutate { draft in
            guard let idx = draft.todosLong.firstIndex(where: { $0.id == id }) else { return }
            draft.todosLong[idx].done.toggle()
        }
    }

    func updateLongTodo(id: String, text: String) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        mutate { draft in
            guard let idx = draft.todosLong.firstIndex(where: { $0.id == id }) else { return }
            draft.todosLong[idx].text = cleaned
        }
    }

    func deleteLongTodo(id: String) {
        mutate { draft in
            draft.todosLong.removeAll { $0.id == id }
        }
    }

    func moveLongTodos(from source: IndexSet, to destination: Int) {
        mutate(toast: "已调整长期清单顺序") { draft in
            draft.todosLong.move(fromOffsets: source, toOffset: destination)
        }
    }

    func moveLongTodoToCurrentWeekTodo(id: String) {
        let weekKey = currentWeekKey
        mutate(toast: "已移入本周待办") { draft in
            guard let idx = draft.todosLong.firstIndex(where: { $0.id == id }) else { return }
            let item = draft.todosLong.remove(at: idx)
            var list = draft.todosWeek[weekKey] ?? []
            list.insert(PlannerData.TaskItem(text: item.text, done: false), at: 0)
            draft.todosWeek[weekKey] = list
        }
    }

    func promoteLongTodoToCurrentWeekGoal(id: String) {
        let weekKey = currentWeekKey
        mutate(toast: "已转为本周目标") { draft in
            guard let idx = draft.todosLong.firstIndex(where: { $0.id == id }) else { return }
            let item = draft.todosLong.remove(at: idx)
            var plan = draft.weeks[weekKey] ?? PlannerData.WeekPlan()
            plan.goals.append(PlannerData.TaskItem(text: item.text, done: false))
            draft.weeks[weekKey] = plan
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
    }

    func applyMergedBackup(_ merged: PlannerData) async throws {
        try await ensureLoadedAndFlushed()
        let clean = try merged.validated()
        let encoded = try Self.encoder.encode(clean)
        guard let json = String(data: encoded, encoding: .utf8) else {
            throw PlannerDataError.invalidData
        }
        try await files.write(json)
        data = clean
        now = Date()
        bannerError = nil
    }

    func makeExportData() throws -> Data {
        let clean = try data.validated()
        return try Self.prettyEncoder.encode(clean)
    }

    func importBackupData(_ rawData: Data) async -> Bool {
        guard rawData.count <= 10 * 1024 * 1024 else {
            bannerError = "备份文件超过 10MB 限制。"
            return false
        }
        do {
            var candidate = try Self.decoder.decode(PlannerData.self, from: rawData).validated()
            let currentNow = Date()
            now = currentNow
            PlannerRecurrence.issueDueHabits(into: &candidate, on: currentNow)
            data = candidate
            hasLoadedFromDisk = true
            await persist(candidate)
            bannerError = nil
            showToast("导入成功")
            return true
        } catch {
            bannerError = PlannerDataError.invalidData.localizedDescription
            return false
        }
    }

    // MARK: - Persistence & Feedback

    private func mutate(toast: String? = nil, _ work: (inout PlannerData) -> Void) {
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

    private func persist(_ snapshot: PlannerData) async {
        guard hasLoadedFromDisk else { return }
        do {
            let clean = try snapshot.validated()
            let encoded = try Self.encoder.encode(clean)
            guard let json = String(data: encoded, encoding: .utf8) else {
                throw PlannerDataError.invalidData
            }
            try await files.write(json)
            bannerError = nil
        } catch {
            bannerError = "保存失败：\(error.localizedDescription)"
        }
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) {
            toastMessage = message
        }
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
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
