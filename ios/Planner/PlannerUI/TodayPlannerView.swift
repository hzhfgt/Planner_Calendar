import SwiftUI

struct TodayPlannerView: View {
    @ObservedObject var store: PlannerStore
    let more: () -> Void
    let open: (PlannerRoute) -> Void
    @State private var showFocus = false
    @State private var goal: PlannerData.TaskItem?
    @State private var todo: PlannerData.TaskItem?
    @ScaledMetric(relativeTo: .title) private var focusSize: CGFloat = 26

    var body: some View {
        let week = store.currentWeekInfo
        let goals = store.currentWeekGoals
        let habits = store.todayHabits
        let todos = store.recentTodos
        let progress = PlannerCalendar.elapsedProgress(start: week.monday,
            end: PlannerCalendar.addDays(7, to: week.monday), now: store.now)
        List {
            focus.plannerRow(inset: 0)
            heading("本周目标", detail: goals.completionLabel, elapsed: ElapsedTime(time: progress)) {
                open(.week(nil))
            }
            .padding(.top, 6).plannerRow()
            if goals.isEmpty {
                empty("制定本周目标") { open(.week(nil)) }
            }
            WeekGoalRows(store: store, key: week.key, showsCheckbox: false) { goal = $0 }
            section("今日例行", detail: habits.completionLabel) { open(.habits) }
            if habits.isEmpty {
                empty("管理例行") { open(.habits) }
            } else {
                TodayHabitGrid(store: store).plannerRow(inset: PlannerTaskRow.inset)
            }
            section("近期待办", detail: todos.isEmpty ? nil : String(todos.count)) { open(.todos(.recent)) }
            if todos.isEmpty {
                Text("暂无近期待办").font(.subheadline).foregroundStyle(AppTheme.ink2)
                    .frame(minHeight: 44).padding(.leading, 32).plannerRow()
            }
            TodoRows(store: store, list: .recent, items: todos) { todo = $0 }
        }
        .plannerList()
        .safeAreaInset(edge: .bottom, spacing: 0) { TodoCapture(store: store) }
        .sheet(isPresented: $showFocus) {
            DayMITEditorSheet(store: store, dayKey: store.todayKey, weekKey: week.key)
        }
        .sheet(item: $goal) { WeekGoalEditor(store: store, week: week, goal: $0) }
        .sheet(item: $todo) { TodoEditor(store: store, item: $0, list: .recent) }
    }

    private var focus: some View {
        let todayFocus = store.todayMIT.trimmingCharacters(in: .whitespacesAndNewlines)
        let date = Text(PlannerCalendar.headerDateLabel(for: store.now))
            .font(.footnote.weight(.medium)).foregroundStyle(AppTheme.ink2)
        let label = HStack(spacing: 6) {
            Image(systemName: "sun.max.fill").foregroundStyle(AppTheme.amber).accessibilityHidden(true)
            Text("今日焦点").font(.subheadline.weight(.semibold))
        }
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        label.fixedSize()
                        Spacer()
                        date.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        label
                        date
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button(action: more) {
                    Image(systemName: "ellipsis").font(.headline)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("更多")
                .padding(.trailing, -10)
            }
            .foregroundStyle(AppTheme.accent)
            Button { showFocus = true } label: {
                Group {
                    if todayFocus.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "pencil.line").font(.body).accessibilityHidden(true)
                            Text("今天最想做成什么？")
                        }
                        .font(.title3.weight(.medium)).foregroundStyle(AppTheme.accent)
                    } else {
                        Text(todayFocus)
                            .font(.system(size: focusSize, weight: .semibold))
                            .foregroundStyle(AppTheme.forest)
                            .lineSpacing(4)
                    }
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 58)
                .padding(.bottom, 22)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("todayFocus")
            .accessibilityHint("编辑今日焦点")
        }
        .padding(.horizontal, AppTheme.inset).padding(.top, 3)
        .background(alignment: .bottom) { FocusBackdrop() }
    }

    private func heading(_ title: String, detail: String?, elapsed: ElapsedTime? = nil,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                PlanHeading(title: title, detail: detail, elapsed: elapsed)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.medium)).foregroundStyle(AppTheme.ink3)
                    .accessibilityHidden(true)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier(title)
    }

    private func section(_ title: String, detail: String?, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            SectionRule()
            heading(title, detail: detail, action: action)
        }
        .padding(.top, 8).plannerRow()
    }

    private func empty(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "plus").frame(width: 24)
                Text(title)
            }
            .font(.subheadline).frame(minHeight: 44)
        }
        .buttonStyle(.plain).foregroundStyle(AppTheme.accent).plannerRow()
    }
}

private struct FocusBackdrop: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        if reduceTransparency {
            SectionRule().padding(.horizontal, AppTheme.inset)
        } else {
            // Anchor the ridgeline below the title, even for a multiline focus.
            GeometryReader { bounds in
                Image("GoalBackdrop").resizable().scaledToFill()
                    .frame(width: bounds.size.width, height: bounds.size.height)
                    .offset(y: -14)
            }
            .frame(maxHeight: 170)
            .clipped()
            .mask(LinearGradient(stops: [
                .init(color: .clear, location: 0),
                .init(color: .white.opacity(0.24), location: 0.38),
                .init(color: .white.opacity(0.33), location: 0.64),
                .init(color: .white.opacity(0.55), location: 0.82),
                .init(color: .clear, location: 1)
            ], startPoint: .top, endPoint: .bottom))
            .opacity(contrast == .increased ? 0.35 : 1)
            .accessibilityHidden(true)
        }
    }
}

// MARK: - Capture and active lists

private struct TodoCapture: View {
    @ObservedObject var store: PlannerStore
    var fixedList: TodoList?
    @State private var selection: TodoList = .recent
    @State private var text = ""
    @FocusState private var focused: Bool

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 8))
        layout {
            HStack(spacing: 8) {
                Image(systemName: "plus").font(.body.weight(.medium)).foregroundStyle(AppTheme.accent)
                    .accessibilityHidden(true)
                let placeholder = fixedList.map { "添加\($0.rawValue)待办" } ?? "记一件事…"
                TextField(placeholder, text: $text, prompt: Text(placeholder).foregroundColor(AppTheme.ink2))
                    .font(.callout)
                    .focused($focused).submitLabel(.done).onSubmit(submit)
                    .accessibilityIdentifier("todoInput")
                    .frame(minHeight: 44)
            }
            HStack(spacing: 0) {
                if fixedList == nil {
                    ForEach(TodoList.allCases) { list in
                        let selected = selection == list
                        Button { selection = list } label: {
                            Text(list.rawValue)
                                .font(.footnote.weight(selected ? .semibold : .regular))
                                .foregroundStyle(selected ? AppTheme.accent : AppTheme.ink2)
                                .padding(.horizontal, 8)
                                .frame(minWidth: 49, minHeight: 30)
                                .background(selected ? AppTheme.accent.opacity(0.11) : .clear, in: Capsule())
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button(action: submit) {
                        Image(systemName: "arrow.up.circle.fill").font(.title2)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("添加待办")
                }
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.leading, 14).padding(.trailing, 7).frame(minHeight: 48)
        .background(AppTheme.accent.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(AppTheme.line, lineWidth: 0.7) }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(AppTheme.panel)
    }

    private func submit() {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        store.addTodo(text, to: fixedList ?? selection)
        text = ""
        selection = .recent
        focused = true
    }
}

private struct TodoRows: View {
    @ObservedObject var store: PlannerStore
    let list: TodoList
    let items: [PlannerData.TaskItem]
    let edit: (PlannerData.TaskItem) -> Void

    var body: some View {
        ForEach(items) { task in
            PlannerTaskRow(item: task,
                           muted: (task.fadesAt?.timeIntervalSince(store.now) ?? .infinity) <= 48 * 3600,
                           check: { store.completeTodo(id: task.id) }, edit: { edit(task) })
                .plannerRow(inset: PlannerTaskRow.inset)
        }
        .onMove { store.reorderTodos(list, visible: items, from: $0, to: $1) }
    }
}

struct TodoListView: View {
    @ObservedObject var store: PlannerStore
    let list: TodoList
    @State private var query = ""
    @State private var editor: PlannerData.TaskItem?

    var body: some View {
        let items = (list == .recent ? store.recentTodos : store.longTodos)
            .filter { query.isEmpty || $0.text.localizedCaseInsensitiveContains(query) }
        List {
            if list == .long { PlannerSearch(query: $query).plannerRow() }
            if items.isEmpty {
                Text(query.isEmpty ? "暂无\(list.rawValue)待办" : "没有匹配的待办")
                    .foregroundStyle(.secondary).padding(.vertical, 24).plannerRow()
            }
            TodoRows(store: store, list: list, items: items) { editor = $0 }
        }
        .environment(\.editMode, .constant(.active))
        .plannerList()
        .safeAreaInset(edge: .bottom, spacing: 0) { TodoCapture(store: store, fixedList: list) }
        .navigationTitle("\(list.rawValue)待办")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink(value: PlannerRoute.history) { Image(systemName: "archivebox") }
                    .accessibilityLabel("待办历史")
            }
        }
        .sheet(item: $editor) { TodoEditor(store: store, item: $0, list: list) }
    }
}

struct PlannerSearch: View {
    @Binding var query: String
    var body: some View {
        HStack {
            Image(systemName: "magnifyingglass")
            TextField("搜索待办", text: $query)
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).accessibilityLabel("清除")
            }
        }
        .foregroundStyle(AppTheme.ink2)
        .padding(10).background(AppTheme.panelSubtle, in: RoundedRectangle(cornerRadius: 8))
        .padding(.vertical, 12)
    }
}

private struct TodoEditor: View {
    @ObservedObject var store: PlannerStore
    let item: PlannerData.TaskItem
    let list: TodoList
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var deleting = false

    init(store: PlannerStore, item: PlannerData.TaskItem, list: TodoList) {
        self.store = store
        self.item = item
        self.list = list
        _text = State(initialValue: item.text)
    }

    var body: some View {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let target: TodoList = list == .recent ? .long : .recent
        NavigationStack {
            Form {
                Section {
                    TextField("待办内容", text: $text, axis: .vertical).lineLimit(2...6)
                    if let start = item.recentSince, let end = item.fadesAt {
                        timestamp("添加于", Date(timeIntervalSince1970: start))
                        timestamp("自动淡出", end)
                    }
                }
                Section {
                    Button {
                        store.transferTodo(id: item.id, to: target, text: clean)
                        dismiss()
                    } label: {
                        Label("移入\(target.rawValue)待办", systemImage: target == .long ? "bookmark" : "clock")
                    }
                    MoveTodoToFocusButton(store: store, id: item.id, text: clean, list: list,
                                          onMoved: { dismiss() }) {
                        Label("移入今日焦点", systemImage: "sun.max")
                    }
                    if list == .long {
                        Button {
                            store.promoteToGoal(id: item.id, text: clean)
                            dismiss()
                        } label: { Label("转为本周目标", systemImage: "target") }
                    }
                }
                .disabled(clean.isEmpty)
                Button("删除待办", role: .destructive) { deleting = true }
            }
            .navigationTitle("编辑\(list.rawValue)待办").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        store.editTodo(id: item.id, text: clean)
                        dismiss()
                    }.disabled(clean.isEmpty)
                }
            }
            .confirmationDialog("永久删除这条待办？", isPresented: $deleting, titleVisibility: .visible) {
                Button("删除", role: .destructive) { store.deleteTodo(id: item.id); dismiss() }
            }
        }.presentationDetents([.fraction(0.64), .large])
    }

    private func timestamp(_ label: String, _ date: Date) -> some View {
        LabeledContent(label, value: date.formatted(date: .numeric, time: .shortened))
            .font(.subheadline).foregroundStyle(.secondary)
    }
}

struct MoveTodoToFocusButton<Content: View>: View {
    @ObservedObject var store: PlannerStore
    let id: String
    let text: String
    let list: TodoList
    var draft: String? = nil
    let onMoved: () -> Void
    @ViewBuilder let label: () -> Content
    @State private var confirming = false
    @State private var unavailable = false

    var body: some View {
        let current = store.todayMIT
        let replacing = !current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && current != text
        Button {
            if replacing || draft != nil {
                confirming = true
            } else {
                move(replacing: current)
            }
        } label: { label() }
        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || text.count > PlannerData.maxTextLength)
        .onChange(of: store.todayKey) { _ in confirming = false }
        .confirmationDialog(replacing ? "替换今日焦点？" : "移入今日焦点？",
                            isPresented: $confirming, titleVisibility: .visible) {
            Button(replacing ? "替换今日焦点" : "移入今日焦点", role: replacing ? .destructive : nil) {
                move(replacing: current)
            }
            Button("取消", role: .cancel) {}
        } message: {
            let previous = replacing ? "原焦点：\(current)\n" : ""
            let unsaved = draft.map { $0 != current && $0 != text } == true ? "\n未保存的修改将丢弃。" : ""
            Text("\(previous)「\(text)」将从\(list.rawValue)待办移出。\(unsaved)")
        }
        .alert("待办或今日焦点已变更，未移入", isPresented: $unavailable) {
            Button("好", role: .cancel) {}
        }
    }

    private func move(replacing current: String) {
        if store.moveTodoToTodayFocus(id: id, text: text, replacing: current) {
            onMoved()
        } else {
            unavailable = true
        }
    }
}

struct TodoHistoryView: View {
    @ObservedObject var store: PlannerStore
    @State private var completed = false
    @State private var query = ""
    @State private var selected: PlannerData.HistoryEntry?

    var body: some View {
        let entries = store.data.history(completed: completed, at: store.now)
            .filter { query.isEmpty || $0.item.text.localizedCaseInsensitiveContains(query) }
        List {
            VStack {
                Picker("待办状态", selection: $completed) {
                    Text("已淡出").tag(false)
                    Text("已完成").tag(true)
                }.pickerStyle(.segmented)
                PlannerSearch(query: $query)
            }.padding(.top, 12).plannerRow()
            if entries.isEmpty {
                Text(query.isEmpty ? "暂无记录" : "没有匹配的待办").foregroundStyle(.secondary).plannerRow()
            }
            ForEach(entries) { entry in
                Button { selected = entry } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(entry.item.text)
                            Text(detail(entry)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "arrow.uturn.backward").foregroundStyle(AppTheme.accent)
                    }
                    .padding(.vertical, 6).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
        .listStyle(.plain)
        .navigationTitle("待办历史").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(selected?.item.text ?? "", isPresented: Binding(
            get: { selected != nil }, set: { if !$0 { selected = nil } }
        ), titleVisibility: .visible, presenting: selected) { entry in
            Button("取回到近期 · 重新保留 7 天") { store.transferTodo(id: entry.id, to: .recent) }
            Button("放入长期待办") { store.transferTodo(id: entry.id, to: .long) }
            Button("取消", role: .cancel) {}
        }
    }

    private func detail(_ entry: PlannerData.HistoryEntry) -> String {
        let source = entry.week == nil ? "长期" : "近期"
        if let date = entry.date {
            return "\(source) · \(date.formatted(date: .numeric, time: .shortened))"
        }
        return entry.week.map { "原周待办 · \($0)" } ?? "长期待办"
    }
}
