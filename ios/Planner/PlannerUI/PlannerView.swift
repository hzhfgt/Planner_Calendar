import SwiftUI
import UniformTypeIdentifiers

// MARK: - Shared Sheet Requests

struct DayMITEditRequest: Identifiable, Equatable {
    let dayKey: String
    let weekKey: String
    var id: String { dayKey }
}

struct HabitHistoryRequest: Identifiable, Equatable {
    let dayKey: String
    var id: String { dayKey }
}

struct AssignGoalToDayRequest: Identifiable, Equatable {
    let goalId: String
    let goalText: String
    let weekKey: String
    var id: String { "\(weekKey):\(goalId)" }
}

struct HalfGoalEditRequest: Identifiable, Equatable {
    let goalId: String? // nil = new goal
    let half: PlannerHalfYear
    var id: String { goalId ?? "new-\(half.year)-\(half.half)" }
}

enum TextItemEditTarget: Identifiable, Equatable {
    case weekGoal(id: String, weekKey: String, text: String)
    case weekTodo(id: String, text: String)
    case longTodo(id: String, text: String)

    var id: String {
        switch self {
        case .weekGoal(let id, let weekKey, _): return "wg-\(weekKey)-\(id)"
        case .weekTodo(let id, _): return "wt-\(id)"
        case .longTodo(let id, _): return "lt-\(id)"
        }
    }

    var title: String {
        switch self {
        case .weekGoal: return "编辑周目标"
        case .weekTodo: return "编辑本周待办"
        case .longTodo: return "编辑长期事项"
        }
    }

    var initialText: String {
        switch self {
        case .weekGoal(_, _, let text), .weekTodo(_, let text), .longTodo(_, let text):
            return text
        }
    }
}

enum ReorderListTarget: Identifiable, Equatable {
    case weekGoals(weekKey: String)
    case currentWeekTodos
    case longTodos

    var id: String {
        switch self {
        case .weekGoals(let key): return "reorder-wg-\(key)"
        case .currentWeekTodos: return "reorder-wt"
        case .longTodos: return "reorder-lt"
        }
    }

    var title: String {
        switch self {
        case .weekGoals: return "调整周目标顺序"
        case .currentWeekTodos: return "调整本周待办顺序"
        case .longTodos: return "调整长期清单顺序"
        }
    }
}

// MARK: - Root Planner Home View

struct PlannerHomeView: View {
    @ObservedObject var store: PlannerStore
    @ObservedObject var backupCoordinator: AppBackupCoordinator
    @Namespace private var segmentNamespace

    @State private var mitEditRequest: DayMITEditRequest?
    @State private var assignGoalRequest: AssignGoalToDayRequest?
    @State private var halfGoalEditRequest: HalfGoalEditRequest?
    @State private var textEditTarget: TextItemEditTarget?
    @State private var reorderTarget: ReorderListTarget?
    @State private var showHabitsManager = false
    @State private var habitHistoryRequest: HabitHistoryRequest?
    @State private var showPreviousWeekTodos = false

    @State private var exportDocument: BackupArchiveDocument?
    @State private var exportFilename: String = "shiguang-backup"
    @State private var exportedPhotoCount: Int = 0
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var pendingMergePlan: AppBackupMergePlan?
    @State private var showImportConfirm = false

    var body: some View {
        ZStack(alignment: .bottom) {
            HealthTheme.bg.ignoresSafeArea()

            VStack(spacing: 0) {
                topHeader
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                    .padding(.bottom, 10)
                    .background(HealthTheme.bg)

                if let error = store.bannerError {
                    errorBanner(error)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 8)
                }

                Group {
                    switch store.activeSegment {
                    case .today:
                        TodayPlannerView(
                            store: store,
                            onEditTodayMIT: {
                                mitEditRequest = DayMITEditRequest(dayKey: store.todayKey, weekKey: store.currentWeekKey)
                            },
                            onEditWeekGoal: { goal, weekKey in
                                textEditTarget = .weekGoal(id: goal.id, weekKey: weekKey, text: goal.text)
                            },
                            onManageHabits: {
                                showHabitsManager = true
                            },
                            onOpenHabitHistory: { dayKey in
                                habitHistoryRequest = HabitHistoryRequest(dayKey: dayKey)
                            },
                            onOpenPreviousWeekTodos: {
                                showPreviousWeekTodos = true
                            },
                            onEditTodo: { target in
                                textEditTarget = target
                            },
                            onReorderTodos: { target in
                                reorderTarget = target
                            }
                        )
                    case .week:
                        WeekPlannerView(
                            store: store,
                            onEditDayMIT: { dayKey, weekKey in
                                mitEditRequest = DayMITEditRequest(dayKey: dayKey, weekKey: weekKey)
                            },
                            onOpenHabitHistory: { dayKey in
                                habitHistoryRequest = HabitHistoryRequest(dayKey: dayKey)
                            },
                            onAssignGoalToDay: { goal, weekKey in
                                assignGoalRequest = AssignGoalToDayRequest(goalId: goal.id, goalText: goal.text, weekKey: weekKey)
                            },
                            onEditWeekGoal: { goal, weekKey in
                                textEditTarget = .weekGoal(id: goal.id, weekKey: weekKey, text: goal.text)
                            },
                            onReorderWeekGoals: { weekKey in
                                reorderTarget = .weekGoals(weekKey: weekKey)
                            }
                        )
                    case .half:
                        HalfYearPlannerView(
                            store: store,
                            isBackupBusy: backupCoordinator.isBusy,
                            onAddHalfGoal: { half in
                                halfGoalEditRequest = HalfGoalEditRequest(goalId: nil, half: half)
                            },
                            onEditHalfGoal: { goal in
                                halfGoalEditRequest = HalfGoalEditRequest(
                                    goalId: goal.id,
                                    half: PlannerHalfYear(year: goal.hy, half: goal.hh)
                                )
                            },
                            onExportBackup: startExport,
                            onImportBackup: { showImporter = true }
                        )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            Task { await store.handleForegroundRefresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            Task { await store.handleForegroundRefresh() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            store.handleBackgroundSync()
        }
        .sheet(item: $mitEditRequest) { request in
            DayMITEditorSheet(store: store, dayKey: request.dayKey, weekKey: request.weekKey)
        }
        .sheet(item: $assignGoalRequest) { request in
            AssignToDaySheet(store: store, goalText: request.goalText, weekKey: request.weekKey)
        }
        .sheet(item: $halfGoalEditRequest) { request in
            HalfGoalEditorSheet(store: store, goalId: request.goalId, half: request.half)
        }
        .sheet(item: $textEditTarget) { target in
            EditTextItemSheet(store: store, target: target)
        }
        .sheet(item: $reorderTarget) { target in
            ReorderItemsSheet(store: store, target: target)
        }
        .sheet(isPresented: $showHabitsManager) {
            RecurringHabitsSheet(store: store)
        }
        .sheet(item: $habitHistoryRequest) { request in
            HabitHistorySheet(store: store, initialDayKey: request.dayKey)
        }
        .sheet(isPresented: $showPreviousWeekTodos) {
            PreviousWeekTodosSheet(store: store)
        }
        .fileExporter(
            isPresented: $showExporter,
            document: exportDocument,
            contentType: .zip,
            defaultFilename: exportFilename
        ) { result in
            if case .failure(let error) = result {
                store.bannerError = "导出失败：\(error.localizedDescription)"
            } else {
                let photoSuffix = exportedPhotoCount > 0 ? "（含 \(exportedPhotoCount) 张照片）" : ""
                store.showToast("全量备份已导出\(photoSuffix)")
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.zip, .json],
            allowsMultipleSelection: false
        ) { result in
            handleImportSelection(result)
        }
        .alert("确认合并导入备份？", isPresented: $showImportConfirm) {
            Button("取消", role: .cancel) {
                pendingMergePlan = nil
            }
            Button("确认合并") {
                if let plan = pendingMergePlan {
                    pendingMergePlan = nil
                    Task {
                        do {
                            try await backupCoordinator.commitMerge(plan)
                            store.showToast(plan.completionToast)
                        } catch {
                            store.bannerError = "合并导入失败：\(error.localizedDescription)"
                        }
                    }
                }
            }
        } message: {
            Text(pendingMergePlan?.previewDescription ?? "合并导入仅补充新增与更新记录，不会删除本地已有数据。")
        }
    }

    // MARK: - Top Header + 3-Segment Switcher

    private var topHeader: some View {
        VStack(spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("规划")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(HealthTheme.ink)
                    Text(headerSubtitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(HealthTheme.ink3)
                        .monospacedDigit()
                }

                Spacer()

                let pos = store.currentHalfWeekPosition
                HStack(spacing: 5) {
                    Text("W\(PlannerCalendar.isoWeekNumber(of: store.now))")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundColor(HealthTheme.accent)
                    Text("·")
                        .foregroundColor(HealthTheme.ink3)
                    Text("半年剩 \(pos.remaining) 周")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(HealthTheme.ink2)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(HealthTheme.panel)
                .clipShape(Capsule())
                .overlay(Capsule().stroke(HealthTheme.line, lineWidth: 1))
                .onTapGesture {
                    store.activeSegment = .half
                }
            }

            // 3-Segment Control: 今日 | 周规划 | 半年
            HStack(spacing: 0) {
                ForEach(PlannerSegment.allCases) { segment in
                    let selected = store.activeSegment == segment
                    Button {
                        guard store.activeSegment != segment else { return }
                        store.activeSegment = segment
                    } label: {
                        Text(segment.rawValue)
                            .font(.system(size: 13.5, weight: selected ? .semibold : .medium))
                            .foregroundColor(selected ? HealthTheme.ink : HealthTheme.ink2)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background {
                                if selected {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(HealthTheme.panel)
                                        .shadow(color: .black.opacity(0.06), radius: 3, y: 1)
                                        .matchedGeometryEffect(id: "plannerSegment", in: segmentNamespace)
                                        .padding(3)
                                        .allowsHitTesting(false)
                                }
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .background(HealthTheme.line)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .animation(.easeOut(duration: 0.16), value: store.activeSegment)
        }
    }

    private var headerSubtitle: String {
        PlannerCalendar.headerDateLabel(for: store.now)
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

    // MARK: - Backup Helpers

    private func startExport() {
        guard !backupCoordinator.isBusy else { return }
        Task {
            do {
                let prepared = try await backupCoordinator.prepareFullExport()
                exportDocument = prepared.document
                exportFilename = prepared.defaultFilename
                exportedPhotoCount = prepared.photoCount
                showExporter = true
            } catch {
                store.bannerError = "打包全量备份失败：\(error.localizedDescription)"
            }
        }
    }

    private func handleImportSelection(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            store.bannerError = "未能读取文件：\(error.localizedDescription)"
        case .success(let urls):
            guard let url = urls.first else { return }
            Task {
                do {
                    let plan = try await backupCoordinator.prepareMergeImport(from: url)
                    pendingMergePlan = plan
                    showImportConfirm = true
                } catch {
                    store.bannerError = error.localizedDescription
                }
            }
        }
    }
}

// MARK: - Reusable Check Button & Time Progress Bar

struct PlannerCheckCircle: View {
    let done: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .strokeBorder(done ? HealthTheme.accent : HealthTheme.ink3.opacity(0.55), lineWidth: 1.6)
                    .background(Circle().fill(done ? HealthTheme.accent : Color.clear))
                    .frame(width: 20, height: 20)
                if done {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(.white)
                }
            }
            .frame(width: 30, height: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(done ? "已完成" : "未完成")
    }
}

struct PlannerProgressBar: View {
    let label: String
    let percent: Int
    let fraction: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(label)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(HealthTheme.ink3)
                Spacer()
                Text("\(percent)%")
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundColor(HealthTheme.ink2)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(HealthTheme.line)
                    Capsule()
                        .fill(HealthTheme.accent)
                        .frame(width: max(0, geo.size.width * CGFloat(fraction)))
                }
            }
            .frame(height: 4)
        }
    }
}
