import SwiftUI

struct WeekPlannerView: View {
    @ObservedObject var store: PlannerStore

    let onEditDayMIT: (_ dayKey: String, _ weekKey: String) -> Void
    let onOpenHabitHistory: (_ dayKey: String) -> Void
    let onAssignGoalToDay: (_ goal: PlannerData.TaskItem, _ weekKey: String) -> Void
    let onEditWeekGoal: (_ goal: PlannerData.TaskItem, _ weekKey: String) -> Void
    let onReorderWeekGoals: (_ weekKey: String) -> Void

    @State private var showHalfNorthStar = false
    @State private var expandFutureDays = false
    @State private var newGoalText = ""
    @FocusState private var goalFieldFocused: Bool

    var body: some View {
        let week = store.selectedWeekInfo

        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 12) {
                weekNavigatorCard(week: week)
                halfNorthStarBanner
                weekGoalsCard(week: week)
                dailyScheduleCard(week: week)
            }
            .padding(.horizontal, 14)
            .padding(.top, 2)
            .padding(.bottom, 28)
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: store.selectedWeekKey) { newKey in
            // Auto-expand 7-day plan for future weeks only if any day already has an MIT.
            if newKey > store.currentWeekKey,
               let info = PlannerCalendar.weekInfo(forKey: newKey) {
                let hasAnyMIT = info.dayKeys.contains { !store.dayMIT(for: $0).isEmpty }
                expandFutureDays = hasAnyMIT
            }
        }
    }

    // MARK: - 1. Half-Year Week Coordinate & Capsule Strip

    private func weekNavigatorCard(week: PlannerWeekInfo) -> some View {
        let weeks = store.viewedHalfWeeks
        let currentWeekKey = store.currentWeekKey
        let idx = weeks.firstIndex(where: { $0.key == week.key })
        let total = weeks.count
        let remaining = idx.map { max(0, total - ($0 + 1)) } ?? 0

        return VStack(alignment: .leading, spacing: 11) {
            // Top context line
            HStack(alignment: .center, spacing: 6) {
                Text(store.viewedHalfYear.label)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(HealthTheme.ink2)

                if let idx {
                    Text("· 第 \(idx + 1)/\(total) 周 · 后剩 \(remaining) 周")
                        .font(.system(size: 12))
                        .foregroundColor(HealthTheme.ink3)
                        .monospacedDigit()
                }

                Spacer()

                if !store.isViewingCurrentWeek {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            store.jumpToCurrentWeek()
                        }
                    } label: {
                        Text("回到本周")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(HealthTheme.accent)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(HealthTheme.accentSoft)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            // Horizontal Week Capsule Strip
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 6) {
                        ForEach(weeks) { item in
                            weekCapsule(item, isSelected: item.key == week.key, currentWeekKey: currentWeekKey)
                                .id(item.key)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .onAppear {
                    DispatchQueue.main.async {
                        proxy.scrollTo(week.key, anchor: .center)
                    }
                }
                .onChange(of: store.selectedWeekKey) { key in
                    withAnimation(.easeInOut(duration: 0.22)) {
                        proxy.scrollTo(key, anchor: .center)
                    }
                }
            }

            // Selected Week Headline & Stepper
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .center, spacing: 7) {
                        Text("第 \(week.weekNumber) 周")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(HealthTheme.ink)
                            .monospacedDigit()

                        weekStatusBadge
                    }
                    Text(week.rangeLabel)
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundColor(HealthTheme.ink3)
                }

                Spacer()

                HStack(spacing: 4) {
                    Button {
                        stepWeek(by: -1, in: weeks)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(HealthTheme.ink2)
                            .frame(width: 32, height: 32)
                            .background(HealthTheme.panelSubtle)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("上一周")

                    Button {
                        stepWeek(by: 1, in: weeks)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(HealthTheme.ink2)
                            .frame(width: 32, height: 32)
                            .background(HealthTheme.panelSubtle)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("下一周")
                }
            }
        }
        .healthCard(padding: 14)
    }

    private func weekCapsule(_ item: PlannerWeekInfo, isSelected: Bool, currentWeekKey: String) -> some View {
        let hasGoals = !store.weekGoals(for: item.key).isEmpty
        let hasMIT = item.dayKeys.contains { !store.dayMIT(for: $0).isEmpty }
        let isCurrent = item.key == currentWeekKey
        let isPast = item.key < currentWeekKey

        return Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                store.selectedWeekKey = item.key
            }
        } label: {
            VStack(spacing: 3) {
                Text("W\(item.weekNumber)")
                    .font(.system(size: 12, weight: isSelected || isCurrent ? .bold : .medium, design: .monospaced))
                    .foregroundColor(
                        isSelected ? .white :
                        isCurrent ? HealthTheme.accent :
                        isPast ? HealthTheme.ink2 : HealthTheme.ink3
                    )

                Circle()
                    .fill(
                        isSelected ? Color.white.opacity(hasGoals || hasMIT ? 0.9 : 0) :
                        hasGoals ? HealthTheme.accent :
                        hasMIT ? HealthTheme.gold : Color.clear
                    )
                    .frame(width: 4, height: 4)
            }
            .frame(width: 44, height: 36)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        isSelected ? HealthTheme.accent :
                        isCurrent ? HealthTheme.accentSoft : HealthTheme.panelSubtle
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(isCurrent && !isSelected ? HealthTheme.accent.opacity(0.45) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var weekStatusBadge: some View {
        let (title, fg, bg): (String, Color, Color) = {
            if store.isViewingCurrentWeek {
                return ("本周", HealthTheme.accent, HealthTheme.accentSoft)
            } else if store.isViewingPastWeek {
                return ("过往复盘", HealthTheme.ink2, HealthTheme.panelSubtle)
            } else {
                return ("后续预排", HealthTheme.gold, HealthTheme.goldSoft)
            }
        }()

        return Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(fg)
            .padding(.horizontal, 8)
            .padding(.vertical, 2.5)
            .background(bg)
            .clipShape(Capsule())
    }

    // MARK: - 2. Collapsible Half-Year North Star Reminder

    private var halfNorthStarBanner: some View {
        let half = store.viewedHalfYear
        let goals = store.halfGoals(for: half)
        let activeCount = goals.filter { !$0.done }.count

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showHalfNorthStar.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "scope")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(HealthTheme.accent)
                    Text("\(half.label)主线")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(HealthTheme.ink)
                    Text(goals.isEmpty ? "暂未设定" : "\(activeCount) 项进行中")
                        .font(.system(size: 12))
                        .foregroundColor(HealthTheme.ink3)
                    Spacer()
                    Image(systemName: showHalfNorthStar ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(HealthTheme.ink3)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showHalfNorthStar {
                Divider()
                    .overlay(HealthTheme.line)
                    .padding(.horizontal, 14)

                VStack(alignment: .leading, spacing: 7) {
                    if goals.isEmpty {
                        Button("去「半年」页定下 2–5 个大目标 ▸") {
                            store.activeSegment = .half
                        }
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(HealthTheme.accent)
                    } else {
                        ForEach(goals) { goal in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Image(systemName: goal.done ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 11.5))
                                    .foregroundColor(goal.done ? HealthTheme.accent : HealthTheme.ink3)
                                Text(goal.title)
                                    .font(.system(size: 13.5))
                                    .foregroundColor(goal.done ? HealthTheme.ink3 : HealthTheme.ink)
                                    .strikethrough(goal.done)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
            }
        }
        .background(HealthTheme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(HealthTheme.line, lineWidth: 1)
        )
    }

    // MARK: - 3. Week Goals Card

    private func weekGoalsCard(week: PlannerWeekInfo) -> some View {
        let goals = store.weekGoals(for: week.key)
        let doneCount = goals.filter(\.done).count
        let title = store.isViewingCurrentWeek ? "本周目标" : "W\(week.weekNumber) 目标"

        return VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .center, spacing: 8) {
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(HealthTheme.ink)

                if !goals.isEmpty {
                    Text("\(doneCount)/\(goals.count)")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundColor(doneCount == goals.count ? HealthTheme.olive : HealthTheme.ink3)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(doneCount == goals.count ? HealthTheme.accentSoft : HealthTheme.panelSubtle)
                        .clipShape(Capsule())
                }

                Spacer()

                if goals.count >= 2 {
                    Button {
                        onReorderWeekGoals(week.key)
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(HealthTheme.ink2)
                            .frame(width: 28, height: 28)
                            .background(HealthTheme.panelSubtle)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("调整周目标顺序")
                }
            }

            if store.isViewingCurrentWeek {
                let end = PlannerCalendar.addDays(7, to: week.monday)
                let progress = PlannerCalendar.elapsedProgress(start: week.monday, end: end, now: store.now)
                PlannerProgressBar(label: "本周时间已过", percent: progress.percent, fraction: progress.fraction)
            }

            if goals.isEmpty {
                Text(store.isViewingFutureWeek
                     ? "提前写下这周的大致计划或关键目标"
                     : store.isViewingPastWeek
                     ? "这周没有记录周目标"
                     : "定下这周要完成的核心任务，也可以顺手排到具体某天")
                    .font(.system(size: 13))
                    .foregroundColor(HealthTheme.ink3)
                    .padding(.vertical, 4)
            } else {
                VStack(spacing: 4) {
                    ForEach(goals) { goal in
                        weekGoalRow(goal, week: week)
                    }
                }
            }

            // Inline Quick Add Goal Input
            HStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(HealthTheme.accent)
                TextField(
                    store.isViewingFutureWeek ? "提前规划 W\(week.weekNumber) 目标..." : "添加一条周目标...",
                    text: $newGoalText
                )
                .font(.system(size: 14))
                .foregroundColor(HealthTheme.ink)
                .submitLabel(.done)
                .focused($goalFieldFocused)
                .onSubmit {
                    commitNewGoal(weekKey: week.key)
                }

                if !newGoalText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button("添加") {
                        commitNewGoal(weekKey: week.key)
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(HealthTheme.accent)
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(HealthTheme.panelSubtle)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .healthCard(padding: 15)
    }

    private func weekGoalRow(_ goal: PlannerData.TaskItem, week: PlannerWeekInfo) -> some View {
        let assignedIdx = store.assignedDayIndex(forGoalText: goal.text, in: week)

        return HStack(alignment: .center, spacing: 8) {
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
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Assign to a day in this week (周 -> 日 轻联动)
            Button {
                onAssignGoalToDay(goal, week.key)
            } label: {
                if let idx = assignedIdx {
                    Text("周\(PlannerCalendar.weekdayChars[idx])")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(HealthTheme.accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(HealthTheme.accentSoft)
                        .clipShape(Capsule())
                } else {
                    Image(systemName: "calendar.badge.plus")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundColor(HealthTheme.ink3)
                        .frame(width: 30, height: 30)
                        .contentShape(Rectangle())
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(assignedIdx != nil ? "已安排到周\(PlannerCalendar.weekdayChars[assignedIdx!])，点此调整" : "排到本周某天")

            Menu {
                Button {
                    onEditWeekGoal(goal, week.key)
                } label: {
                    Label("编辑文字", systemImage: "pencil")
                }
                Button {
                    onAssignGoalToDay(goal, week.key)
                } label: {
                    Label("排到某天作为焦点", systemImage: "calendar.badge.plus")
                }
                Button(role: .destructive) {
                    store.deleteWeekGoal(id: goal.id, weekKey: week.key)
                } label: {
                    Label("删除目标", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13))
                    .foregroundColor(HealthTheme.ink3)
                    .frame(width: 24, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - 4. 7-Day Daily Focus Card (周内每日焦点排期与记录)

    private func dailyScheduleCard(week: PlannerWeekInfo) -> some View {
        let filledCount = week.dayKeys.filter { !store.dayMIT(for: $0).isEmpty }.count
        let isFuture = store.isViewingFutureWeek
        let showRows = !isFuture || expandFutureDays

        return VStack(alignment: .leading, spacing: 10) {
            Button {
                if isFuture {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        expandFutureDays.toggle()
                    }
                }
            } label: {
                HStack(alignment: .center, spacing: 8) {
                    Text(store.isViewingPastWeek ? "每日焦点记录" : "每日焦点排期")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(HealthTheme.ink)

                    Text("\(filledCount)/7")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundColor(HealthTheme.ink3)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(HealthTheme.panelSubtle)
                        .clipShape(Capsule())

                    Spacer()

                    if isFuture {
                        HStack(spacing: 3) {
                            Text(expandFutureDays ? "收起" : "展开 7 天")
                                .font(.system(size: 12, weight: .medium))
                            Image(systemName: expandFutureDays ? "chevron.up" : "chevron.down")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .foregroundColor(HealthTheme.accent)
                    } else {
                        Text("每天聚焦 1 件事")
                            .font(.system(size: 11.5))
                            .foregroundColor(HealthTheme.ink3)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!isFuture)

            if showRows {
                VStack(spacing: 0) {
                    ForEach(Array(week.days.enumerated()), id: \.offset) { index, date in
                        let dayKey = week.dayKeys[index]
                        dayFocusRow(
                            dayIndex: index,
                            date: date,
                            dayKey: dayKey,
                            weekKey: week.key,
                            isLast: index == 6
                        )
                    }
                }
            } else {
                Text("后续周不必每天填满；需要提前定节点时可随时展开安排")
                    .font(.system(size: 12.5))
                    .foregroundColor(HealthTheme.ink3)
            }
        }
        .healthCard(padding: 15)
    }

    private func dayFocusRow(dayIndex: Int, date: Date, dayKey: String, weekKey: String, isLast: Bool) -> some View {
        let mit = store.dayMIT(for: dayKey)
        let isToday = dayKey == store.todayKey
        let isFuture = dayKey > store.todayKey
        let dayNum = PlannerCalendar.gregorian().component(.day, from: date)
        let habitSnap = isFuture ? nil : store.habitSnapshot(forDayKey: dayKey)

        let placeholder: String = {
            if isToday { return "写下今天最重要的一件事" }
            if isFuture { return "按需预排节点" }
            return "未记录"
        }()

        return VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 8) {
                Button {
                    onEditDayMIT(dayKey, weekKey)
                } label: {
                    HStack(alignment: .top, spacing: 10) {
                        // Left accent bar for today
                        RoundedRectangle(cornerRadius: 2)
                            .fill(isToday ? HealthTheme.accent : Color.clear)
                            .frame(width: 3, height: 22)
                            .padding(.top, 2)

                        // Day column
                        HStack(spacing: 4) {
                            Text("周\(PlannerCalendar.weekdayChars[dayIndex])")
                                .font(.system(size: 12, weight: isToday ? .bold : .medium))
                                .foregroundColor(isToday ? HealthTheme.accent : HealthTheme.ink3)
                            Text("\(dayNum)")
                                .font(.system(size: 13.5, weight: isToday ? .bold : .semibold, design: .monospaced))
                                .foregroundColor(isToday ? HealthTheme.accent : HealthTheme.ink2)
                        }
                        .frame(width: 54, alignment: .leading)
                        .padding(.top, 2)

                        // MIT text
                        Text(mit.isEmpty ? placeholder : mit)
                            .font(.system(size: 14, weight: isToday && !mit.isEmpty ? .semibold : .regular))
                            .foregroundColor(mit.isEmpty ? HealthTheme.ink3.opacity(0.75) : HealthTheme.ink)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isToday || (habitSnap?.totalCount ?? 0) > 0 {
                    VStack(alignment: .trailing, spacing: 5) {
                        if isToday {
                            Text("今天")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundColor(HealthTheme.accent)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(HealthTheme.accentSoft)
                                .clipShape(Capsule())
                        }

                        if let habitSnap, habitSnap.totalCount > 0 {
                            Button {
                                onOpenHabitHistory(dayKey)
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: habitSnap.isAllDone ? "checkmark.circle.fill" : "repeat")
                                        .font(.system(size: 9.5, weight: .semibold))
                                    Text("例行 \(habitSnap.doneCount)/\(habitSnap.totalCount)")
                                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                }
                                .foregroundColor(
                                    habitSnap.isAllDone ? HealthTheme.olive :
                                    habitSnap.doneCount > 0 ? HealthTheme.gold : HealthTheme.ink3
                                )
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 3)
                                .background(
                                    habitSnap.isAllDone ? HealthTheme.accentSoft :
                                    habitSnap.doneCount > 0 ? HealthTheme.goldSoft : HealthTheme.panelSubtle
                                )
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("查看\(PlannerCalendar.shortDayLabel(forDayKey: dayKey))例行记录，已完成\(habitSnap.doneCount)项，共\(habitSnap.totalCount)项")
                        }
                    }
                }
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 4)
            .background(isToday ? HealthTheme.accent.opacity(0.04) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            if !isLast {
                Divider()
                    .overlay(HealthTheme.line)
                    .padding(.leading, 14)
            }
        }
    }

    // MARK: - Helpers

    private func stepWeek(by delta: Int, in weeks: [PlannerWeekInfo]) {
        guard let curIdx = weeks.firstIndex(where: { $0.key == store.selectedWeekKey }) else { return }
        let targetIdx = curIdx + delta
        if weeks.indices.contains(targetIdx) {
            withAnimation(.easeInOut(duration: 0.18)) {
                store.selectedWeekKey = weeks[targetIdx].key
            }
        } else {
            // Cross half-year boundary smoothly
            store.shiftHalf(by: delta > 0 ? 1 : -1)
            let updatedWeeks = store.viewedHalfWeeks
            if let edge = delta > 0 ? updatedWeeks.first : updatedWeeks.last {
                store.selectedWeekKey = edge.key
            }
        }
    }

    private func commitNewGoal(weekKey: String) {
        let trimmed = newGoalText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        store.addWeekGoal(trimmed, weekKey: weekKey)
        newGoalText = ""
    }
}
