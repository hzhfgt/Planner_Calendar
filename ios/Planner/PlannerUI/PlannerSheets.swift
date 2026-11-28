import SwiftUI
import UniformTypeIdentifiers

// MARK: - JSON Document for Export

struct PlannerJSONDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

// MARK: - 1. Day MIT Editor Sheet (with Quick-Pick from Week Goals)

struct DayMITEditorSheet: View {
    @ObservedObject var store: PlannerStore
    let dayKey: String
    let weekKey: String

    @Environment(\.dismiss) private var dismiss
    @State private var text: String = ""
    @FocusState private var focused: Bool

    var body: some View {
        let weekGoals = store.weekGoals(for: weekKey)
        let isToday = dayKey == store.todayKey

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(isToday ? "今天最重要的一件事" : "\(PlannerCalendar.shortDayLabel(forDayKey: dayKey)) · 焦点")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(HealthTheme.ink2)

                        TextField("只定下这一天最核心的一件事", text: $text, axis: .vertical)
                            .lineLimit(2...5)
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(HealthTheme.ink)
                            .padding(12)
                            .background(HealthTheme.panel)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(HealthTheme.accent.opacity(0.4), lineWidth: 1)
                            )
                            .focused($focused)

                        if !text.isEmpty {
                            HStack {
                                Spacer()
                                Button("清空这一天") {
                                    text = ""
                                }
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(HealthTheme.ink3)
                            }
                        }
                    }

                    if !weekGoals.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("从本周目标快速填入")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundColor(HealthTheme.ink3)

                            VStack(spacing: 6) {
                                ForEach(weekGoals) { goal in
                                    Button {
                                        text = goal.text
                                    } label: {
                                        HStack(spacing: 8) {
                                            Image(systemName: goal.done ? "checkmark.circle.fill" : "arrow.up.left.circle")
                                                .font(.system(size: 14))
                                                .foregroundColor(goal.done ? HealthTheme.ink3 : HealthTheme.accent)
                                            Text(goal.text)
                                                .font(.system(size: 14))
                                                .foregroundColor(goal.done ? HealthTheme.ink3 : HealthTheme.ink)
                                                .multilineTextAlignment(.leading)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 10)
                                        .background(HealthTheme.panel)
                                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                                .stroke(HealthTheme.line, lineWidth: 1)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(HealthTheme.bg.ignoresSafeArea())
            .navigationTitle(isToday ? "今日焦点" : "安排日焦点")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        store.setDayMIT(text, for: dayKey)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                text = store.dayMIT(for: dayKey)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    focused = true
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - 2. Assign Week Goal to a Day Sheet (周 -> 日 联动，守护每日聚焦 1 件事)

struct AssignToDaySheet: View {
    @ObservedObject var store: PlannerStore
    let goalText: String
    let weekKey: String

    @Environment(\.dismiss) private var dismiss
    @State private var conflictDayKey: String?

    var body: some View {
        let week = PlannerCalendar.weekInfo(forKey: weekKey)

        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("将周目标安排为某天焦点")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(HealthTheme.ink3)
                    Text(goalText)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(HealthTheme.ink)
                        .lineLimit(3)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(HealthTheme.panel)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(HealthTheme.line, lineWidth: 1))

                if let week {
                    VStack(spacing: 6) {
                        ForEach(Array(week.days.enumerated()), id: \.offset) { idx, date in
                            let dayKey = week.dayKeys[idx]
                            let existing = store.dayMIT(for: dayKey)
                            let isToday = dayKey == store.todayKey
                            let dayNum = PlannerCalendar.gregorian().component(.day, from: date)

                            Button {
                                if existing.isEmpty || existing == goalText {
                                    store.assignGoal(goalText, toDayKey: dayKey, mode: .replace)
                                    dismiss()
                                } else {
                                    conflictDayKey = dayKey
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    HStack(spacing: 4) {
                                        Text("周\(PlannerCalendar.weekdayChars[idx])")
                                            .font(.system(size: 13, weight: .semibold))
                                        Text("\(dayNum)日")
                                            .font(.system(size: 12.5, design: .monospaced))
                                    }
                                    .foregroundColor(isToday ? HealthTheme.accent : HealthTheme.ink)
                                    .frame(width: 66, alignment: .leading)

                                    if existing.isEmpty {
                                        Text("空闲 · 点此安排")
                                            .font(.system(size: 13))
                                            .foregroundColor(HealthTheme.ink3)
                                    } else {
                                        Text("已有：\(existing)")
                                            .font(.system(size: 13))
                                            .foregroundColor(HealthTheme.ink2)
                                            .lineLimit(1)
                                    }

                                    Spacer()

                                    Image(systemName: existing.isEmpty ? "plus.circle" : "arrow.triangle.2.circlepath")
                                        .font(.system(size: 14))
                                        .foregroundColor(existing.isEmpty ? HealthTheme.accent : HealthTheme.gold)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)
                                .background(isToday ? HealthTheme.accentSoft : HealthTheme.panel)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(isToday ? HealthTheme.accent.opacity(0.35) : HealthTheme.line, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Spacer(minLength: 0)
            }
            .padding(16)
            .background(HealthTheme.bg.ignoresSafeArea())
            .navigationTitle("排到某一天")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .confirmationDialog(
                "该天已有焦点事项",
                isPresented: Binding(
                    get: { conflictDayKey != nil },
                    set: { if !$0 { conflictDayKey = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let targetDay = conflictDayKey {
                    Button("替换为新焦点", role: .destructive) {
                        store.assignGoal(goalText, toDayKey: targetDay, mode: .replace)
                        conflictDayKey = nil
                        dismiss()
                    }
                    Button("合并到同一条") {
                        store.assignGoal(goalText, toDayKey: targetDay, mode: .append)
                        conflictDayKey = nil
                        dismiss()
                    }
                    Button("取消", role: .cancel) {
                        conflictDayKey = nil
                    }
                }
            } message: {
                if let targetDay = conflictDayKey {
                    Text("「\(store.dayMIT(for: targetDay))」已安排在 \(PlannerCalendar.shortDayLabel(forDayKey: targetDay))。为了保持每天聚焦 1 件事，建议直接替换。")
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - 3. Half-Year Goal Editor Sheet

struct HalfGoalEditorSheet: View {
    @ObservedObject var store: PlannerStore
    let goalId: String?
    let half: PlannerHalfYear

    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var note = ""
    @State private var done = false
    @State private var confirmDelete = false
    @FocusState private var titleFocused: Bool

    var body: some View {
        let isEditing = goalId != nil

        NavigationStack {
            Form {
                Section("\(half.label)主线") {
                    TextField("目标名称（如：完成个人 App 上线）", text: $title)
                        .focused($titleFocused)
                    TextField("备注（可选，如期望节点）", text: $note)
                }

                if isEditing {
                    Section {
                        Toggle("已完成", isOn: $done)
                            .tint(HealthTheme.accent)
                    }

                    Section {
                        Button("删除这个半年目标", role: .destructive) {
                            confirmDelete = true
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(HealthTheme.bg)
            .navigationTitle(isEditing ? "编辑半年目标" : "添加半年目标")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        save()
                    }
                    .fontWeight(.semibold)
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                if let goalId, let existing = store.data.goals.first(where: { $0.id == goalId }) {
                    title = existing.title
                    note = existing.note
                    done = existing.done
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    titleFocused = true
                }
            }
            .alert("确定删除这个半年目标？", isPresented: $confirmDelete) {
                Button("取消", role: .cancel) {}
                Button("删除", role: .destructive) {
                    if let goalId {
                        store.deleteHalfGoal(id: goalId)
                    }
                    dismiss()
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }

    private func save() {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        if let goalId {
            store.updateHalfGoal(id: goalId, title: clean, note: note, done: done)
        } else {
            store.addHalfGoal(title: clean, note: note, half: half)
        }
        dismiss()
    }
}

// MARK: - 4. Recurring Habits Manager & Editor Sheets

struct RecurringHabitsSheet: View {
    @ObservedObject var store: PlannerStore
    @Environment(\.dismiss) private var dismiss

    @State private var editingRule: PlannerData.RecurringRule?
    @State private var showNewRule = false
    @State private var ruleToDelete: PlannerData.RecurringRule?

    var body: some View {
        NavigationStack {
            Group {
                if store.data.recurringTodos.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "repeat.circle")
                            .font(.system(size: 42))
                            .foregroundColor(HealthTheme.accent.opacity(0.6))
                        Text("还没有周期习惯")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(HealthTheme.ink)
                        Text("设置每天喝药、每 2 天洗头、每 3 天健身等规律事项，\n到期当天会自动出现在「今日例行」里。")
                            .font(.system(size: 13))
                            .foregroundColor(HealthTheme.ink3)
                            .multilineTextAlignment(.center)
                        Button {
                            showNewRule = true
                        } label: {
                            Label("添加第一个习惯", systemImage: "plus")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 10)
                                .background(HealthTheme.accent)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 4)
                    }
                    .padding(28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        Section {
                            ForEach(store.data.recurringTodos) { rule in
                                Button {
                                    editingRule = rule
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(rule.text)
                                            .font(.system(size: 15, weight: .medium))
                                            .foregroundColor(HealthTheme.ink)
                                        Text("\(rule.frequencyLabel()) · \(rule.start) 起")
                                            .font(.system(size: 12))
                                            .foregroundColor(HealthTheme.ink3)
                                        if let phases = rule.phases, !phases.isEmpty {
                                            ForEach(phases) { phase in
                                                Text("阶段调整：\(phase.start) 起每 \(phase.intervalDays) 天")
                                                    .font(.system(size: 11.5))
                                                    .foregroundColor(HealthTheme.accent)
                                            }
                                        }
                                    }
                                    .padding(.vertical, 2)
                                }
                                .swipeActions(edge: .trailing) {
                                    Button("停止", role: .destructive) {
                                        ruleToDelete = rule
                                    }
                                }
                            }
                        } footer: {
                            Text("点任意习惯可修改频率；左滑可停止以后重复，已生成的今日事项不受影响。")
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(HealthTheme.bg.ignoresSafeArea())
            .navigationTitle("管理周期习惯")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showNewRule = true
                    } label: {
                        Image(systemName: "plus")
                            .fontWeight(.semibold)
                    }
                    .accessibilityLabel("新增习惯")
                }
            }
            .sheet(isPresented: $showNewRule) {
                RecurringRuleEditorSheet(store: store, existing: nil)
            }
            .sheet(item: $editingRule) { rule in
                RecurringRuleEditorSheet(store: store, existing: rule)
            }
            .alert("停止这个周期习惯？", isPresented: Binding(
                get: { ruleToDelete != nil },
                set: { if !$0 { ruleToDelete = nil } }
            )) {
                Button("取消", role: .cancel) { ruleToDelete = nil }
                Button("停止重复", role: .destructive) {
                    if let rule = ruleToDelete {
                        store.deleteRecurringRule(id: rule.id)
                    }
                    ruleToDelete = nil
                }
            } message: {
                Text("停止后不再自动生成新的提醒，今天已出现的事项会保留。")
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

struct RecurringRuleEditorSheet: View {
    @ObservedObject var store: PlannerStore
    let existing: PlannerData.RecurringRule?

    @Environment(\.dismiss) private var dismiss
    @State private var text: String = ""
    @State private var frequency: PlannerData.RepeatFrequency = .daily
    @State private var startDate: Date = Date()
    @State private var intervalDays: Int = 2
    @State private var phases: [EditablePhase] = []
    @State private var validationError: String?

    private struct EditablePhase: Identifiable {
        let id = UUID()
        var startDate: Date
        var intervalDays: Int
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("习惯内容") {
                    TextField("如：喝药 / 洗头 / 健身", text: $text)
                }

                Section("重复频率") {
                    Picker("重复方式", selection: $frequency) {
                        ForEach(PlannerData.RepeatFrequency.allCases) { freq in
                            Text(freq.title).tag(freq)
                        }
                    }

                    DatePicker("开始日期", selection: $startDate, displayedComponents: .date)

                    if frequency == .interval {
                        Stepper("每 \(intervalDays) 天一次", value: $intervalDays, in: 1...365)
                    }
                }

                if frequency == .interval {
                    Section {
                        ForEach($phases) { $phase in
                            VStack(alignment: .leading, spacing: 6) {
                                DatePicker("阶段开始", selection: $phase.startDate, displayedComponents: .date)
                                Stepper("改为每 \(phase.intervalDays) 天", value: $phase.intervalDays, in: 1...365)
                            }
                            .padding(.vertical, 2)
                        }
                        .onDelete { idxSet in
                            phases.remove(atOffsets: idxSet)
                        }

                        Button {
                            let base = phases.last?.startDate ?? startDate
                            let next = PlannerCalendar.addDays(7, to: base)
                            phases.append(EditablePhase(startDate: next, intervalDays: phases.last?.intervalDays ?? intervalDays))
                        } label: {
                            Label("添加下一阶段间隔", systemImage: "plus.circle")
                                .foregroundColor(HealthTheme.accent)
                        }
                    } header: {
                        Text("阶段调整（可选）")
                    } footer: {
                        Text("例如从下个月起改为每 5 天一次，各阶段从各自开始日期重新计数。")
                    }
                }

                if let validationError {
                    Section {
                        Text(validationError)
                            .font(.system(size: 13))
                            .foregroundColor(HealthTheme.danger)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(HealthTheme.bg)
            .navigationTitle(existing == nil ? "新增习惯" : "编辑习惯")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        save()
                    }
                    .fontWeight(.semibold)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                if let existing {
                    text = existing.text
                    frequency = existing.frequency
                    startDate = PlannerCalendar.date(fromDayKey: existing.start) ?? Date()
                    intervalDays = existing.intervalDays ?? 2
                    phases = (existing.phases ?? []).compactMap { p in
                        guard let d = PlannerCalendar.date(fromDayKey: p.start) else { return nil }
                        return EditablePhase(startDate: d, intervalDays: p.intervalDays)
                    }
                }
            }
        }
    }

    private func save() {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let startKey = PlannerCalendar.dayKey(from: startDate)
        var builtPhases: [PlannerData.RecurringPhase]? = nil

        if frequency == .interval && !phases.isEmpty {
            var prev = startKey
            var result: [PlannerData.RecurringPhase] = []
            for p in phases {
                let key = PlannerCalendar.dayKey(from: p.startDate)
                if key <= prev {
                    validationError = "每个阶段的开始日期必须晚于上一阶段（\(prev)）。"
                    return
                }
                prev = key
                result.append(PlannerData.RecurringPhase(start: key, intervalDays: p.intervalDays))
            }
            builtPhases = result
        }

        let rule = PlannerData.RecurringRule(
            id: existing?.id ?? UUID().uuidString,
            text: clean,
            frequency: frequency,
            start: startKey,
            intervalDays: frequency == .interval ? intervalDays : nil,
            phases: builtPhases
        )
        store.saveRecurringRule(rule)
        dismiss()
    }
}

// MARK: - 5. Previous Week Unfinished Todos Recovery Sheet

struct PreviousWeekTodosSheet: View {
    @ObservedObject var store: PlannerStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let items = store.previousWeekUnfinishedTodos

        NavigationStack {
            Group {
                if items.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 36))
                            .foregroundColor(HealthTheme.accent)
                        Text("上周未完成项已全部处理")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(HealthTheme.ink2)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        Section {
                            ForEach(items) { item in
                                HStack(spacing: 10) {
                                    Text(item.text)
                                        .font(.system(size: 14.5))
                                        .foregroundColor(HealthTheme.ink)
                                        .frame(maxWidth: .infinity, alignment: .leading)

                                    Button("移入本周") {
                                        store.pullPreviousWeekTodo(id: item.id)
                                    }
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundColor(HealthTheme.accent)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(HealthTheme.accentSoft)
                                    .clipShape(Capsule())
                                    .buttonStyle(.plain)
                                }
                                .swipeActions(edge: .trailing) {
                                    Button("放弃", role: .destructive) {
                                        store.dismissPreviousWeekTodo(id: item.id)
                                    }
                                }
                            }
                        } footer: {
                            Text("本周待办默认每周自动刷新。这里只保留上周遗留项供你按需捡回，不需要做的直接忽略即可。")
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .background(HealthTheme.bg.ignoresSafeArea())
            .navigationTitle("上周未完成待办")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - 6. Edit Text Item Sheet (Week Goal / Todo)

struct EditTextItemSheet: View {
    @ObservedObject var store: PlannerStore
    let target: TextItemEditTarget

    @Environment(\.dismiss) private var dismiss
    @State private var text: String = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                TextField("内容", text: $text, axis: .vertical)
                    .lineLimit(1...4)
                    .font(.system(size: 16))
                    .foregroundColor(HealthTheme.ink)
                    .padding(12)
                    .background(HealthTheme.panel)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(HealthTheme.accent.opacity(0.4), lineWidth: 1)
                    )
                    .focused($focused)

                Spacer()
            }
            .padding(16)
            .background(HealthTheme.bg.ignoresSafeArea())
            .navigationTitle(target.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        save()
                    }
                    .fontWeight(.semibold)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                text = target.initialText
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    focused = true
                }
            }
        }
        .presentationDetents([.height(220)])
        .presentationDragIndicator(.visible)
    }

    private func save() {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        switch target {
        case .weekGoal(let id, let weekKey, _):
            store.updateWeekGoal(id: id, text: clean, weekKey: weekKey)
        case .weekTodo(let id, _):
            store.updateCurrentWeekTodo(id: id, text: clean)
        case .longTodo(let id, _):
            store.updateLongTodo(id: id, text: clean)
        }
        dismiss()
    }
}

// MARK: - 7. Native Drag-to-Reorder Sheet

struct ReorderItemsSheet: View {
    @ObservedObject var store: PlannerStore
    let target: ReorderListTarget
    @Environment(\.dismiss) private var dismiss

    private var items: [PlannerData.TaskItem] {
        switch target {
        case .weekGoals(let weekKey):
            return store.weekGoals(for: weekKey)
        case .currentWeekTodos:
            return store.currentWeekTodos
        case .longTodos:
            return store.longTodos
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(items) { item in
                    HStack(spacing: 10) {
                        Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 14))
                            .foregroundColor(item.done ? HealthTheme.accent : HealthTheme.ink3)
                        Text(item.text)
                            .font(.system(size: 14.5))
                            .foregroundColor(item.done ? HealthTheme.ink3 : HealthTheme.ink)
                            .strikethrough(item.done)
                            .lineLimit(2)
                    }
                    .padding(.vertical, 2)
                }
                .onMove { source, destination in
                    switch target {
                    case .weekGoals(let weekKey):
                        store.moveWeekGoals(weekKey: weekKey, from: source, to: destination)
                    case .currentWeekTodos:
                        store.moveCurrentWeekTodos(from: source, to: destination)
                    case .longTodos:
                        store.moveLongTodos(from: source, to: destination)
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
            .scrollContentBackground(.hidden)
            .background(HealthTheme.bg.ignoresSafeArea())
            .navigationTitle(target.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
