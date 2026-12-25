import Charts
import SwiftUI

struct HealthView: View {
    @ObservedObject var store: HealthStore
    @ObservedObject var backupCoordinator: AppBackupCoordinator

    // A draft keeps its original day even if the dashboard rolls over while editing.
    private struct EntryDay: Identifiable {
        let id: String
    }

    @State private var mealDay: EntryDay?
    @State private var weightDay: EntryDay?
    @State private var showSettings = false
    @State private var showWeightHistory = false
    @State private var selectedMeal: MealEntry?
    @State private var scrubbedWeight: WeightEntry?

    var body: some View {
        ZStack(alignment: .bottom) {
            HealthTheme.bg.ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 12) {
                    headerBar
                    if let error = store.bannerError {
                        errorBanner(error)
                    }
                    quickActionRow
                    calorieSummaryCard
                    mealsCard
                    weightTrendCard
                    weeklyCalorieCard
                }
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .refreshable {
                await store.syncSteps(requestPermission: false)
            }

            if let toast = store.toastMessage {
                Text(toast)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(HealthTheme.bg)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                    .background(HealthTheme.ink.opacity(0.94))
                    .clipShape(Capsule())
                    .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                    .padding(.bottom, 16)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .task {
            await store.loadIfNeeded()
        }
        .sheet(item: $mealDay) { day in
            MealComposerSheet(store: store, dayKey: day.id, onOpenSettings: {
                mealDay = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    showSettings = true
                }
            })
        }
        .sheet(item: $weightDay) { day in
            WeightEntrySheet(store: store, dayKey: day.id)
                .presentationDetents([.height(300)])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showSettings) {
            HealthSettingsSheet(store: store, backupCoordinator: backupCoordinator)
        }
        .sheet(isPresented: $showWeightHistory) {
            WeightHistorySheet(store: store)
        }
        .sheet(item: $selectedMeal) { meal in
            MealDetailSheet(store: store, mealId: meal.id)
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("健康")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(HealthTheme.ink)
                Text(HealthDate.headerLabel(for: Date()))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(HealthTheme.ink3)
            }

            Spacer()

            HStack(spacing: 4) {
                Button {
                    store.shiftSelectedDay(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(HealthTheme.ink2)
                        .frame(width: 28, height: 28)
                }
                .accessibilityLabel("前一天")

                Button {
                    store.jumpToToday()
                } label: {
                    Text(HealthDate.shortLabel(forDayKey: store.selectedDateKey, todayKey: store.todayKey))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(store.isViewingToday ? HealthTheme.accent : HealthTheme.ink)
                        .frame(minWidth: 52)
                }
                .accessibilityLabel("回到今天")

                Button {
                    store.shiftSelectedDay(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(store.canGoForwardDay ? HealthTheme.ink2 : HealthTheme.ink3.opacity(0.35))
                        .frame(width: 28, height: 28)
                }
                .disabled(!store.canGoForwardDay)
                .accessibilityLabel("后一天")
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background(HealthTheme.panel)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(HealthTheme.line, lineWidth: 1))

            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(HealthTheme.ink2)
                    .frame(width: 34, height: 34)
                    .background(HealthTheme.panel)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(HealthTheme.line, lineWidth: 1))
            }
            .accessibilityLabel("健康设置")
        }
        .padding(.vertical, 2)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Text(message)
                .font(.system(size: 12.5))
                .foregroundColor(HealthTheme.danger)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("关闭") {
                store.bannerError = nil
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(HealthTheme.danger)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(HealthTheme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(HealthTheme.danger.opacity(0.3), lineWidth: 1)
        )
    }

    // MARK: - Only Two User Actions

    private var quickActionRow: some View {
        HStack(spacing: 10) {
            Button {
                mealDay = EntryDay(id: store.selectedDateKey)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 34, height: 34)
                        .background(Color.white.opacity(0.16))
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("记一餐")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                        Text("拍照或描述")
                            .font(.system(size: 11.5))
                            .foregroundColor(.white.opacity(0.8))
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(HealthTheme.accent)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("healthLogMealButton")

            Button {
                weightDay = EntryDay(id: store.selectedDateKey)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "scalemass.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(HealthTheme.accent)
                        .frame(width: 34, height: 34)
                        .background(HealthTheme.accentSoft)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("记体重")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(HealthTheme.ink)
                        if let todayWeight = store.weightEntry(forDayKey: store.selectedDateKey) {
                            Text(String(format: "%.1f kg", todayWeight.weightKg))
                                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                .foregroundColor(HealthTheme.accent)
                        } else {
                            Text("今日未记")
                                .font(.system(size: 11.5))
                                .foregroundColor(HealthTheme.ink3)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(HealthTheme.panel)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(HealthTheme.lineStrong, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("healthLogWeightButton")
        }
    }

    // MARK: - Calorie Summary Card

    private var calorieSummaryCard: some View {
        let summary = store.selectedDaySummary
        let statusColor = summary.isOverBudget
            ? HealthTheme.danger
            : (summary.progress >= 0.85 ? HealthTheme.gold : HealthTheme.accent)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(summary.isOverBudget ? "今日超出热量" : "今日剩余热量")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(HealthTheme.ink2)

                Spacer()

                if store.isSyncingSteps {
                    ProgressView()
                        .scaleEffect(0.7)
                } else {
                    Button {
                        Task { await store.authorizeAndSyncSteps() }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "figure.walk")
                                .font(.system(size: 11, weight: .semibold))
                            Text("\(summary.steps) 步")
                                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        }
                        .foregroundColor(HealthTheme.accent)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(HealthTheme.accentSoft)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("同步健康步数，当前 \(summary.steps) 步")
                }
            }

            HStack(alignment: .lastTextBaseline, spacing: 6) {
                Text("\(abs(summary.remaining))")
                    .font(.system(size: 42, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(statusColor)
                Text("kcal")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(HealthTheme.ink3)

                Spacer()

                if summary.analyzingCount > 0 {
                    Text("识别中 \(summary.analyzingCount)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(HealthTheme.gold)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(HealthTheme.goldSoft)
                        .clipShape(Capsule())
                }
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(HealthTheme.line)
                    Capsule()
                        .fill(statusColor)
                        .frame(width: max(summary.intakeCalories > 0 ? 6 : 0, geo.size.width * summary.progress))
                }
            }
            .frame(height: 6)

            HStack(spacing: 0) {
                calorieMetricCell(
                    label: "每日上限",
                    value: "\(summary.dailyLimit)",
                    accent: HealthTheme.ink,
                    tappable: true
                ) {
                    showSettings = true
                }
                dividerLine
                calorieMetricCell(
                    label: "步数消耗",
                    value: "+\(summary.stepCalories)",
                    accent: HealthTheme.olive,
                    tappable: false
                ) {}
                dividerLine
                calorieMetricCell(
                    label: "已摄入",
                    value: "\(summary.intakeCalories)",
                    accent: summary.isOverBudget ? HealthTheme.danger : HealthTheme.ink,
                    tappable: false
                ) {}
            }
        }
        .healthCard(padding: 16)
    }

    private var dividerLine: some View {
        Rectangle()
            .fill(HealthTheme.line)
            .frame(width: 1, height: 28)
    }

    private func calorieMetricCell(
        label: String,
        value: String,
        accent: Color,
        tappable: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Text(value)
                    .font(.system(size: 16, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundColor(accent)
                Text(label)
                    .font(.system(size: 11))
                    .foregroundColor(HealthTheme.ink3)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .disabled(!tappable)
    }

    // MARK: - Meals Card

    private var mealsCard: some View {
        let meals = store.selectedDayMeals

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(store.isViewingToday ? "今日饮食" : "当日饮食")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(HealthTheme.ink)
                if !meals.isEmpty {
                    Text("\(meals.count) 餐")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(HealthTheme.ink3)
                }
                Spacer()
                if !store.hasAPIKey {
                    Button("配置 AI") {
                        showSettings = true
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(HealthTheme.gold)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(HealthTheme.goldSoft)
                    .clipShape(Capsule())
                }
            }

            if meals.isEmpty {
                VStack(spacing: 6) {
                    Text("还没有记录饮食")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundColor(HealthTheme.ink2)
                    Text("吃饭前拍张照或简单写一句，AI 会自动估算热量")
                        .font(.system(size: 12))
                        .foregroundColor(HealthTheme.ink3)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(meals.enumerated()), id: \.element.id) { index, meal in
                        MealRowView(store: store, meal: meal) {
                            selectedMeal = meal
                        } onRetry: {
                            store.retryMealAnalysis(mealId: meal.id)
                        }
                        if index < meals.count - 1 {
                            Divider()
                                .overlay(HealthTheme.line)
                                .padding(.leading, 58)
                        }
                    }
                }
            }
        }
        .healthCard(padding: 16)
    }

    // MARK: - Weight Trend Card

    private var weightTrendCard: some View {
        let stats = store.weightStats
        let activePoint = scrubbedWeight ?? stats.latest

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("体重趋势")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(HealthTheme.ink)
                    if let point = activePoint {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(String(format: "%.1f", point.weightKg))
                                .font(.system(size: 24, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(HealthTheme.ink)
                            Text("kg")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(HealthTheme.ink3)
                            if scrubbedWeight != nil {
                                Text(HealthDate.shortAxisLabel(forDayKey: point.dateKey))
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundColor(HealthTheme.accent)
                            } else if let delta = stats.deltaKg {
                                Text(deltaString(delta))
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundColor(delta <= 0 ? HealthTheme.olive : HealthTheme.gold)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background((delta <= 0 ? HealthTheme.accentSoft : HealthTheme.goldSoft))
                                    .clipShape(Capsule())
                            }
                        }
                    } else {
                        Text("暂无记录")
                            .font(.system(size: 12.5))
                            .foregroundColor(HealthTheme.ink3)
                    }
                }

                Spacer()

                if !store.data.weights.isEmpty {
                    Button("记录") {
                        showWeightHistory = true
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(HealthTheme.ink2)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(HealthTheme.panelSubtle)
                    .clipShape(Capsule())
                }
            }

            HStack(spacing: 4) {
                ForEach(WeightTimeRange.allCases) { range in
                    Button {
                        scrubbedWeight = nil
                        store.weightRange = range
                    } label: {
                        Text(range.rawValue)
                            .font(.system(size: 11.5, weight: store.weightRange == range ? .semibold : .medium))
                            .foregroundColor(store.weightRange == range ? HealthTheme.ink : HealthTheme.ink3)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(store.weightRange == range ? HealthTheme.panel : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .shadow(color: store.weightRange == range ? .black.opacity(0.05) : .clear, radius: 2, y: 1)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(HealthTheme.panelSubtle)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

            if stats.entries.isEmpty {
                Text("每天记一次体重，这里会自动绘制变化曲线")
                    .font(.system(size: 12))
                    .foregroundColor(HealthTheme.ink3)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
            } else {
                weightChart(entries: stats.entries, minKg: stats.minKg ?? 50, maxKg: stats.maxKg ?? 80)
                    .frame(height: 168)

                if let avg = stats.averageKg, let minV = stats.minKg, let maxV = stats.maxKg {
                    HStack(spacing: 0) {
                        statMini(label: "均值", value: String(format: "%.1f", avg))
                        statMini(label: "最低", value: String(format: "%.1f", minV))
                        statMini(label: "最高", value: String(format: "%.1f", maxV))
                        statMini(label: "次数", value: "\(stats.entries.count)")
                    }
                    .padding(.top, 4)
                }
            }
        }
        .healthCard(padding: 16)
    }

    private func weightChart(entries: [WeightEntry], minKg: Double, maxKg: Double) -> some View {
        let spread = max(maxKg - minKg, 1.0)
        let lower = floor((minKg - spread * 0.25) * 2) / 2
        let upper = ceil((maxKg + spread * 0.25) * 2) / 2

        let points: [(entry: WeightEntry, date: Date)] = entries.compactMap { entry in
            guard let date = HealthDate.date(fromDayKey: entry.dateKey) else { return nil }
            return (entry, date)
        }

        return Chart {
            ForEach(points, id: \.entry.dateKey) { item in
                if points.count >= 2 {
                    AreaMark(
                        x: .value("日期", item.date),
                        yStart: .value("基线", lower),
                        yEnd: .value("体重", item.entry.weightKg)
                    )
                    .interpolationMethod(.catmullRom)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [HealthTheme.accent.opacity(0.18), HealthTheme.accent.opacity(0.01)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                    LineMark(
                        x: .value("日期", item.date),
                        y: .value("体重", item.entry.weightKg)
                    )
                    .interpolationMethod(.catmullRom)
                    .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(HealthTheme.accent)
                }

                PointMark(
                    x: .value("日期", item.date),
                    y: .value("体重", item.entry.weightKg)
                )
                .symbolSize(scrubbedWeight?.dateKey == item.entry.dateKey ? 56 : (points.count <= 14 ? 26 : 14))
                .foregroundStyle(HealthTheme.accent)
            }

            if let active = scrubbedWeight, let activeDate = HealthDate.date(fromDayKey: active.dateKey) {
                RuleMark(x: .value("选中", activeDate))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .foregroundStyle(HealthTheme.ink3.opacity(0.5))
            }
        }
        .chartYScale(domain: lower...upper)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6))
                    .foregroundStyle(HealthTheme.line)
                AxisValueLabel {
                    if let v = value.as(Double.self) {
                        Text(String(format: "%.1f", v))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(HealthTheme.ink3)
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisValueLabel(format: .dateTime.month(.defaultDigits).day(.defaultDigits))
                    .font(.system(size: 10))
                    .foregroundStyle(HealthTheme.ink3)
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle()
                    .fill(.clear)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let origin = geo[proxy.plotAreaFrame].origin
                                let x = value.location.x - origin.x
                                guard let hoveredDate: Date = proxy.value(atX: x) else { return }
                                if let closest = points.min(by: {
                                    abs($0.date.timeIntervalSince(hoveredDate)) < abs($1.date.timeIntervalSince(hoveredDate))
                                }) {
                                    scrubbedWeight = closest.entry
                                }
                            }
                            .onEnded { _ in
                                scrubbedWeight = nil
                            }
                    )
            }
        }
    }

    private func statMini(label: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 13.5, weight: .semibold, design: .monospaced))
                .foregroundColor(HealthTheme.ink)
            Text(label)
                .font(.system(size: 10.5))
                .foregroundColor(HealthTheme.ink3)
        }
        .frame(maxWidth: .infinity)
    }

    private func deltaString(_ delta: Double) -> String {
        if abs(delta) < 0.05 { return "持平" }
        return String(format: "%+.1f kg", delta)
    }

    // MARK: - 7-Day Calorie Trend Card

    private var weeklyCalorieCard: some View {
        let points = store.recentCalorieSeries
        let recorded = points.filter { $0.intake > 0 }
        let avgIntake = recorded.isEmpty ? 0 : recorded.reduce(0) { $0 + $1.intake } / recorded.count
        let withinDays = recorded.filter(\.withinBudget).count
        let limit = store.data.settings.dailyCalorieLimit

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("近 7 日热量")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(HealthTheme.ink)
                Spacer()
                if !recorded.isEmpty {
                    Text("日均 \(avgIntake) kcal · \(withinDays)/\(recorded.count) 达标")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundColor(HealthTheme.ink3)
                }
            }

            Chart {
                RuleMark(y: .value("基础上限", limit))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(HealthTheme.ink3.opacity(0.45))

                ForEach(points) { point in
                    BarMark(
                        x: .value("日期", point.label),
                        y: .value("摄入", point.intake)
                    )
                    .cornerRadius(5)
                    .foregroundStyle(
                        point.intake == 0
                            ? HealthTheme.line
                            : (point.withinBudget ? HealthTheme.accent : HealthTheme.danger.opacity(0.85))
                    )
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6))
                        .foregroundStyle(HealthTheme.line)
                    AxisValueLabel {
                        if let v = value.as(Int.self) {
                            Text("\(v)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(HealthTheme.ink3)
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks { _ in
                    AxisValueLabel()
                        .font(.system(size: 10.5))
                        .foregroundStyle(HealthTheme.ink3)
                }
            }
            .frame(height: 126)
        }
        .healthCard(padding: 16)
    }
}

// MARK: - Meal Row

private struct MealRowView: View {
    @ObservedObject var store: HealthStore
    let meal: MealEntry
    let onTap: () -> Void
    let onRetry: () -> Void

    @State private var thumbnail: UIImage?

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                thumbnailView

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(meal.title)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(HealthTheme.ink)
                            .lineLimit(1)
                        Text(Self.timeFormatter.string(from: meal.createdAt))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(HealthTheme.ink3)
                    }

                    switch meal.status {
                    case .analyzing:
                        HStack(spacing: 6) {
                            ProgressView()
                                .scaleEffect(0.65)
                            Text("AI 正在估算热量…")
                                .font(.system(size: 11.5))
                                .foregroundColor(HealthTheme.ink3)
                        }
                    case .failed:
                        HStack(spacing: 6) {
                            Text(meal.errorMessage ?? "识别失败")
                                .font(.system(size: 11.5))
                                .foregroundColor(HealthTheme.danger)
                                .lineLimit(1)
                            Button("重试", action: onRetry)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(HealthTheme.accent)
                        }
                    case .ready:
                        if !meal.aiNote.isEmpty {
                            Text(meal.aiNote)
                                .font(.system(size: 11.5))
                                .foregroundColor(HealthTheme.ink3)
                                .lineLimit(1)
                        } else if !meal.userDescription.isEmpty {
                            Text(meal.userDescription)
                                .font(.system(size: 11.5))
                                .foregroundColor(HealthTheme.ink3)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer(minLength: 6)

                if meal.status == .ready {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("\(meal.calories)")
                            .font(.system(size: 16, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundColor(HealthTheme.ink)
                        Text("kcal")
                            .font(.system(size: 10))
                            .foregroundColor(HealthTheme.ink3)
                    }
                }
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .task(id: meal.photoFilename) {
            thumbnail = await store.loadPhotoImage(filename: meal.photoFilename)
        }
    }

    private var thumbnailView: some View {
        Group {
            if let thumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    HealthTheme.panelSubtle
                    Image(systemName: meal.photoFilename == nil ? "fork.knife" : "photo")
                        .font(.system(size: 16))
                        .foregroundColor(HealthTheme.ink3)
                }
            }
        }
        .frame(width: 46, height: 46)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(HealthTheme.line, lineWidth: 1)
        )
    }
}
