import SwiftUI
import UniformTypeIdentifiers

enum PlannerRoute: Hashable {
    case week(String?)
    case panorama, half, habits, pastHabits, history, backup
    case todos(TodoList)
}

struct PlannerHomeView: View {
    @ObservedObject var store: PlannerStore
    @ObservedObject var backupCoordinator: AppBackupCoordinator
    @State private var path: [PlannerRoute] = []
    @State private var showMore = false
    @State private var pending: PlannerRoute?
    @State private var pastHabits = false

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if store.hasLoadedFromDisk {
                    TodayPlannerView(store: store, more: { showMore = true }, open: open)
                } else if let message = store.bannerError {
                    VStack(spacing: 16) {
                        Text(message)
                        Button("重新读取") { Task { await store.loadIfNeeded() } }
                    }.padding()
                } else {
                    ProgressView()
                }
            }
            .navigationTitle("首页")
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: PlannerRoute.self) { route in
                switch route {
                case .week(let key): WeekPlannerView(store: store, weekKey: key)
                case .panorama: WeekPanorama(store: store)
                case .half: HalfYearPlannerView(store: store)
                case .habits: HabitManager(store: store)
                case .pastHabits: HabitHistorySheet(store: store, initialDayKey: store.yesterdayKey)
                case .todos(let list): TodoListView(store: store, list: list)
                case .history: TodoHistoryView(store: store)
                case .backup: BackupView(backupCoordinator: backupCoordinator)
                }
            }
        }
        .disabled(backupCoordinator.isBusy)
        .safeAreaInset(edge: .top, spacing: 0) {
            if store.hasLoadedFromDisk, let error = store.bannerError {
                HStack {
                    Text(error).font(.footnote).foregroundStyle(AppTheme.danger)
                    Button("重试") { Task { await store.retrySave() } }
                }
                .padding(10).background(.background)
            }
        }
        .overlay(alignment: .bottom) {
            if let message = store.toastMessage {
                HStack(spacing: 16) {
                    Text(message)
                    if store.undoCompletionID != nil {
                        Button("撤销") { store.undoCompletion() }.bold().tint(.white)
                    }
                }
                .font(.subheadline).foregroundStyle(.white)
                .padding(.horizontal, 18).padding(.vertical, 12)
                .background(AppTheme.accent, in: Capsule())
                .allowsHitTesting(store.undoCompletionID != nil)
                .padding(.bottom, 74)
                .transition(.opacity)
            }
        }
        .sheet(isPresented: $showMore, onDismiss: {
            if let pending { open(pending) }
            pending = nil
        }) {
            PlannerMenu(store: store) { route in
                pending = route
                showMore = false
            }
        }
        .sheet(isPresented: $pastHabits) {
            HabitHistorySheet(store: store, initialDayKey: store.yesterdayKey)
        }
        .onChange(of: store.weekTodoScrollTrigger) { _ in handleWidget() }
        .task {
            await store.loadIfNeeded()
            handleWidget()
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
    }

    private func open(_ route: PlannerRoute) {
        if route == .pastHabits { pastHabits = true } else { path.append(route) }
    }

    private func handleWidget() {
        guard store.weekTodoScrollTrigger != nil, store.hasLoadedFromDisk else { return }
        pending = nil
        showMore = false
        pastHabits = false
        path = [.todos(.recent)]
        store.weekTodoScrollTrigger = nil
    }
}

private struct PlannerMenu: View {
    @ObservedObject var store: PlannerStore
    let open: (PlannerRoute) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("计划与回顾") {
                    row("周规划", "square.and.pencil", .week(nil), "第 \(store.currentWeekInfo.weekNumber) 周")
                    row("周全景与复盘", "calendar", .panorama)
                    row("半年目标", "mountain.2", .half)
                }
                Section("清单与例行") {
                    row("长期待办", "bookmark", .todos(.long), "\(store.longTodos.count) 项")
                    row("待办历史", "archivebox", .history, "已淡出 · 已完成")
                    row("管理例行", "repeat", .habits)
                    row("往日例行", "clock.arrow.circlepath", .pastHabits)
                }
                Section("数据") {
                    row("数据备份与恢复", "externaldrive", .backup)
                }
            }
            .listStyle(.plain)
            .navigationTitle("更多").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func row(_ title: String, _ symbol: String, _ route: PlannerRoute, _ detail: String = "") -> some View {
        Button { open(route) } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol).foregroundStyle(AppTheme.accent).frame(width: 22)
                Text(title)
                Spacer()
                Text(detail).font(.caption).foregroundStyle(.secondary)
                Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.secondary)
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).plannerRow().accessibilityIdentifier(title)
    }
}

struct BackupView: View {
    @ObservedObject var backupCoordinator: AppBackupCoordinator
    @State private var notice: String?
    @State private var previewExport = false
    @State private var exportDocument: BackupArchiveDocument?
    @State private var exportFilename: String = "shiguang-backup"
    @State private var exportedPhotoCount: Int = 0
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var pendingMergePlan: AppBackupMergePlan?
    @State private var showImportConfirm = false

    var body: some View {
        List {
            Section {
                Button(action: startExport) { Label("导出完整备份", systemImage: "square.and.arrow.up") }
                Button { showImporter = true } label: { Label("合并导入备份", systemImage: "square.and.arrow.down") }
            } footer: {
                Text("备份包含规划、健康记录和餐食照片，不含 API 密钥。可合并导入 ZIP 或旧版 JSON。")
            }
            if backupCoordinator.isBusy { ProgressView() }
            if let notice { Text(notice).font(.subheadline) }
        }
        .disabled(backupCoordinator.isBusy)
        .navigationTitle("数据备份与恢复").navigationBarTitleDisplayMode(.inline)
        .alert("导出完整备份", isPresented: $previewExport) {
            Button("取消", role: .cancel) { exportDocument = nil }
            Button("导出") { showExporter = true }
        } message: {
            Text("全部规划、健康记录和 \(exportedPhotoCount) 张餐食照片。")
        }
        .fileExporter(
            isPresented: $showExporter,
            document: exportDocument,
            contentType: .zip,
            defaultFilename: exportFilename
        ) { result in
            if case .failure(let error) = result {
                notice = "导出失败：\(error.localizedDescription)"
            } else {
                let photoSuffix = exportedPhotoCount > 0 ? "（含 \(exportedPhotoCount) 张照片）" : ""
                notice = "全量备份已导出\(photoSuffix)"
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
                            notice = plan.completionToast
                        } catch {
                            notice = "合并导入失败：\(error.localizedDescription)"
                        }
                    }
                }
            }
        } message: {
            Text(pendingMergePlan?.previewDescription ?? "合并导入仅补充新增与更新记录，不会删除本地已有数据。")
        }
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
                previewExport = true
            } catch {
                notice = "打包全量备份失败：\(error.localizedDescription)"
            }
        }
    }

    private func handleImportSelection(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            notice = "未能读取文件：\(error.localizedDescription)"
        case .success(let urls):
            guard let url = urls.first else { return }
            Task {
                do {
                    let plan = try await backupCoordinator.prepareMergeImport(from: url)
                    pendingMergePlan = plan
                    showImportConfirm = true
                } catch {
                    notice = error.localizedDescription
                }
            }
        }
    }
}

struct PlannerCheckCircle: View {
    let done: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .strokeBorder(done ? AppTheme.moss : AppTheme.ink3.opacity(0.78), lineWidth: 1.35)
                    .background(Circle().fill(done ? AppTheme.moss : Color.clear))
                    .frame(width: 20, height: 20)
                if done {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(.white)
                }
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(done ? "已完成" : "未完成")
    }
}

extension View {
    func plannerRow(inset: CGFloat = AppTheme.inset) -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: inset, bottom: 0, trailing: inset))
            .listRowSeparator(.hidden)
    }

    func plannerList() -> some View {
        listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 0)
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
    }
}

struct PlannerTaskRow: View {
    // Center the 20 pt check on the same axis as the goal bullets.
    static let inset = AppTheme.inset - 12
    let item: PlannerData.TaskItem
    var muted = false
    let check: (() -> Void)?
    let edit: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if let check {
                PlannerCheckCircle(done: item.done, action: check)
                    .accessibilityHint(item.text)
            }
            Button(action: edit) {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    if check == nil {
                        Text("•").bold().fixedSize()
                            .foregroundStyle(item.done ? AppTheme.ink3 : AppTheme.moss)
                            .frame(width: 44)
                            .accessibilityHidden(true)
                    }
                    Text(item.text)
                        .foregroundStyle(item.done || muted ? AppTheme.muted : AppTheme.ink)
                        .strikethrough(item.done && check == nil, color: AppTheme.ink3)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.callout)
                .padding(.vertical, 8)
                .padding(.trailing, 12)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(check == nil ? (item.done ? "已完成" : "未完成") : "")
        }
    }
}

struct PlanHeading: View {
    let title: String
    var detail: String? = nil
    var elapsed: ElapsedTime? = nil

    var body: some View {
        let heading = SectionHeading(title: title, detail: detail)
        if let elapsed {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    heading.fixedSize()
                    Spacer(minLength: 0)
                    elapsed.fixedSize()
                }
                VStack(alignment: .leading, spacing: 6) {
                    heading
                    elapsed
                }
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            heading.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

extension Array where Element == PlannerData.TaskItem {
    var completionLabel: String? {
        isEmpty ? nil : "\(filter(\.done).count)/\(count)"
    }
}

struct ElapsedTime: View {
    let time: (fraction: Double, percent: Int)
    var period = "本周"
    var segments = 7

    var body: some View {
        HStack(spacing: 9) {
            HStack(spacing: 3) {
                ForEach(0..<segments, id: \.self) { index in
                    let fill = min(1, max(0, time.fraction * Double(segments) - Double(index)))
                    Capsule().fill(AppTheme.amber.opacity(0.22))
                        .frame(width: 7, height: 4)
                        .overlay(alignment: .leading) {
                            Capsule().fill(AppTheme.amber).frame(width: 7 * fill)
                        }
                }
            }
            .accessibilityHidden(true)
            Text("\(period)已过 \(time.percent)%")
                .font(.caption).monospacedDigit().foregroundStyle(AppTheme.ink2)
        }
    }
}
