import SwiftUI

struct HalfYearPlannerView: View {
    @ObservedObject var store: PlannerStore
    var isBackupBusy: Bool = false

    let onAddHalfGoal: (PlannerHalfYear) -> Void
    let onEditHalfGoal: (PlannerData.HalfGoal) -> Void
    let onExportBackup: () -> Void
    let onImportBackup: () -> Void

    var body: some View {
        let half = store.viewedHalfYear
        let weeks = store.viewedHalfWeeks

        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 12) {
                halfProgressCard(half: half)
                halfGoalsCard(half: half)
                panoramicWeeksCard(half: half, weeks: weeks)
                backupFooter
            }
            .padding(.horizontal, 14)
            .padding(.top, 2)
            .padding(.bottom, 28)
        }
    }

    // MARK: - 1. Half-Year Switcher & Time Progress

    private func halfProgressCard(half: PlannerHalfYear) -> some View {
        let stats = store.viewedHalfWeekStats
        let progress = PlannerCalendar.elapsedProgress(
            start: half.startDate(),
            end: half.exclusiveEndDate(),
            now: store.now
        )

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 8) {
                HStack(spacing: 6) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            store.shiftHalf(by: -1)
                        }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(HealthTheme.ink2)
                            .frame(width: 30, height: 30)
                            .background(HealthTheme.panelSubtle)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("上一个半年")

                    Text(half.label)
                        .font(.system(size: 16.5, weight: .bold))
                        .foregroundColor(HealthTheme.ink)
                        .frame(minWidth: 108)

                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            store.shiftHalf(by: 1)
                        }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(HealthTheme.ink2)
                            .frame(width: 30, height: 30)
                            .background(HealthTheme.panelSubtle)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("下一个半年")
                }

                Spacer()

                if store.halfOffset != 0 {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) {
                            store.jumpToCurrentHalf()
                        }
                    } label: {
                        Text("当前半年")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(HealthTheme.accent)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(HealthTheme.accentSoft)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 0) {
                statPill(value: "\(stats.passed)", unit: "周", label: "已过")
                Divider().frame(height: 28).overlay(HealthTheme.line)
                statPill(value: "\(stats.total)", unit: "周", label: "本半年共")
                Divider().frame(height: 28).overlay(HealthTheme.line)
                statPill(
                    value: "\(stats.remaining)",
                    unit: "周",
                    label: "剩余",
                    highlight: stats.remaining > 0 && store.halfOffset == 0
                )
            }
            .padding(.vertical, 8)
            .background(HealthTheme.panelSubtle)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            PlannerProgressBar(label: "半年时间已过", percent: progress.percent, fraction: progress.fraction)
        }
        .healthCard(padding: 15)
    }

    private func statPill(value: String, unit: String, label: String, highlight: Bool = false) -> some View {
        VStack(spacing: 2) {
            HStack(alignment: .lastTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(highlight ? HealthTheme.accent : HealthTheme.ink)
                Text(unit)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(HealthTheme.ink3)
            }
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(HealthTheme.ink3)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 2. Half-Year North Star Goals

    private func halfGoalsCard(half: PlannerHalfYear) -> some View {
        let goals = store.halfGoals(for: half)
        let doneCount = goals.filter(\.done).count

        return VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .center, spacing: 8) {
                Text("半年主线目标")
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

                Button {
                    onAddHalfGoal(half)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 30, height: 30)
                        .background(HealthTheme.accent)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("添加半年目标")
            }

            if goals.isEmpty {
                Button {
                    onAddHalfGoal(half)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("定下这半年的 2–5 个大方向")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(HealthTheme.ink2)
                        Text("不用复杂拆解，作为脑子里的主线随时对照")
                            .font(.system(size: 12))
                            .foregroundColor(HealthTheme.ink3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
            } else {
                VStack(spacing: 4) {
                    ForEach(goals) { goal in
                        HStack(alignment: .top, spacing: 8) {
                            PlannerCheckCircle(done: goal.done) {
                                store.toggleHalfGoal(id: goal.id)
                            }
                            .padding(.top, 1)

                            Button {
                                onEditHalfGoal(goal)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(goal.title)
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundColor(goal.done ? HealthTheme.ink3 : HealthTheme.ink)
                                        .strikethrough(goal.done)
                                    if !goal.note.isEmpty {
                                        Text(goal.note)
                                            .font(.system(size: 12.5))
                                            .foregroundColor(HealthTheme.ink3)
                                    }
                                }
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 5)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .healthCard(padding: 15)
    }

    // MARK: - 3. 26-Week Panoramic Map (Grouped by Month)

    private func panoramicWeeksCard(half: PlannerHalfYear, weeks: [PlannerWeekInfo]) -> some View {
        let months = Array((half.half * 6 + 1)...(half.half * 6 + 6))
        let currentWeekKey = store.currentWeekKey

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("26 周全景")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(HealthTheme.ink)
                Spacer()
                Text("点任意周进入规划 / 复盘")
                    .font(.system(size: 11.5))
                    .foregroundColor(HealthTheme.ink3)
            }

            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(months, id: \.self) { month in
                    let monthWeeks = weeks.filter { $0.month == month }
                    if !monthWeeks.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text("\(month) 月")
                                    .font(.system(size: 12.5, weight: .bold))
                                    .foregroundColor(isCurrentMonth(month, in: half) ? HealthTheme.accent : HealthTheme.ink2)
                                if isCurrentMonth(month, in: half) {
                                    Text("本月")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundColor(HealthTheme.accent)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1.5)
                                        .background(HealthTheme.accentSoft)
                                        .clipShape(Capsule())
                                }
                                Rectangle()
                                    .fill(HealthTheme.line)
                                    .frame(height: 1)
                            }

                            VStack(spacing: 6) {
                                ForEach(monthWeeks) { week in
                                    panoramicWeekRow(week, currentWeekKey: currentWeekKey)
                                }
                            }
                        }
                    }
                }
            }
        }
        .healthCard(padding: 15)
    }

    private func panoramicWeekRow(_ week: PlannerWeekInfo, currentWeekKey: String) -> some View {
        let isCurrent = week.key == currentWeekKey
        let isFuture = week.key > currentWeekKey
        let goals = store.weekGoals(for: week.key)
        let doneCount = goals.filter(\.done).count
        let mitFlags = week.dayKeys.map { !store.dayMIT(for: $0).isEmpty }

        return Button {
            store.openWeek(week.key, switchToWeekTab: true)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 8) {
                    Text("W\(week.weekNumber)")
                        .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                        .foregroundColor(isCurrent ? HealthTheme.accent : HealthTheme.ink)
                        .frame(width: 34, alignment: .leading)

                    Text(week.rangeLabel)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(HealthTheme.ink3)

                    if isCurrent {
                        Text("本周")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(HealthTheme.accent)
                            .clipShape(Capsule())
                    }

                    Spacer()

                    if !goals.isEmpty {
                        Text(isFuture ? "预排 \(goals.count)" : "目标 \(doneCount)/\(goals.count)")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundColor(isFuture ? HealthTheme.gold : (doneCount == goals.count ? HealthTheme.olive : HealthTheme.ink2))
                    }

                    // 7-day MIT density dots
                    HStack(spacing: 3) {
                        ForEach(0..<7, id: \.self) { i in
                            Circle()
                                .fill(mitFlags[i] ? HealthTheme.accent : HealthTheme.lineStrong)
                                .frame(width: 5, height: 5)
                        }
                    }
                    .accessibilityHidden(true)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(HealthTheme.ink3.opacity(0.7))
                }

                if !goals.isEmpty {
                    let preview = goals.prefix(3).map { ($0.done ? "✓ " : "· ") + $0.text }.joined(separator: "   ")
                    Text(preview + (goals.count > 3 ? "  +\(goals.count - 3)" : ""))
                        .font(.system(size: 12))
                        .foregroundColor(HealthTheme.ink2)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background(isCurrent ? HealthTheme.accent.opacity(0.055) : HealthTheme.panelSubtle)
            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(isCurrent ? HealthTheme.accent.opacity(0.4) : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func isCurrentMonth(_ month: Int, in half: PlannerHalfYear) -> Bool {
        let cal = PlannerCalendar.gregorian()
        return cal.component(.year, from: store.now) == half.year &&
            cal.component(.month, from: store.now) == month
    }

    // MARK: - 4. Backup Footer

    private var backupFooter: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Button {
                    onExportBackup()
                } label: {
                    HStack(spacing: 6) {
                        if isBackupBusy {
                            ProgressView()
                                .scaleEffect(0.75)
                        } else {
                            Image(systemName: "archivebox")
                        }
                        Text("全量备份导出")
                    }
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(HealthTheme.ink2)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(HealthTheme.panel)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(HealthTheme.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(isBackupBusy)

                Button {
                    onImportBackup()
                } label: {
                    Label("合并导入", systemImage: "square.and.arrow.down")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(HealthTheme.ink2)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(HealthTheme.panel)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(HealthTheme.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(isBackupBusy)
            }

            Text("一键打包规划、健康记录与餐食照片（ZIP），导入自动合并且兼容旧版 JSON")
                .font(.system(size: 11))
                .foregroundColor(HealthTheme.ink3)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }
}
