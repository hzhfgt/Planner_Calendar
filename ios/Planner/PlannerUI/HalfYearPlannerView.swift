import SwiftUI

struct HalfMainline: View {
    let goals: [PlannerData.HalfGoal]
    let half: PlannerHalfYear

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label("半年主线", systemImage: "mountain.2").font(.subheadline.bold())
                Spacer()
                Text(half.label).font(.caption)
            }
            if goals.isEmpty {
                Text("暂无半年目标").foregroundStyle(.secondary)
            }
            ForEach(goals) { goal in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: goal.done ? "checkmark" : "circle.fill")
                        .font(.system(size: goal.done ? 10 : 5)).frame(width: 12)
                        .accessibilityLabel(goal.done ? "已完成" : "未完成")
                    Text(goal.title).fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(goal.done ? AppTheme.ink2 : AppTheme.accent)
            }
        }
        .font(.subheadline).foregroundStyle(AppTheme.accent)
        .padding(.horizontal, 20).padding(.vertical, 16)
        .background(AppTheme.accent.opacity(0.055))
    }
}

private struct HalfSelector: View {
    let half: PlannerHalfYear
    let change: (Int) -> Void

    var body: some View {
        HStack {
            Button { change(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                .accessibilityLabel("前半年").disabled(half.year == 1000 && half.half == 0)
            Spacer()
            Text(half.label).font(.headline)
            Spacer()
            Button { change(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                .accessibilityLabel("后半年").disabled(half.year == 9999 && half.half == 1)
        }.buttonStyle(.plain).padding(.horizontal, 10)
    }
}

struct WeekPanorama: View {
    @ObservedObject var store: PlannerStore
    @State private var half: PlannerHalfYear
    @State private var month: Int

    init(store: PlannerStore) {
        self.store = store
        let week = store.currentWeekInfo
        _half = State(initialValue: PlannerCalendar.halfYear(for: week.days[3]))
        _month = State(initialValue: week.month)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                HalfSelector(half: half) { delta in
                    half = half.shifted(by: delta)
                    month = half.half * 6 + (delta < 0 ? 6 : 1)
                }
                HalfMainline(goals: store.halfGoals(for: half), half: half)
                Picker("月份", selection: $month) {
                    ForEach(1...6, id: \.self) { index in
                        let value = half.half * 6 + index
                        Text("\(value)月").tag(value)
                    }
                }
                .pickerStyle(.segmented).padding(.horizontal, 16).padding(.vertical, 12)

                // The Thursday determines the owner month, including split years.
                ForEach(store.weeks(in: half).filter { $0.month == month }) { week in
                    NavigationLink(value: PlannerRoute.week(week.key)) { summary(week) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("overview-\(week.key)")
                    Divider().padding(.horizontal, 20)
                }
            }
        }
        .navigationTitle("周全景与复盘").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("本月") {
                    half = PlannerCalendar.halfYear(for: store.currentWeekInfo.days[3])
                    month = store.currentWeekInfo.month
                }
            }
        }
    }

    private func summary(_ week: PlannerWeekInfo) -> some View {
        let goals = store.weekGoals(for: week.key)
        let current = week.key == store.currentWeekKey
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(current ? "本周" : "第 \(week.weekNumber) 周")
                    .font(.subheadline.bold()).foregroundStyle(AppTheme.accent)
                Text(week.rangeLabel)
                Spacer()
                if let detail = goals.completionLabel { Text("已完成 \(detail)") }
                Image(systemName: "chevron.right")
            }
            .font(.caption).foregroundStyle(AppTheme.ink2)
            if goals.isEmpty {
                Text("未制定周目标").foregroundStyle(.secondary)
            }
            ForEach(goals) { goal in
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Image(systemName: goal.done ? "checkmark.circle" : "circle")
                        .foregroundStyle(goal.done ? AppTheme.olive : AppTheme.ink3)
                        .accessibilityLabel(goal.done ? "已完成" : "未完成")
                    Text(goal.text)
                        .foregroundStyle(goal.done ? AppTheme.ink2 : AppTheme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .font(.subheadline).multilineTextAlignment(.leading)
        .padding(.horizontal, 10).padding(.vertical, 12)
        .background(current ? AppTheme.accentSoft : .clear)
        .overlay(alignment: .leading) {
            if current { Rectangle().fill(AppTheme.accent).frame(width: 3) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .padding(.horizontal, 10).contentShape(Rectangle())
    }
}

struct HalfYearPlannerView: View {
    @ObservedObject var store: PlannerStore
    @State private var offset = 0
    @State private var add = false
    @State private var editor: PlannerData.HalfGoal?

    var body: some View {
        let half = store.currentHalfYear.shifted(by: offset)
        let goals = store.halfGoals(for: half)
        let time = PlannerCalendar.elapsedProgress(start: half.startDate(), end: half.exclusiveEndDate(), now: store.now)
        List {
            HalfSelector(half: half) { offset += $0 }.plannerRow(inset: 0)
            HStack {
                PlanHeading(title: "半年目标", detail: goals.isEmpty ? nil : "\(goals.filter(\.done).count)/\(goals.count)",
                            elapsed: ElapsedTime(time: time, period: "半年", segments: 6))
                Button { add = true } label: { Image(systemName: "plus").frame(width: 44, height: 44) }
                    .accessibilityLabel("添加半年目标").buttonStyle(.plain).foregroundStyle(AppTheme.accent)
            }.plannerRow()
            if goals.isEmpty {
                Button("添加半年目标") { add = true }.padding(.vertical, 16).plannerRow()
            }
            ForEach(goals) { goal in
                HStack(alignment: .top, spacing: 0) {
                    PlannerCheckCircle(done: goal.done) { store.toggleHalfGoal(id: goal.id) }
                    Button { editor = goal } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(goal.title).font(.callout)
                                .foregroundStyle(goal.done ? AppTheme.muted : AppTheme.ink)
                            if !goal.note.isEmpty {
                                Text(goal.note).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .multilineTextAlignment(.leading).padding(.vertical, 9)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }.padding(.vertical, 5).plannerRow(inset: PlannerTaskRow.inset)
            }
        }
        .plannerList()
        .navigationTitle("半年目标")
        .toolbar {
            if offset != 0 { Button("本半年") { offset = 0 } }
        }
        .sheet(isPresented: $add) { HalfGoalEditorSheet(store: store, goalId: nil, half: half) }
        .sheet(item: $editor) { HalfGoalEditorSheet(store: store, goalId: $0.id, half: half) }
    }
}
