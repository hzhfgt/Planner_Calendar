import SwiftUI

struct WeekGoalRows: View {
    @ObservedObject var store: PlannerStore
    let key: String
    let edit: (PlannerData.TaskItem) -> Void

    var body: some View {
        ForEach(store.weekGoals(for: key)) { goal in
            PlannerTaskRow(item: goal, check: {
                store.toggleWeekGoal(id: goal.id, weekKey: key)
            }, edit: { edit(goal) })
            .plannerRow(inset: 15)
        }
        .onMove { store.moveWeekGoals(weekKey: key, from: $0, to: $1) }
    }
}

struct WeekPlannerView: View {
    @ObservedObject var store: PlannerStore
    @Environment(\.dismiss) private var dismiss
    // Only the panorama pushes a fixed week. Home follows the current week.
    let weekKey: String?
    @State private var addGoal = false
    @State private var goal: PlannerData.TaskItem?
    @State private var focusDay: Date?
    @State private var historyDay: Date?

    private var week: PlannerWeekInfo {
        weekKey.flatMap { PlannerCalendar.weekInfo(forKey: $0) } ?? store.currentWeekInfo
    }

    private var title: String {
        if week.key < store.currentWeekKey { return "周复盘" }
        return week.key == store.currentWeekKey ? "本周规划" : "提前规划"
    }

    var body: some View {
        let info = week
        let half = PlannerCalendar.halfYear(for: info.days[3])
        List {
            HalfMainline(goals: store.halfGoals(for: half), half: half).plannerRow(inset: 0)
            goalsHeader(info).plannerRow()
            WeekGoalRows(store: store, key: info.key) { goal = $0 }
            if store.weekGoals(for: info.key).isEmpty {
                Button("添加周目标") { addGoal = true }
                    .buttonStyle(.plain).foregroundStyle(HealthTheme.accent).padding(.vertical, 12).plannerRow()
            }
            daysHeader(info).plannerRow()
            ForEach(info.days, id: \.self) { date in dayRow(date).plannerRow() }
        }
        .environment(\.editMode, .constant(.active))
        .plannerList()
        .navigationTitle(title)
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button { dismiss() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                        Text(weekKey == nil ? "首页" : "周全景").font(.subheadline)
                    }
                }
            }
            ToolbarItem(placement: .principal) {
                VStack(spacing: 2) {
                    Text(title).font(.headline)
                    Text(info.rangeLabel).font(.caption).foregroundStyle(.secondary)
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Text("第 \(info.weekNumber) 周").font(.caption).foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: $addGoal) { AddWeekGoals(store: store, week: info) }
        .sheet(item: $goal) { WeekGoalEditor(store: store, week: info, goal: $0) }
        .sheet(isPresented: present($focusDay)) {
            if let focusDay {
                DayMITEditorSheet(store: store, dayKey: PlannerCalendar.dayKey(from: focusDay), weekKey: info.key)
            }
        }
        .sheet(isPresented: present($historyDay)) {
            if let historyDay {
                HabitHistorySheet(store: store, initialDayKey: PlannerCalendar.dayKey(from: historyDay))
            }
        }
    }

    private func present(_ day: Binding<Date?>) -> Binding<Bool> {
        Binding(get: { day.wrappedValue != nil }, set: { if !$0 { day.wrappedValue = nil } })
    }

    private func goalsHeader(_ info: PlannerWeekInfo) -> some View {
        let goals = store.weekGoals(for: info.key)
        let current = info.key == store.currentWeekKey
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(current ? "本周目标" : "周目标").font(.headline)
                Text("\(goals.filter(\.done).count)/\(goals.count)").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button { addGoal = true } label: {
                    Image(systemName: "plus").frame(width: 40, height: 40).contentShape(Rectangle())
                }
                .accessibilityLabel("新增周目标").buttonStyle(.plain)
            }
            if current {
                let time = PlannerCalendar.elapsedProgress(start: info.monday,
                    end: PlannerCalendar.addDays(7, to: info.monday), now: store.now)
                Text("本周时间已过 \(time.percent)%").font(.caption).foregroundStyle(HealthTheme.gold)
                TimeSegments(fraction: time.fraction).padding(.bottom, 6)
            }
        }.padding(.top, 8)
    }

    private func daysHeader(_ info: PlannerWeekInfo) -> some View {
        let count = info.dayKeys.filter { !store.dayMIT(for: $0).isEmpty }.count
        return VStack(spacing: 12) {
            Divider()
            HStack {
                Text("每日焦点").font(.headline)
                Text("\(count)/7").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if info.key <= store.currentWeekKey {
                    Button("例行记录") { historyDay = min(store.now, info.days[6]) }
                        .font(.subheadline).foregroundStyle(HealthTheme.accent).buttonStyle(.plain)
                }
            }
        }.padding(.vertical, 12)
    }

    private func dayRow(_ date: Date) -> some View {
        let key = PlannerCalendar.dayKey(from: date)
        let focus = store.dayMIT(for: key)
        let today = key == store.todayKey
        let day = PlannerCalendar.gregorian().component(.day, from: date)
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button { focusDay = date } label: {
                    HStack(spacing: 8) {
                        Text("周\(PlannerCalendar.weekdayChar(for: date)) \(day)")
                            .font(.subheadline.weight(today ? .bold : .regular))
                            .foregroundStyle(today ? HealthTheme.accent : HealthTheme.ink2)
                            .frame(minWidth: 59, alignment: .leading)
                        Text(focus.isEmpty ? "添加焦点" : focus)
                            .font(.subheadline).foregroundStyle(focus.isEmpty ? HealthTheme.ink3 : HealthTheme.ink)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if today { Text("今天").font(.caption).foregroundStyle(HealthTheme.accent) }
                        Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 12).contentShape(Rectangle())
                }
                if key < store.todayKey {
                    let snapshot = store.habitSnapshot(forDayKey: key)
                    if snapshot.totalCount > 0 {
                        Button("例行 \(snapshot.doneCount)/\(snapshot.totalCount)") { historyDay = date }
                            .font(.caption).foregroundStyle(HealthTheme.accent).fixedSize()
                    }
                }
            }.buttonStyle(.plain)
            Divider()
        }
    }
}

private struct AddWeekGoals: View {
    @ObservedObject var store: PlannerStore
    let week: PlannerWeekInfo
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var selected = Set<String>()
    @State private var query = ""

    var body: some View {
        NavigationStack {
            List {
                Section("第 \(week.weekNumber) 周 · \(week.rangeLabel)") {
                    TextField("写下一个周目标", text: $text, axis: .vertical).lineLimit(1...5)
                        .padding(12).background(HealthTheme.panelSubtle, in: RoundedRectangle(cornerRadius: 8))
                        .listRowSeparator(.hidden)
                }
                Section("从长期待办移入 · 可多选") {
                    if store.longTodos.count > 8 { PlannerSearch(query: $query) }
                    if store.longTodos.isEmpty { Text("暂无长期待办").foregroundStyle(.secondary) }
                    ForEach(store.longTodos.filter { query.isEmpty || $0.text.localizedCaseInsensitiveContains(query) }) { item in
                        Button {
                            if !selected.insert(item.id).inserted { selected.remove(item.id) }
                        } label: {
                            HStack {
                                Image(systemName: selected.contains(item.id) ? "checkmark.square.fill" : "square")
                                    .foregroundStyle(HealthTheme.accent)
                                Text(item.text)
                                Spacer()
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
            .listStyle(.plain).scrollDismissesKeyboard(.interactively)
            .navigationTitle("新增周目标").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("添加") {
                        store.addWeekGoals(text, weekKey: week.key, fromLong: selected)
                        dismiss()
                    }.disabled(selected.isEmpty && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }.presentationDetents([.fraction(0.72), .large])
    }
}

struct WeekGoalEditor: View {
    @ObservedObject var store: PlannerStore
    let week: PlannerWeekInfo
    let goal: PlannerData.TaskItem
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var done: Bool
    @State private var assigning = false
    @State private var deleting = false

    init(store: PlannerStore, week: PlannerWeekInfo, goal: PlannerData.TaskItem) {
        self.store = store
        self.week = week
        self.goal = goal
        _text = State(initialValue: goal.text)
        _done = State(initialValue: goal.done)
    }

    var body: some View {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        NavigationStack {
            Form {
                Section {
                    TextField("周目标", text: $text, axis: .vertical).lineLimit(2...6)
                    Toggle("已完成", isOn: $done)
                }
                Section {
                    Button { assigning = true } label: {
                        Label("安排到某一天", systemImage: "calendar")
                    }
                    Button {
                        store.moveGoalToLong(id: goal.id, text: clean, weekKey: week.key)
                        dismiss()
                    } label: { Label("移入长期待办", systemImage: "bookmark") }
                }.disabled(clean.isEmpty)
                Button("删除目标", role: .destructive) { deleting = true }
            }
            .navigationTitle("周目标详情").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        store.updateWeekGoal(id: goal.id, text: clean, done: done, weekKey: week.key)
                        dismiss()
                    }.disabled(clean.isEmpty)
                }
            }
            .sheet(isPresented: $assigning) {
                AssignToDaySheet(store: store, goalText: clean, weekKey: week.key)
            }
            .confirmationDialog("删除这个周目标？", isPresented: $deleting, titleVisibility: .visible) {
                Button("删除", role: .destructive) {
                    store.deleteWeekGoal(id: goal.id, weekKey: week.key)
                    dismiss()
                }
            }
        }.presentationDetents([.medium, .large])
    }
}
