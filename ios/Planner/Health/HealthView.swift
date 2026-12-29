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
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var calorieSize: CGFloat = 45

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    headerBar
                    if let error = store.bannerError { errorBanner(error) }
                    calorieSummary
                    quickActionRow
                    mealsList.padding(.top, 25).padding(.bottom, 12)
                    SectionRule()
                    Button { weightDay = EntryDay(id: store.selectedDateKey) } label: {
                        let weight = store.weightEntry(forDayKey: store.selectedDateKey)
                        healthLink("体重", "scalemass", weight.map { String(format: "%.1f kg", $0.weightKg) } ?? "未记录")
                    }
                    SectionRule()
                    NavigationLink {
                        ScrollView {
                            VStack(spacing: 16) {
                                weightTrendCard
                                SectionRule()
                                weeklyCalorieCard
                            }.padding(AppTheme.inset)
                        }
                        .navigationTitle("健康趋势").navigationBarTitleDisplayMode(.inline)
                    } label: { healthLink("健康趋势", "chart.xyaxis.line", "体重 · 热量") }
                    .accessibilityIdentifier("健康趋势")
                }
                .padding(.horizontal, AppTheme.inset)
                .padding(.top, 3).padding(.bottom, 26)
            }
            .refreshable { await store.syncSteps(requestPermission: false) }
            .navigationTitle("健康")
            .toolbar(.hidden, for: .navigationBar)
        }
        .overlay(alignment: .bottom) {
            if let toast = store.toastMessage {
                Text(toast).font(.subheadline).foregroundStyle(.white)
                    .padding(12).background(AppTheme.accent, in: Capsule()).padding(.bottom)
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
        let title = Text("健康").font(.title3.bold()).foregroundStyle(AppTheme.ink)
        let date = Text(HealthDate.headerLabel(for: HealthDate.date(fromDayKey: store.selectedDateKey) ?? Date()))
            .font(.footnote).foregroundStyle(AppTheme.ink2)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    title
                    date
                }.fixedSize()
                Spacer(minLength: 0)
                dayControls.fixedSize()
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    title
                    Spacer()
                    date
                }
                dayControls.frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    private var dayControls: some View {
        HStack(spacing: 0) {
            Button { store.shiftSelectedDay(by: -1) } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 44)
            }
            .accessibilityLabel("前一天")

            Button { store.jumpToToday() } label: {
                Text(HealthDate.shortLabel(forDayKey: store.selectedDateKey, todayKey: store.todayKey))
                    .font(.subheadline.weight(.semibold))
                    .frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityLabel("回到今天")

            Button { store.shiftSelectedDay(by: 1) } label: {
                Image(systemName: "chevron.right").frame(width: 44, height: 44)
            }
            .disabled(!store.canGoForwardDay)
            .accessibilityLabel("后一天")

            Button { showSettings = true } label: {
                Image(systemName: "gearshape").font(.body.weight(.medium)).frame(width: 44, height: 44)
            }
            .padding(.trailing, -10)
            .accessibilityLabel("健康设置")
        }
        .font(.footnote.weight(.semibold))
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Text(message)
                .font(.system(size: 12.5))
                .foregroundColor(AppTheme.danger)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("关闭") {
                store.bannerError = nil
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(AppTheme.danger)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(AppTheme.panel)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(AppTheme.danger.opacity(0.3), lineWidth: 1)
        )
    }

    private func healthLink(_ title: String, _ icon: String, _ value: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.body).frame(width: 22).foregroundStyle(AppTheme.moss)
            Text(title).font(.callout.weight(.medium)).foregroundStyle(AppTheme.ink)
            Spacer(minLength: 0)
            Text(value).font(.subheadline).foregroundStyle(AppTheme.ink2)
            Image(systemName: "chevron.right").font(.caption.weight(.medium)).foregroundStyle(AppTheme.ink3)
        }
        .frame(minHeight: 56).contentShape(Rectangle())
    }

    private var quickActionRow: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            Button { mealDay = EntryDay(id: store.selectedDateKey) } label: {
                Label("记一餐", systemImage: "fork.knife")
                    .foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 48)
                    .background(AppTheme.accent, in: RoundedRectangle(cornerRadius: 8))
            }.accessibilityIdentifier("healthLogMealButton")
            Button { weightDay = EntryDay(id: store.selectedDateKey) } label: {
                Label("记体重", systemImage: "scalemass")
                    .foregroundStyle(AppTheme.accent).frame(maxWidth: .infinity, minHeight: 48)
                    .background(AppTheme.accentSoft, in: RoundedRectangle(cornerRadius: 8))
            }.accessibilityIdentifier("healthLogWeightButton")
        }.font(.callout.weight(.semibold)).buttonStyle(.plain)
    }

    // MARK: - Calorie summary

    private var calorieSummary: some View {
        let summary = store.selectedDaySummary
        let statusColor = summary.isOverBudget
            ? AppTheme.danger
            : (summary.progress >= 0.85 ? AppTheme.gold : AppTheme.accent)

        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(summary.isOverBudget ? "超出热量" : "剩余热量")
                    .font(.subheadline.weight(.medium)).foregroundStyle(AppTheme.ink2)
                Spacer()
                if store.isSyncingSteps {
                    ProgressView().controlSize(.small)
                } else {
                    Button {
                        Task { await store.authorizeAndSyncSteps() }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "figure.walk")
                            Text("\(summary.steps) 步").monospacedDigit()
                        }
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(AppTheme.accent)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(AppTheme.accent.opacity(0.065), in: Capsule())
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("同步健康步数，当前 \(summary.steps) 步")
                }
            }
            .frame(minHeight: 44)

            HStack(alignment: .lastTextBaseline, spacing: 6) {
                Text("\(abs(summary.remaining))")
                    .font(.system(size: calorieSize, weight: .semibold, design: .rounded))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                    .foregroundStyle(statusColor)
                Text("kcal")
                    .font(.subheadline.weight(.medium)).foregroundStyle(AppTheme.ink2)
                    .fixedSize()
                Spacer(minLength: 0)
                if summary.analyzingCount > 0 {
                    Text("识别中 \(summary.analyzingCount)")
                        .font(.caption.weight(.medium)).foregroundStyle(AppTheme.gold)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(AppTheme.goldSoft, in: Capsule())
                }
            }

            GeometryReader { geo in
                let width = max(summary.intakeCalories > 0 ? 6 : 0, geo.size.width * summary.progress)
                Capsule().fill(AppTheme.line)
                    .overlay(alignment: .leading) { Capsule().fill(statusColor).frame(width: width) }
            }
            .frame(height: 5)
            .padding(.top, 11).padding(.bottom, 17)

            let metrics = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 10))
                : AnyLayout(HStackLayout(spacing: 0))
            metrics {
                Button { showSettings = true } label: {
                    calorieMetric("每日上限", summary.dailyLimit.formatted())
                }.buttonStyle(.plain)
                metricSeparator
                calorieMetric("步数消耗", "+\(summary.stepCalories.formatted())", color: AppTheme.olive)
                metricSeparator
                calorieMetric("已摄入", summary.intakeCalories.formatted(), color: summary.isOverBudget ? AppTheme.danger : AppTheme.ink)
            }
        }
        .padding(.top, 8).padding(.bottom, 22)
    }

    @ViewBuilder private var metricSeparator: some View {
        if typeSize.isAccessibilitySize {
            SectionRule()
        } else {
            AppTheme.line.frame(width: 1, height: 28)
        }
    }

    private func calorieMetric(_ label: String, _ value: String, color: Color = AppTheme.ink) -> some View {
        let number = Text(value)
            .font(.system(.headline, design: .rounded)).monospacedDigit()
            .foregroundStyle(color)
        let caption = Text(label).font(.footnote).foregroundStyle(AppTheme.ink2)
        return Group {
            if typeSize.isAccessibilitySize {
                HStack {
                    caption
                    Spacer()
                    number
                }
            } else {
                VStack(spacing: 4) {
                    number
                    caption
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    // MARK: - Meals

    private var mealsList: some View {
        let meals = store.selectedDayMeals
        return VStack(alignment: .leading, spacing: 0) {
            SectionHeading(title: store.isViewingToday ? "今日饮食" : "当日饮食",
                           detail: meals.isEmpty ? nil : "\(meals.count) 餐")
                .padding(.bottom, 4)
            if meals.isEmpty {
                Text("还没有记录饮食")
                    .font(.subheadline).foregroundStyle(AppTheme.ink2)
                    .frame(maxWidth: .infinity).padding(.vertical, 18)
            } else {
                ForEach(meals) { meal in
                    MealRowView(store: store, meal: meal) {
                        selectedMeal = meal
                    } onRetry: {
                        store.retryMealAnalysis(mealId: meal.id)
                    }
                    if meal.id != meals.last?.id {
                        SectionRule().padding(.leading, 56)
                    }
                }
            }
        }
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
                        .foregroundColor(AppTheme.ink)
                    if let point = activePoint {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(String(format: "%.1f", point.weightKg))
                                .font(.system(size: 24, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AppTheme.ink)
                            Text("kg")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(AppTheme.ink3)
                            if scrubbedWeight != nil {
                                Text(HealthDate.shortAxisLabel(forDayKey: point.dateKey))
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundColor(AppTheme.accent)
                            } else if let delta = stats.deltaKg {
                                Text(deltaString(delta))
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundColor(delta <= 0 ? AppTheme.olive : AppTheme.gold)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background((delta <= 0 ? AppTheme.accentSoft : AppTheme.goldSoft))
                                    .clipShape(Capsule())
                            }
                        }
                    } else {
                        Text("暂无记录")
                            .font(.system(size: 12.5))
                            .foregroundColor(AppTheme.ink3)
                    }
                }

                Spacer()

                if !store.data.weights.isEmpty {
                    Button("体重历史") {
                        showWeightHistory = true
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(AppTheme.ink2)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(AppTheme.panelSubtle)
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
                            .foregroundColor(store.weightRange == range ? AppTheme.ink : AppTheme.ink3)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(store.weightRange == range ? AppTheme.panel : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .shadow(color: store.weightRange == range ? .black.opacity(0.05) : .clear, radius: 2, y: 1)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2)
            .background(AppTheme.panelSubtle)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

            if stats.entries.isEmpty {
                Text("每天记一次体重，这里会自动绘制变化曲线")
                    .font(.system(size: 12))
                    .foregroundColor(AppTheme.ink3)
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
                            colors: [AppTheme.accent.opacity(0.18), AppTheme.accent.opacity(0.01)],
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
                    .foregroundStyle(AppTheme.accent)
                }

                PointMark(
                    x: .value("日期", item.date),
                    y: .value("体重", item.entry.weightKg)
                )
                .symbolSize(scrubbedWeight?.dateKey == item.entry.dateKey ? 56 : (points.count <= 14 ? 26 : 14))
                .foregroundStyle(AppTheme.accent)
            }

            if let active = scrubbedWeight, let activeDate = HealthDate.date(fromDayKey: active.dateKey) {
                RuleMark(x: .value("选中", activeDate))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .foregroundStyle(AppTheme.ink3.opacity(0.5))
            }
        }
        .chartYScale(domain: lower...upper)
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6))
                    .foregroundStyle(AppTheme.line)
                AxisValueLabel {
                    if let v = value.as(Double.self) {
                        Text(String(format: "%.1f", v))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(AppTheme.ink3)
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisValueLabel(format: .dateTime.month(.defaultDigits).day(.defaultDigits))
                    .font(.system(size: 10))
                    .foregroundStyle(AppTheme.ink3)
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
                .foregroundColor(AppTheme.ink)
            Text(label)
                .font(.system(size: 10.5))
                .foregroundColor(AppTheme.ink3)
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
                    .foregroundColor(AppTheme.ink)
                Spacer()
                if !recorded.isEmpty {
                    Text("日均 \(avgIntake) kcal · \(withinDays)/\(recorded.count) 达标")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundColor(AppTheme.ink3)
                }
            }

            Chart {
                RuleMark(y: .value("基础上限", limit))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(AppTheme.ink3.opacity(0.45))

                ForEach(points) { point in
                    BarMark(
                        x: .value("日期", point.label),
                        y: .value("摄入", point.intake)
                    )
                    .cornerRadius(5)
                    .foregroundStyle(
                        point.intake == 0
                            ? AppTheme.line
                            : (point.withinBudget ? AppTheme.accent : AppTheme.danger.opacity(0.85))
                    )
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6))
                        .foregroundStyle(AppTheme.line)
                    AxisValueLabel {
                        if let v = value.as(Int.self) {
                            Text("\(v)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(AppTheme.ink3)
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks { _ in
                    AxisValueLabel()
                        .font(.system(size: 10.5))
                        .foregroundStyle(AppTheme.ink3)
                }
            }
            .frame(height: 126)
        }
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

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onTap) {
                HStack(spacing: 12) {
                    thumbnailView
                    VStack(alignment: .leading, spacing: 5) {
                        titleLine
                        detailLine
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            if meal.status == .failed {
                Button(action: onRetry) {
                    Text("重试").font(.footnote.weight(.semibold)).foregroundStyle(AppTheme.accent)
                        .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
            }
        }
        .buttonStyle(.plain)
        .task(id: meal.photoFilename) {
            thumbnail = await store.loadPhotoImage(filename: meal.photoFilename)
        }
    }

    private var titleLine: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 4))
        return layout {
            Text(meal.title).font(.callout.weight(.medium)).foregroundStyle(AppTheme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            if meal.status == .ready {
                HStack(alignment: .lastTextBaseline, spacing: 4) {
                    Text("\(meal.calories)")
                        .font(.system(.headline, design: .rounded)).monospacedDigit()
                        .foregroundStyle(AppTheme.ink)
                    Text("kcal").font(.caption).foregroundStyle(AppTheme.ink2)
                }.layoutPriority(1)
            }
        }
    }

    private var detailLine: some View {
        let layout = typeSize >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Text((meal.slot.map { $0 + " " } ?? "") + Self.timeFormatter.string(from: meal.createdAt))
                .monospacedDigit().layoutPriority(1)
            switch meal.status {
            case .analyzing:
                ProgressView().controlSize(.small)
                Text(store.activeFallbacks[meal.id] == nil ? "AI 正在估算热量…" : "备用模型正在估算热量…")
            case .failed:
                Text(meal.errorMessage ?? "识别失败").foregroundStyle(AppTheme.danger).lineLimit(2)
            case .ready:
                let note = meal.aiNote.isEmpty ? meal.userDescription : meal.aiNote
                if !note.isEmpty {
                    Text(note).lineLimit(typeSize >= .xxLarge ? 2 : 1)
                }
            }
        }
        .font(.footnote).foregroundStyle(AppTheme.ink2)
    }

    private var placeholder: (symbol: String, color: Color) {
        if meal.photoFilename != nil { return ("photo", AppTheme.muted) }
        switch meal.slot {
        case "早餐": return ("sunrise.fill", AppTheme.amber)
        case "午餐": return ("sun.max.fill", AppTheme.moss)
        case "晚餐": return ("moon.stars.fill", AppTheme.accent)
        default: return ("fork.knife", AppTheme.moss)
        }
    }

    private var thumbnailView: some View {
        Group {
            if let thumbnail {
                Image(uiImage: thumbnail).resizable().scaledToFill()
            } else {
                let icon = placeholder
                ZStack {
                    icon.color.opacity(0.09)
                    Image(systemName: icon.symbol).font(.title3).foregroundStyle(icon.color)
                }
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityHidden(true)
    }
}
