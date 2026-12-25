import Foundation
import SwiftUI
import UIKit

@MainActor
final class HealthStore: ObservableObject {
    @Published private(set) var data: HealthData = .empty
    @Published var selectedDateKey: String = HealthDate.dayKey(from: Date())
    @Published var weightRange: WeightTimeRange = .days30
    @Published private(set) var stepsByDay: [String: Int] = [:]
    @Published private(set) var healthKitState: HealthKitAuthState = .notDetermined
    @Published private(set) var isSyncingSteps = false
    @Published var apiKey: String = ""
    @Published private(set) var openRouterModels: [OpenRouterModel] = []
    @Published private(set) var isLoadingModels = false
    @Published private(set) var modelsError: String?
    @Published var bannerError: String?
    @Published var toastMessage: String?

    private let files: HealthFiles
    private let stepsService: HealthKitStepsService
    private var hasLoadedFromDisk = false
    private var loadTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?

    init(files: HealthFiles = HealthFiles(), stepsService: HealthKitStepsService = HealthKitStepsService()) {
        self.files = files
        self.stepsService = stepsService
        self.healthKitState = stepsService.isAvailable ? .notDetermined : .unavailable
    }

    var todayKey: String {
        HealthDate.dayKey(from: Date())
    }

    var isViewingToday: Bool {
        selectedDateKey == todayKey
    }

    var canGoForwardDay: Bool {
        selectedDateKey < todayKey
    }

    var hasAPIKey: Bool {
        !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var selectedDaySteps: Int {
        stepsByDay[selectedDateKey] ?? data.cachedSteps[selectedDateKey] ?? 0
    }

    var selectedDaySummary: DayCalorieSummary {
        HealthAnalytics.daySummary(for: selectedDateKey, data: data, steps: selectedDaySteps)
    }

    var selectedDayMeals: [MealEntry] {
        data.meals
            .filter { $0.dateKey == selectedDateKey }
            .sorted { $0.createdAt > $1.createdAt }
    }

    var todayWeightEntry: WeightEntry? {
        data.weights.first { $0.dateKey == selectedDateKey }
    }

    var latestWeightEntry: WeightEntry? {
        HealthAnalytics.latestWeight(in: data)
    }

    var weightStats: WeightStats {
        HealthAnalytics.weightStats(entries: data.weights, range: weightRange)
    }

    var recentCalorieSeries: [DailyCaloriePoint] {
        HealthAnalytics.recentCalorieSeries(days: 7, data: data, stepsByDay: stepsByDay)
    }

    func loadIfNeeded() async {
        await loadFromDiskOnly()
        // Only request permission after an explicit tap on steps or in Settings.
        await syncSteps(requestPermission: false)
    }

    /// Loads health data from disk without prompting for HealthKit authorization.
    /// Used by unified backup export/import when triggered from another tab.
    func ensureLoadedFromDisk() async throws {
        if hasLoadedFromDisk { return }
        await loadFromDiskOnly()
        if !hasLoadedFromDisk {
            throw HealthError.invalidData
        }
    }

    private func loadFromDiskOnly() async {
        if hasLoadedFromDisk { return }
        if let existing = loadTask {
            await existing.value
            return
        }
        let task = Task { [weak self] in
            guard let self else { return }
            self.apiKey = HealthKeychain.readAPIKey()
            do {
                var disk = try await self.files.read()
                // Any meal interrupted mid-request when app was terminated should show retryable failed state.
                var modified = false
                for idx in disk.meals.indices where disk.meals[idx].status == .analyzing {
                    disk.meals[idx].status = .failed
                    disk.meals[idx].errorMessage = "上次识别未完成，点此重试。"
                    modified = true
                }
                self.data = disk
                self.stepsByDay = disk.cachedSteps
                self.hasLoadedFromDisk = true
                if modified {
                    try? await self.files.write(disk)
                }
            } catch {
                self.bannerError = error.localizedDescription
            }
        }
        loadTask = task
        await task.value
        loadTask = nil
    }

    func handleForegroundRefresh() async {
        // Never sync/persist steps before disk data has been loaded (TabView registers
        // didBecomeActive before the Health tab's .task runs on cold launch).
        guard hasLoadedFromDisk else { return }
        let nowKey = todayKey
        if selectedDateKey > nowKey {
            selectedDateKey = nowKey
        }
        await syncSteps(requestPermission: false)
    }

    func shiftSelectedDay(by offset: Int) {
        guard let next = HealthDate.addDays(offset, toDayKey: selectedDateKey) else { return }
        if next > todayKey { return }
        selectedDateKey = next
        Task { await refreshStepsForSelectedDay() }
    }

    func jumpToToday() {
        selectedDateKey = todayKey
        Task { await syncSteps(requestPermission: false) }
    }

    func authorizeAndSyncSteps() async {
        await syncSteps(requestPermission: true)
    }

    func syncSteps(requestPermission: Bool) async {
        guard hasLoadedFromDisk else { return }
        guard stepsService.isAvailable else {
            healthKitState = .unavailable
            return
        }
        isSyncingSteps = true
        defer { isSyncingSteps = false }

        if requestPermission {
            healthKitState = await stepsService.requestAuthorization()
        }
        do {
            let recent = try await stepsService.fetchRecentSteps(days: 7)
            var readings = recent
            let key = selectedDateKey
            if readings[key] == nil {
                readings[key] = try await stepsService.fetchSteps(forDayKey: key)
            }
            var merged = stepsByDay
            // No HealthKit samples (including denied access) must not erase
            // nonzero readings imported from another device.
            for (day, steps) in readings where steps > 0 {
                merged[day] = steps
            }
            stepsByDay = merged
            if data.cachedSteps != merged {
                var updated = data
                updated.cachedSteps = merged
                await persist(updated, silent: true)
            }
        } catch {
            // Keep cached steps silently when permission was declined; user can retry from settings or card.
        }
    }

    private func refreshStepsForSelectedDay() async {
        guard hasLoadedFromDisk, stepsService.isAvailable else { return }
        do {
            let key = selectedDateKey
            let steps = try await stepsService.fetchSteps(forDayKey: key)
            guard steps > 0 else { return }
            stepsByDay[key] = steps
            if data.cachedSteps[key] != steps {
                var updated = data
                updated.cachedSteps[key] = steps
                await persist(updated, silent: true)
            }
        } catch {}
    }

    // MARK: - Weight

    func saveWeight(_ weightKg: Double, forDayKey dayKey: String? = nil) async {
        let targetKey = dayKey ?? selectedDateKey
        let rounded = (weightKg * 10).rounded() / 10
        guard rounded >= 20, rounded <= 400 else {
            bannerError = "请输入合理范围内的体重（20 – 400 kg）。"
            return
        }
        var next = data
        let entry = WeightEntry(dateKey: targetKey, weightKg: rounded, updatedAt: Date())
        if let idx = next.weights.firstIndex(where: { $0.dateKey == targetKey }) {
            next.weights[idx] = entry
        } else {
            next.weights.append(entry)
        }
        if await persist(next) {
            showToast("已记录体重 \(String(format: "%.1f", rounded)) kg")
        }
    }

    func deleteWeight(forDayKey dayKey: String) async {
        var next = data
        next.weights.removeAll { $0.dateKey == dayKey }
        if await persist(next) {
            showToast("已删除体重记录")
        }
    }

    // MARK: - Meals & AI

    func submitMeal(image: UIImage?, description: String, manualCalories: Int? = nil, slot: String? = nil) async {
        let dateKey = selectedDateKey
        let cleanDesc = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard image != nil || !cleanDesc.isEmpty else { return }

        let mealId = UUID().uuidString
        var photoFilename: String?
        var jpegData: Data?
        if let image, let compressed = MealAIService.compressPhoto(image) {
            jpegData = compressed
            photoFilename = try? await files.savePhoto(compressed, id: mealId)
        }

        let useManual = manualCalories != nil
        let initialTitle: String
        if let manualCalories {
            initialTitle = cleanDesc.isEmpty ? "餐食记录" : String(cleanDesc.prefix(16))
            var meal = MealEntry(
                id: mealId,
                dateKey: dateKey,
                createdAt: Date(),
                photoFilename: photoFilename,
                userDescription: cleanDesc,
                title: initialTitle,
                calories: manualCalories,
                status: .ready
            )
            meal.slot = slot
            var next = data
            next.meals.insert(meal, at: 0)
            if await persist(next) {
                showToast("已记录 \(manualCalories) kcal")
            }
            return
        }

        initialTitle = cleanDesc.isEmpty ? "正在识别餐食…" : String(cleanDesc.prefix(16))
        var placeholder = MealEntry(
            id: mealId,
            dateKey: dateKey,
            createdAt: Date(),
            photoFilename: photoFilename,
            userDescription: cleanDesc,
            title: initialTitle,
            calories: 0,
            status: .analyzing
        )
        placeholder.slot = slot
        var next = data
        next.meals.insert(placeholder, at: 0)
        guard await persist(next) else { return }
        _ = useManual

        let config = data.settings.ai
        let key = apiKey
        Task { [weak self] in
            await self?.runAIAnalysis(mealId: mealId, photoData: jpegData, description: cleanDesc, config: config, apiKey: key)
        }
    }

    func retryMealAnalysis(mealId: String) {
        guard let meal = data.meals.first(where: { $0.id == mealId }) else { return }
        var next = data
        if let idx = next.meals.firstIndex(where: { $0.id == mealId }) {
            next.meals[idx].status = .analyzing
            next.meals[idx].errorMessage = nil
        }
        let config = data.settings.ai
        let key = apiKey
        let desc = meal.userDescription
        let filename = meal.photoFilename
        Task { [weak self] in
            guard let self else { return }
            _ = await self.persist(next, silent: true)
            let photoData = filename != nil ? await self.files.readPhotoData(filename: filename!) : nil
            await self.runAIAnalysis(mealId: mealId, photoData: photoData, description: desc, config: config, apiKey: key)
        }
    }

    private func runAIAnalysis(
        mealId: String,
        photoData: Data?,
        description: String,
        config: AIConfig,
        apiKey: String
    ) async {
        do {
            let analysis = try await MealAIService.analyzeMeal(
                photoData: photoData,
                description: description,
                config: config,
                apiKey: apiKey
            )
            var next = data
            guard let idx = next.meals.firstIndex(where: { $0.id == mealId }) else { return }
            next.meals[idx].title = analysis.title
            next.meals[idx].calories = analysis.calories
            next.meals[idx].proteinG = analysis.proteinG
            next.meals[idx].carbsG = analysis.carbsG
            next.meals[idx].fatG = analysis.fatG
            next.meals[idx].items = analysis.items
            next.meals[idx].aiNote = analysis.note
            next.meals[idx].status = .ready
            next.meals[idx].errorMessage = nil
            if await persist(next, silent: true) {
                showToast("已识别：\(analysis.title) · \(analysis.calories) kcal")
            }
        } catch {
            var next = data
            guard let idx = next.meals.firstIndex(where: { $0.id == mealId }) else { return }
            next.meals[idx].status = .failed
            next.meals[idx].errorMessage = error.localizedDescription
            _ = await persist(next, silent: true)
        }
    }

    func updateMeal(id: String, title: String, calories: Int, description: String, slot: String?) async {
        var next = data
        guard let idx = next.meals.firstIndex(where: { $0.id == id }) else { return }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        next.meals[idx].title = trimmedTitle.isEmpty ? "餐食记录" : trimmedTitle
        next.meals[idx].slot = slot
        next.meals[idx].calories = max(0, min(20000, calories))
        next.meals[idx].userDescription = description.trimmingCharacters(in: .whitespacesAndNewlines)
        next.meals[idx].status = .ready
        next.meals[idx].errorMessage = nil
        if await persist(next) {
            showToast("已更新饮食记录")
        }
    }

    func deleteMeal(id: String) async {
        var next = data
        let removed = next.meals.first { $0.id == id }
        next.meals.removeAll { $0.id == id }
        if await persist(next) {
            if let filename = removed?.photoFilename {
                await files.deletePhoto(filename: filename)
            }
            showToast("已删除饮食记录")
        }
    }

    func loadPhotoImage(filename: String?) async -> UIImage? {
        guard let filename, let data = await files.readPhotoData(filename: filename) else { return nil }
        return UIImage(data: data)
    }

    // MARK: - Settings, Models & Backup

    func loadOpenRouterModels(force: Bool = false) async {
        if isLoadingModels { return }
        if !force && !openRouterModels.isEmpty { return }
        isLoadingModels = true
        modelsError = nil
        defer { isLoadingModels = false }
        do {
            openRouterModels = try await MealAIService.fetchModels(apiKey: apiKey)
        } catch {
            modelsError = error.localizedDescription
        }
    }

    func saveSettings(dailyLimit: Int, model: String, thinkingEffort: ThinkingEffort, apiKey newKey: String) async {
        var next = data
        next.settings.dailyCalorieLimit = max(500, min(10000, dailyLimit))
        next.settings.ai.model = AIConfig.normalizeModelID(model)
        next.settings.ai.thinkingEffort = thinkingEffort
        HealthKeychain.saveAPIKey(newKey)
        apiKey = newKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if await persist(next) {
            showToast("设置已保存")
        }
    }

    func updateDailyCalorieLimit(_ limit: Int) async {
        var next = data
        next.settings.dailyCalorieLimit = max(500, min(10000, limit))
        if await persist(next) {
            showToast("每日上限已设为 \(next.settings.dailyCalorieLimit) kcal")
        }
    }

    func exportBackupData() async throws -> Data {
        try await files.exportJSON(data)
    }

    func existingPhotoFilenames() async -> Set<String> {
        await files.listPhotoFilenames()
    }

    func readAllMealPhotos() async -> [String: Data] {
        await files.readPhotos(for: data.meals)
    }

    func applyMergedBackup(_ merged: HealthData, photosToWrite: [String: Data]) async throws {
        try await ensureLoadedFromDisk()
        for (filename, photoData) in photosToWrite {
            try await files.savePhotoData(photoData, filename: filename)
        }
        let clean = try merged.validated()
        try await files.write(clean)
        data = clean
        stepsByDay = clean.cachedSteps
        bannerError = nil
        await syncSteps(requestPermission: false)
    }

    func importBackupData(_ rawData: Data) async throws {
        let candidate = try await files.decodeBackup(rawData)
        hasLoadedFromDisk = true
        if await persist(candidate) {
            stepsByDay = candidate.cachedSteps
            showToast("已导入健康数据")
            await syncSteps(requestPermission: false)
        }
    }

    // MARK: - Internal

    @discardableResult
    private func persist(_ candidate: HealthData, silent: Bool = false) async -> Bool {
        guard hasLoadedFromDisk else { return false }
        do {
            let clean = try candidate.validated()
            try await files.write(clean)
            data = clean
            if !silent { bannerError = nil }
            return true
        } catch {
            bannerError = error.localizedDescription
            return false
        }
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) {
            toastMessage = message
        }
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.2)) {
                toastMessage = nil
            }
        }
    }
}
