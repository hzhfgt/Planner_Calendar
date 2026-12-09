import SwiftUI

struct TodayPlannerView: View {
    @ObservedObject var store: PlannerStore

    let onEditTodayMIT: () -> Void
    let onEditWeekGoal: (_ goal: PlannerData.TaskItem, _ weekKey: String) -> Void
    let onManageHabits: () -> Void
    let onOpenHabitHistory: (_ dayKey: String) -> Void
    let onOpenPreviousWeekTodos: () -> Void
    let onEditTodo: (TextItemEditTarget) -> Void
    let onReorderTodos: (ReorderListTarget) -> Void

    @State private var showQuickAdd = false
    @State private var quickAddText = ""
    @FocusState private var quickAddFocused: Bool

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 12) {
                    todayFocusHeroCard
                    currentWeekGoalsCard
                    dailyHabitsCard
                    todoListCard
                        .id("todayTodosCard")
                }
                .padding(.horizontal, 14)
                .padding(.top, 2)
                .padding(.bottom, 28)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: store.weekTodoScrollTrigger) { _ in
                withAnimation(.easeInOut(duration: 0.25)) {
                    proxy.scrollTo("todayTodosCard", anchor: .top)
                }
            }
        }
    }

    // MARK: - 1. Today's Most Important Thing (Hero Card)

    private var todayFocusHeroCard: some View {
        let mit = store.todayMIT

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                Label("今日最重要的一件事", systemImage: "sun.max.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(HealthTheme.accent)

                Spacer()

                if !mit.isEmpty {
                    Button {
                        onEditTodayMIT()
                    } label: {
                        Text("编辑")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(HealthTheme.ink3)
                    }
                    .buttonStyle(.plain)
                }
            }

            Button {
                onEditTodayMIT()
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    if mit.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "plus.circle.fill")
                                .font(.system(size: 18))
                                .foregroundColor(HealthTheme.accent.opacity(0.85))
                            Text("早上花 1 分钟，定下今天最核心的一件事")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundColor(HealthTheme.ink2)
                        }
                        .padding(.vertical, 6)
                    } else {
                        Text(mit)
                            .font(.system(size: 21, weight: .semibold))
                            .foregroundColor(HealthTheme.ink)
                            .lineSpacing(4)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, 2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(mit.isEmpty ? "填写今日最重要的一件事" : "编辑今日最重要的一件事：\(mit)")
        }
        .padding(16)
        .background(
            LinearGradient(
                colors: [Color.white, Color(red: 247/255, green: 250/255, blue: 248/255)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(HealthTheme.accent.opacity(0.22), lineWidth: 1)
        )
        .shadow(color: HealthTheme.accent.opacity(0.05), radius: 10, y: 4)
    }

    // MARK: - 1.5. Current Week Goals Card (本周目标一览)

    private var currentWeekGoalsCard: some View {
        let week = store.currentWeekInfo
        let weekGoals = store.currentWeekGoals
        let doneCount = weekGoals.filter(\.done).count
        let todayIdx = week.dayKeys.firstIndex(of: store.todayKey)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "target")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(HealthTheme.accent)
                    Text("本周目标")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundColor(HealthTheme.ink)
                }

                if !weekGoals.isEmpty {
                    Text("\(doneCount)/\(weekGoals.count)")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundColor(doneCount == weekGoals.count ? HealthTheme.olive : HealthTheme.ink3)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(doneCount == weekGoals.count ? HealthTheme.accentSoft : HealthTheme.panelSubtle)
                        .clipShape(Capsule())
                }

                Spacer()

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        store.jumpToCurrentWeek()
                        store.activeSegment = .week
                    }
                } label: {
                    HStack(spacing: 2) {
                        Text(weekGoals.isEmpty ? "去设定" : "周规划")
                            .font(.system(size: 12, weight: .medium))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundColor(HealthTheme.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(HealthTheme.accentSoft)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            if weekGoals.isEmpty {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        store.jumpToCurrentWeek()
                        store.activeSegment = .week
                    }
                } label: {
                    HStack {
                        Text("本周尚未定目标，点右上角去周规划写下关键目标")
                            .font(.system(size: 13))
                            .foregroundColor(HealthTheme.ink3)
                        Spacer()
                    }
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
            } else {
                VStack(spacing: 2) {
                    ForEach(weekGoals) { goal in
                        let assignedIdx = store.assignedDayIndex(forGoalText: goal.text, in: week)
                        let assignedToToday = assignedIdx != nil && assignedIdx == todayIdx

                        HStack(alignment: .center, spacing: 8) {
                            PlannerCheckCircle(done: goal.done) {
                                store.toggleWeekGoal(id: goal.id, weekKey: week.key)
                            }

                            Button {
                                onEditWeekGoal(goal, week.key)
                            } label: {
                                Text(goal.text)
                                    .font(.system(size: 14.5))
                                    .foregroundColor(goal.done ? HealthTheme.ink3 : HealthTheme.ink)
                                    .strikethrough(goal.done)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.vertical, 4)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if let assignedIdx {
                                Text(assignedToToday ? "今日焦点" : "周\(PlannerCalendar.weekdayChars[assignedIdx])")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundColor(assignedToToday ? HealthTheme.accent : HealthTheme.ink3)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
                                    .background(assignedToToday ? HealthTheme.accentSoft : HealthTheme.panelSubtle)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                }
            }
        }
        .healthCard(padding: 15)
    }

    // MARK: - 2. Daily Habits Card (今日例行 · 纯周期习惯)

    private var dailyHabitsCard: some View {
        let habits = store.todayHabits
        let doneCount = habits.filter(\.done).count
        let yesterdaySnap = store.yesterdayHabitSnapshot

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 6) {
                Text("今日例行")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundColor(HealthTheme.ink)

                if !habits.isEmpty {
                    Text("\(doneCount)/\(habits.count)")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundColor(doneCount == habits.count ? HealthTheme.olive : HealthTheme.ink3)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(doneCount == habits.count ? HealthTheme.accentSoft : HealthTheme.panelSubtle)
                        .clipShape(Capsule())
                }

                Spacer(minLength: 4)

                Button {
                    onOpenHabitHistory(store.yesterdayKey)
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("往日记录")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundColor(HealthTheme.ink2)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(HealthTheme.panelSubtle)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("查看往日例行完成情况")

                Button {
                    onManageHabits()
                } label: {
                    HStack(spacing: 3.5) {
                        Image(systemName: "repeat")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("管理习惯")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundColor(HealthTheme.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(HealthTheme.accentSoft)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            if habits.isEmpty {
                HStack(spacing: 10) {
                    Text(store.data.recurringTodos.isEmpty
                         ? "设置每天喝药、隔天健身等规律习惯，到期自动提醒"
                         : "今天没有到期的例行习惯")
                        .font(.system(size: 13))
                        .foregroundColor(HealthTheme.ink3)
                    Spacer(minLength: 0)
                    if store.data.recurringTodos.isEmpty {
                        Button("去添加") {
                            onManageHabits()
                        }
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(HealthTheme.accent)
                    }
                }
                .padding(.vertical, 4)
            } else {
                VStack(spacing: 2) {
                    ForEach(habits) { habit in
                        HStack(alignment: .center, spacing: 8) {
                            PlannerCheckCircle(done: habit.done) {
                                store.toggleTodayHabit(id: habit.id)
                            }

                            Text(habit.text)
                                .font(.system(size: 14.5))
                                .foregroundColor(habit.done ? HealthTheme.ink3 : HealthTheme.ink)
                                .strikethrough(habit.done)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            if let badge = store.habitFrequencyBadge(for: habit) {
                                Text(badge)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(HealthTheme.ink3)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2.5)
                                    .background(HealthTheme.panelSubtle)
                                    .clipShape(Capsule())
                            }
                        }
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            store.toggleTodayHabit(id: habit.id)
                        }
                        .contextMenu {
                            Button(habit.done ? "标为未完成" : "标为已完成") {
                                store.toggleTodayHabit(id: habit.id)
                            }
                            Button("今天跳过此项", role: .destructive) {
                                store.skipTodayHabit(id: habit.id)
                            }
                        }
                    }
                }
            }

            if yesterdaySnap.totalCount > 0 {
                Divider()
                    .overlay(HealthTheme.line)
                    .padding(.top, 2)

                Button {
                    onOpenHabitHistory(store.yesterdayKey)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: yesterdaySnap.isAllDone ? "checkmark.circle.fill" : "clock.arrow.circlepath")
                            .font(.system(size: 12))
                            .foregroundColor(yesterdaySnap.isAllDone ? HealthTheme.olive : HealthTheme.ink3)

                        Text(yesterdaySummaryText(yesterdaySnap))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(HealthTheme.ink2)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        HStack(spacing: 2) {
                            Text("查看往日")
                                .font(.system(size: 11.5, weight: .medium))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundColor(HealthTheme.accent)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .healthCard(padding: 15)
    }

    private func yesterdaySummaryText(_ snap: PlannerDailyHabitSnapshot) -> String {
        if snap.isAllDone {
            return "昨日例行全部完成（\(snap.doneCount)/\(snap.totalCount)）"
        }
        return "昨日例行完成 \(snap.doneCount)/\(snap.totalCount)"
    }

    // MARK: - 3. Todos Card (本周待办·周刷新 ｜ 长期待办·持续累积)

    private var todoListCard: some View {
        let weekItems = store.currentWeekTodos
        let longItems = store.longTodos
        let weekPending = weekItems.filter { !$0.done }.count
        let longPending = longItems.filter { !$0.done }.count
        let activeItems = store.todoScope == .week ? weekItems : longItems

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                // Scope toggle: 本周 | 长期
                HStack(spacing: 2) {
                    todoScopeButton(.week, title: "本周待办", count: weekPending)
                    todoScopeButton(.long, title: "长期待办", count: longPending)
                }
                .padding(2)
                .background(HealthTheme.panelSubtle)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                Spacer(minLength: 4)

                if activeItems.count >= 2 {
                    Button {
                        onReorderTodos(store.todoScope == .week ? .currentWeekTodos : .longTodos)
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(HealthTheme.ink2)
                            .frame(width: 30, height: 30)
                            .background(HealthTheme.panelSubtle)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("调整待办顺序")
                }

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        showQuickAdd = true
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        quickAddFocused = true
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 30, height: 30)
                        .background(HealthTheme.accent)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(store.todoScope == .week ? "新增本周待办" : "新增长期待办")
            }

            // Subtle scope description
            Text(store.todoScope == .week
                 ? "近期琐事，每周一自动刷新，不累积焦虑"
                 : "有空再办的想法池，可随时转入本周执行")
                .font(.system(size: 11.5))
                .foregroundColor(HealthTheme.ink3)

            // Inline Quick-Add Bar
            if showQuickAdd {
                HStack(spacing: 8) {
                    TextField(
                        store.todoScope == .week ? "记一件本周待办，如：买垃圾袋" : "记一个长期想法或待办",
                        text: $quickAddText
                    )
                    .font(.system(size: 14.5))
                    .foregroundColor(HealthTheme.ink)
                    .submitLabel(.done)
                    .focused($quickAddFocused)
                    .onSubmit {
                        commitQuickAdd(keepOpen: true)
                    }

                    Button {
                        if quickAddText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            showQuickAdd = false
                            quickAddFocused = false
                        } else {
                            commitQuickAdd(keepOpen: false)
                        }
                    } label: {
                        Text(quickAddText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "取消" : "添加")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(quickAddText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? HealthTheme.ink3 : HealthTheme.accent)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(HealthTheme.panelSubtle)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(HealthTheme.accent.opacity(0.45), lineWidth: 1)
                )
            }

            // Items List
            if activeItems.isEmpty {
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        showQuickAdd = true
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        quickAddFocused = true
                    }
                } label: {
                    HStack {
                        Text(store.todoScope == .week ? "本周清单很干净，点右上角 ＋ 随手记" : "暂无长期事项，想到什么随时存进来")
                            .font(.system(size: 13))
                            .foregroundColor(HealthTheme.ink3)
                        Spacer()
                    }
                    .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
            } else {
                VStack(spacing: 2) {
                    ForEach(activeItems) { item in
                        todoRow(item, isLong: store.todoScope == .long)
                    }
                }
            }

            // Unobtrusive Previous-Week Recovery Footer (only under 本周 when applicable)
            if store.todoScope == .week && store.shouldShowPreviousWeekHint {
                Divider()
                    .overlay(HealthTheme.line)
                    .padding(.top, 2)

                HStack(spacing: 8) {
                    Button {
                        onOpenPreviousWeekTodos()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 12))
                            Text("上周有 \(store.previousWeekUnfinishedTodos.count) 项未完成 · 按需捡回")
                                .font(.system(size: 12, weight: .medium))
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .foregroundColor(HealthTheme.ink3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Button {
                        withAnimation {
                            store.dismissPreviousWeekBanner()
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(HealthTheme.ink3.opacity(0.7))
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("忽略上周未完成提示")
                }
                .padding(.top, 2)
            }
        }
        .healthCard(padding: 15)
    }

    private func todoScopeButton(_ scope: PlannerTodoScope, title: String, count: Int) -> some View {
        let selected = store.todoScope == scope
        return Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                store.todoScope = scope
            }
        } label: {
            HStack(spacing: 4) {
                Text(title)
                    .font(.system(size: 13, weight: selected ? .semibold : .medium))
                if count > 0 {
                    Text("\(count)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(selected ? HealthTheme.accent : HealthTheme.ink3)
                }
            }
            .foregroundColor(selected ? HealthTheme.ink : HealthTheme.ink2)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(selected ? HealthTheme.panel : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .shadow(color: selected ? .black.opacity(0.05) : .clear, radius: 2, y: 1)
        }
        .buttonStyle(.plain)
    }

    private func todoRow(_ item: PlannerData.TaskItem, isLong: Bool) -> some View {
        HStack(alignment: .center, spacing: 8) {
            PlannerCheckCircle(done: item.done) {
                if isLong {
                    store.toggleLongTodo(id: item.id)
                } else {
                    store.toggleCurrentWeekTodo(id: item.id)
                }
            }

            Button {
                onEditTodo(isLong ? .longTodo(id: item.id, text: item.text) : .weekTodo(id: item.id, text: item.text))
            } label: {
                Text(item.text)
                    .font(.system(size: 14.5))
                    .foregroundColor(item.done ? HealthTheme.ink3 : HealthTheme.ink)
                    .strikethrough(item.done)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                Button {
                    onEditTodo(isLong ? .longTodo(id: item.id, text: item.text) : .weekTodo(id: item.id, text: item.text))
                } label: {
                    Label("编辑", systemImage: "pencil")
                }

                if isLong {
                    Button {
                        store.moveLongTodoToCurrentWeekTodo(id: item.id)
                    } label: {
                        Label("移入本周待办", systemImage: "arrow.uturn.left")
                    }
                    Button {
                        store.promoteLongTodoToCurrentWeekGoal(id: item.id)
                    } label: {
                        Label("转为本周目标", systemImage: "target")
                    }
                }

                Button(role: .destructive) {
                    if isLong {
                        store.deleteLongTodo(id: item.id)
                    } else {
                        store.deleteCurrentWeekTodo(id: item.id)
                    }
                } label: {
                    Label("删除", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(HealthTheme.ink3)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("更多操作")
        }
    }

    private func commitQuickAdd(keepOpen: Bool) {
        let trimmed = quickAddText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            if !keepOpen {
                showQuickAdd = false
                quickAddFocused = false
            }
            return
        }
        if store.todoScope == .week {
            store.addCurrentWeekTodo(trimmed)
        } else {
            store.addLongTodo(trimmed)
        }
        quickAddText = ""
        if !keepOpen {
            showQuickAdd = false
            quickAddFocused = false
        } else {
            quickAddFocused = true
        }
    }
}
