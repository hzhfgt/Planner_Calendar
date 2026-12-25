import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Weight Entry Sheet

struct WeightEntrySheet: View {
    @ObservedObject var store: HealthStore
    let dayKey: String
    @Environment(\.dismiss) private var dismiss

    @State private var weightText: String = ""
    @FocusState private var isFocused: Bool

    private var parsedWeight: Double? {
        let normalized = weightText.replacingOccurrences(of: "，", with: ".").replacingOccurrences(of: ",", with: ".")
        guard let value = Double(normalized), value >= 20, value <= 400 else { return nil }
        return (value * 10).rounded() / 10
    }

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("记录体重")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(HealthTheme.ink)
                    Text(HealthDate.shortLabel(forDayKey: dayKey, todayKey: store.todayKey) + " · " + dayKey)
                        .font(.system(size: 12))
                        .foregroundColor(HealthTheme.ink3)
                }
                Spacer()
                Button("取消") { dismiss() }
                    .font(.system(size: 14))
                    .foregroundColor(HealthTheme.ink2)
            }

            HStack(spacing: 14) {
                stepButton(delta: -0.1, label: "−0.1")

                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    TextField(
                        store.latestWeightEntry.map { String(format: "%.1f", $0.weightKg) } ?? "65.0",
                        text: $weightText
                    )
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.center)
                    .font(.system(size: 38, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(HealthTheme.ink)
                    .focused($isFocused)
                    .frame(minWidth: 110)

                    Text("kg")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundColor(HealthTheme.ink3)
                }
                .padding(.vertical, 10)
                .padding(.horizontal, 14)
                .background(HealthTheme.panelSubtle)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                stepButton(delta: 0.1, label: "+0.1")
            }

            Button {
                guard let value = parsedWeight else { return }
                Task {
                    await store.saveWeight(value, forDayKey: dayKey)
                    dismiss()
                }
            } label: {
                Text("保存体重")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(parsedWeight != nil ? HealthTheme.accent : HealthTheme.ink3.opacity(0.35))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .disabled(parsedWeight == nil)
        }
        .padding(20)
        .background(HealthTheme.panel)
        .onAppear {
            if let existing = store.weightEntry(forDayKey: dayKey) {
                weightText = String(format: "%.1f", existing.weightKg)
            } else if let latest = store.latestWeightEntry {
                weightText = String(format: "%.1f", latest.weightKg)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                isFocused = true
            }
        }
    }

    private func stepButton(delta: Double, label: String) -> some View {
        Button {
            let base = parsedWeight ?? store.latestWeightEntry?.weightKg ?? 65.0
            let next = max(20.0, min(400.0, ((base + delta) * 10).rounded() / 10))
            weightText = String(format: "%.1f", next)
        } label: {
            Text(label)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .foregroundColor(HealthTheme.ink2)
                .frame(width: 52, height: 42)
                .background(HealthTheme.panelSubtle)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(HealthTheme.line, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Meal Composer Sheet

struct MealComposerSheet: View {
    @ObservedObject var store: HealthStore
    let dayKey: String
    let onOpenSettings: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var selectedImage: UIImage?
    @State private var photoItem: PhotosPickerItem?
    @State private var descriptionText = ""
    @State private var showCamera = false
    @State private var cameraUnavailableAlert = false
    @State private var showManualFallback = false
    @State private var manualCaloriesText = ""

    private var canSubmit: Bool {
        selectedImage != nil || !descriptionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    photoSection

                    VStack(alignment: .leading, spacing: 8) {
                        Text("文字描述（可选）")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(HealthTheme.ink2)
                        TextField(
                            "例如：半碗米饭、少油清炒、外加一杯无糖美式",
                            text: $descriptionText,
                            axis: .vertical
                        )
                        .lineLimit(3...6)
                        .font(.system(size: 15))
                        .padding(12)
                        .background(HealthTheme.panel)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .stroke(HealthTheme.lineStrong, lineWidth: 1)
                        )
                    }

                    if !store.hasAPIKey {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("尚未配置 AI 接口密钥")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(HealthTheme.gold)
                            Text("拍照自动算热量需要在设置中填写 OpenRouter API Key；你也可以先手动输入估算热量。")
                                .font(.system(size: 12.5))
                                .foregroundColor(HealthTheme.ink2)
                            HStack(spacing: 10) {
                                Button("去配置 AI") {
                                    onOpenSettings()
                                }
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(HealthTheme.accent)
                                .clipShape(Capsule())

                                Button(showManualFallback ? "收起手动输入" : "本次手动填热量") {
                                    showManualFallback.toggle()
                                }
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(HealthTheme.ink2)
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(HealthTheme.goldSoft)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    if showManualFallback {
                        HStack {
                            Text("手动热量")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(HealthTheme.ink)
                            Spacer()
                            TextField("500", text: $manualCaloriesText)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .font(.system(size: 16, weight: .semibold, design: .monospaced))
                                .frame(width: 90)
                            Text("kcal")
                                .font(.system(size: 13))
                                .foregroundColor(HealthTheme.ink3)
                        }
                        .padding(14)
                        .background(HealthTheme.panel)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(HealthTheme.line, lineWidth: 1))
                    }

                    Button {
                        submit()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: showManualFallback ? "checkmark.circle.fill" : "sparkles")
                            Text(showManualFallback ? "保存饮食记录" : "AI 计算热量")
                                .font(.system(size: 15.5, weight: .semibold))
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(submitEnabled ? HealthTheme.accent : HealthTheme.ink3.opacity(0.35))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .disabled(!submitEnabled)
                }
                .padding(16)
            }
            .background(HealthTheme.bg)
            .navigationTitle(dayKey == store.todayKey ? "记一餐" : "记一餐 · \(dayKey)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .foregroundColor(HealthTheme.ink2)
                }
            }
        }
        .sheet(isPresented: $showCamera) {
            CameraPicker(image: $selectedImage)
                .ignoresSafeArea()
        }
        .onChange(of: photoItem) { newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    selectedImage = image
                }
            }
        }
        .alert("当前设备不支持相机", isPresented: $cameraUnavailableAlert) {
            Button("好的", role: .cancel) {}
        } message: {
            Text("可以从相册选择餐食照片，或直接输入文字描述。")
        }
    }

    private var submitEnabled: Bool {
        if showManualFallback {
            return canSubmit && (Int(manualCaloriesText) ?? -1) >= 0 && !manualCaloriesText.isEmpty
        }
        return canSubmit && store.hasAPIKey
    }

    private var photoSection: some View {
        Group {
            if let image = selectedImage {
                ZStack(alignment: .topTrailing) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity)
                        .frame(height: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                    Button {
                        selectedImage = nil
                        photoItem = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 28, height: 28)
                            .background(Color.black.opacity(0.55))
                            .clipShape(Circle())
                    }
                    .padding(10)
                    .accessibilityLabel("移除照片")
                }
            } else {
                HStack(spacing: 10) {
                    Button {
                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            showCamera = true
                        } else {
                            cameraUnavailableAlert = true
                        }
                    } label: {
                        VStack(spacing: 8) {
                            Image(systemName: "camera")
                                .font(.system(size: 24, weight: .medium))
                                .foregroundColor(HealthTheme.accent)
                            Text("拍一张照")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(HealthTheme.ink)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 118)
                        .background(HealthTheme.panel)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(HealthTheme.lineStrong, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)

                    PhotosPicker(selection: $photoItem, matching: .images) {
                        VStack(spacing: 8) {
                            Image(systemName: "photo.on.rectangle")
                                .font(.system(size: 24, weight: .medium))
                                .foregroundColor(HealthTheme.ink2)
                            Text("从相册选")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(HealthTheme.ink)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 118)
                        .background(HealthTheme.panel)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .stroke(HealthTheme.lineStrong, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func submit() {
        let manual = showManualFallback ? Int(manualCaloriesText) : nil
        let image = selectedImage
        let desc = descriptionText
        dismiss()
        Task {
            await store.submitMeal(image: image, description: desc, manualCalories: manual, forDayKey: dayKey)
        }
    }
}

private struct CameraPicker: UIViewControllerRepresentable {
    @Binding var image: UIImage?
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage {
                parent.image = image
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

// MARK: - Meal Detail Sheet

struct MealDetailSheet: View {
    @ObservedObject var store: HealthStore
    let mealId: String
    @Environment(\.dismiss) private var dismiss

    @State private var photo: UIImage?
    @State private var titleText = ""
    @State private var caloriesText = ""
    @State private var descText = ""
    @State private var initialized = false
    @State private var confirmDelete = false

    private var meal: MealEntry? {
        store.data.meals.first { $0.id == mealId }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let meal {
                    ScrollView {
                        VStack(spacing: 16) {
                            if let photo {
                                Image(uiImage: photo)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 220)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }

                            VStack(spacing: 12) {
                                HStack {
                                    Text("餐食名称")
                                        .font(.system(size: 13))
                                        .foregroundColor(HealthTheme.ink2)
                                    Spacer()
                                    TextField("餐食名称", text: $titleText)
                                        .multilineTextAlignment(.trailing)
                                        .font(.system(size: 15, weight: .medium))
                                }
                                Divider().overlay(HealthTheme.line)
                                HStack {
                                    Text("估算热量")
                                        .font(.system(size: 13))
                                        .foregroundColor(HealthTheme.ink2)
                                    Spacer()
                                    TextField("0", text: $caloriesText)
                                        .keyboardType(.numberPad)
                                        .multilineTextAlignment(.trailing)
                                        .font(.system(size: 17, weight: .bold, design: .monospaced))
                                        .frame(width: 90)
                                    Text("kcal")
                                        .font(.system(size: 13))
                                        .foregroundColor(HealthTheme.ink3)
                                }
                                Divider().overlay(HealthTheme.line)
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("文字描述")
                                        .font(.system(size: 13))
                                        .foregroundColor(HealthTheme.ink2)
                                    TextField("无补充说明", text: $descText, axis: .vertical)
                                        .font(.system(size: 14))
                                        .foregroundColor(HealthTheme.ink)
                                }
                            }
                            .healthCard(padding: 16)

                            if meal.proteinG != nil || meal.carbsG != nil || meal.fatG != nil || !meal.items.isEmpty {
                                VStack(alignment: .leading, spacing: 10) {
                                    Text("AI 估算明细")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(HealthTheme.ink2)

                                    if meal.proteinG != nil || meal.carbsG != nil || meal.fatG != nil {
                                        HStack(spacing: 0) {
                                            macroPill(label: "蛋白质", grams: meal.proteinG)
                                            macroPill(label: "碳水", grams: meal.carbsG)
                                            macroPill(label: "脂肪", grams: meal.fatG)
                                        }
                                        .padding(.vertical, 6)
                                        .background(HealthTheme.panelSubtle)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    }

                                    ForEach(meal.items) { item in
                                        HStack {
                                            Text(item.name)
                                                .font(.system(size: 13.5))
                                                .foregroundColor(HealthTheme.ink)
                                            Spacer()
                                            Text("\(item.calories) kcal")
                                                .font(.system(size: 12.5, design: .monospaced))
                                                .foregroundColor(HealthTheme.ink2)
                                        }
                                    }

                                    if !meal.aiNote.isEmpty {
                                        Text(meal.aiNote)
                                            .font(.system(size: 12))
                                            .foregroundColor(HealthTheme.ink3)
                                            .padding(.top, 2)
                                    }
                                }
                                .healthCard(padding: 16)
                            }

                            HStack(spacing: 10) {
                                Button {
                                    store.retryMealAnalysis(mealId: meal.id)
                                    dismiss()
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "arrow.clockwise")
                                        Text("重新识别")
                                    }
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(HealthTheme.accent)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(HealthTheme.panel)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(HealthTheme.lineStrong, lineWidth: 1))
                                }

                                Button(role: .destructive) {
                                    confirmDelete = true
                                } label: {
                                    Text("删除")
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundColor(HealthTheme.danger)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12)
                                        .background(HealthTheme.panel)
                                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(HealthTheme.danger.opacity(0.25), lineWidth: 1))
                                }
                            }
                        }
                        .padding(16)
                    }
                    .background(HealthTheme.bg)
                    .task(id: meal.photoFilename) {
                        if !initialized {
                            titleText = meal.title
                            caloriesText = "\(meal.calories)"
                            descText = meal.userDescription
                            initialized = true
                        }
                        photo = await store.loadPhotoImage(filename: meal.photoFilename)
                    }
                }
            }
            .navigationTitle("餐食详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                        .foregroundColor(HealthTheme.ink2)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let kcal = Int(caloriesText) ?? (meal?.calories ?? 0)
                        Task {
                            await store.updateMeal(id: mealId, title: titleText, calories: kcal, description: descText)
                            dismiss()
                        }
                    }
                    .fontWeight(.semibold)
                    .foregroundColor(HealthTheme.accent)
                }
            }
            .confirmationDialog("确定删除这条饮食记录？", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("删除", role: .destructive) {
                    Task {
                        await store.deleteMeal(id: mealId)
                        dismiss()
                    }
                }
                Button("取消", role: .cancel) {}
            }
        }
    }

    private func macroPill(label: String, grams: Int?) -> some View {
        VStack(spacing: 2) {
            Text(grams.map { "\($0)g" } ?? "—")
                .font(.system(size: 14, weight: .semibold, design: .monospaced))
                .foregroundColor(HealthTheme.ink)
            Text(label)
                .font(.system(size: 11))
                .foregroundColor(HealthTheme.ink3)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Weight History Sheet

struct WeightHistorySheet: View {
    @ObservedObject var store: HealthStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(store.data.weights.reversed()) { entry in
                    HStack {
                        Text(entry.dateKey)
                            .font(.system(size: 14, design: .monospaced))
                            .foregroundColor(HealthTheme.ink2)
                        Spacer()
                        Text(String(format: "%.1f kg", entry.weightKg))
                            .font(.system(size: 16, weight: .semibold, design: .monospaced))
                            .foregroundColor(HealthTheme.ink)
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            Task { await store.deleteWeight(forDayKey: entry.dateKey) }
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                    }
                }
            }
            .navigationTitle("体重记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .foregroundColor(HealthTheme.accent)
                }
            }
        }
    }
}

// MARK: - Settings Sheet

struct HealthSettingsSheet: View {
    @ObservedObject var store: HealthStore
    @ObservedObject var backupCoordinator: AppBackupCoordinator
    @Environment(\.dismiss) private var dismiss

    @State private var limitText = ""
    @State private var modelID = ""
    @State private var thinkingEffort: ThinkingEffort = .auto
    @State private var apiKeyText = ""
    @State private var showModelPicker = false
    @State private var testingConnection = false
    @State private var testResult: String?
    @State private var testFailed = false

    @State private var exportDocument: BackupArchiveDocument?
    @State private var exportFilename = "shiguang-backup"
    @State private var exportedPhotoCount = 0
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var pendingMergePlan: AppBackupMergePlan?
    @State private var showImportConfirm = false
    @State private var backupError: String?

    private let limitPresets = [1500, 1800, 2000, 2200]

    private var selectedModelInfo: OpenRouterModel? {
        store.openRouterModels.first { $0.id == modelID }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("每日上限")
                        Spacer()
                        TextField("1800", text: $limitText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .font(.system(size: 16, weight: .semibold, design: .monospaced))
                            .frame(width: 90)
                        Text("kcal")
                            .foregroundColor(HealthTheme.ink3)
                    }
                    HStack(spacing: 8) {
                        ForEach(limitPresets, id: \.self) { preset in
                            Button("\(preset)") {
                                limitText = "\(preset)"
                            }
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundColor(Int(limitText) == preset ? .white : HealthTheme.ink2)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Int(limitText) == preset ? HealthTheme.accent : HealthTheme.panelSubtle)
                            .clipShape(Capsule())
                            .buttonStyle(.plain)
                        }
                    }
                } header: {
                    Text("热量目标")
                } footer: {
                    Text("当日剩余热量 = 每日上限 + 步数消耗 − 当日饮食摄入。")
                }

                Section {
                    HStack {
                        Text("Apple 健康步数")
                        Spacer()
                        Text("\(store.selectedDaySteps) 步")
                            .font(.system(size: 14, design: .monospaced))
                            .foregroundColor(HealthTheme.ink2)
                    }
                    Button("授权 / 同步「健康」步数") {
                        Task { await store.authorizeAndSyncSteps() }
                    }
                    .foregroundColor(HealthTheme.accent)
                } header: {
                    Text("步数来源")
                } footer: {
                    Text("读取 iPhone「健康」App 中的步数，按最新体重自动估算步数消耗（约 0.03–0.04 kcal/步）。")
                }

                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("OpenRouter API Key（安全存储于系统钥匙串）")
                            .font(.system(size: 12))
                            .foregroundColor(HealthTheme.ink3)
                        SecureField("sk-or-v1-...", text: $apiKeyText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(size: 14, design: .monospaced))
                    }

                    Button {
                        showModelPicker = true
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("识别模型")
                                    .font(.system(size: 12))
                                    .foregroundColor(HealthTheme.ink3)
                                Text(selectedModelInfo?.name ?? modelID)
                                    .font(.system(size: 14.5, weight: .medium))
                                    .foregroundColor(HealthTheme.ink)
                                    .lineLimit(1)
                                Text(modelID)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundColor(HealthTheme.ink3)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if store.isLoadingModels && store.openRouterModels.isEmpty {
                                ProgressView()
                                    .scaleEffect(0.8)
                            } else {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(HealthTheme.ink3)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Thinking Effort")
                                .font(.system(size: 13.5))
                                .foregroundColor(HealthTheme.ink)
                            Spacer()
                            Text(thinkingEffort.label)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundColor(HealthTheme.accent)
                        }
                        HStack(spacing: 6) {
                            ForEach(ThinkingEffort.allCases) { effort in
                                Button(effort.label) {
                                    thinkingEffort = effort
                                }
                                .font(.system(size: 12, weight: thinkingEffort == effort ? .semibold : .medium))
                                .foregroundColor(thinkingEffort == effort ? .white : HealthTheme.ink2)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(thinkingEffort == effort ? HealthTheme.accent : HealthTheme.panelSubtle)
                                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.vertical, 2)

                    Button {
                        runConnectionTest()
                    } label: {
                        HStack {
                            Text(testingConnection ? "正在测试连接…" : "测试 AI 接口连接")
                                .foregroundColor(HealthTheme.accent)
                            Spacer()
                            if testingConnection {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(testingConnection)

                    if let testResult {
                        Text(testResult)
                            .font(.system(size: 12.5))
                            .foregroundColor(testFailed ? HealthTheme.danger : HealthTheme.olive)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                } header: {
                    Text("OpenRouter AI 配置")
                } footer: {
                    Text("仅需填写 OpenRouter API Key；模型列表从 OpenRouter 自动拉取，支持搜索。Thinking Effort 仅对支持思考推理的模型生效。")
                }

                Section {
                    Button {
                        startFullExport()
                    } label: {
                        HStack {
                            Text(backupCoordinator.isBusy ? "正在打包全量备份…" : "一键打包导出全量备份（ZIP）")
                                .foregroundColor(HealthTheme.accent)
                            Spacer()
                            if backupCoordinator.isBusy {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(backupCoordinator.isBusy)

                    Button("合并导入备份（ZIP / 旧版 JSON）") {
                        backupError = nil
                        showImporter = true
                    }
                    .foregroundColor(HealthTheme.ink)
                    .disabled(backupCoordinator.isBusy)

                    if let backupError {
                        Text(backupError)
                            .font(.system(size: 12.5))
                            .foregroundColor(HealthTheme.danger)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } header: {
                    Text("全量数据备份")
                } footer: {
                    Text("导出包包含规划数据、健康记录与全部餐食照片（不含钥匙串中的 API Key）；导入时自动合并新增与更新数据，不会覆盖本地已有记录，并兼容旧版单文件 JSON。")
                }
            }
            .navigationTitle("健康设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                        .foregroundColor(HealthTheme.ink2)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let limit = Int(limitText) ?? store.data.settings.dailyCalorieLimit
                        Task {
                            await store.saveSettings(
                                dailyLimit: limit,
                                model: modelID,
                                thinkingEffort: thinkingEffort,
                                apiKey: apiKeyText
                            )
                            dismiss()
                        }
                    }
                    .fontWeight(.semibold)
                    .foregroundColor(HealthTheme.accent)
                }
            }
        }
        .onAppear {
            limitText = "\(store.data.settings.dailyCalorieLimit)"
            modelID = store.data.settings.ai.model
            thinkingEffort = store.data.settings.ai.thinkingEffort
            apiKeyText = store.apiKey
            Task { await store.loadOpenRouterModels() }
        }
        .sheet(isPresented: $showModelPicker) {
            OpenRouterModelPickerSheet(store: store, selectedModelID: $modelID)
        }
        .fileExporter(
            isPresented: $showExporter,
            document: exportDocument,
            contentType: .zip,
            defaultFilename: exportFilename
        ) { result in
            if case .failure(let error) = result {
                backupError = "导出失败：\(error.localizedDescription)"
            } else {
                backupError = nil
                let photoSuffix = exportedPhotoCount > 0 ? "（含 \(exportedPhotoCount) 张照片）" : ""
                store.showToast("全量备份已导出\(photoSuffix)")
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.zip, .json]
        ) { result in
            switch result {
            case .failure(let error):
                backupError = "未能读取备份文件：\(error.localizedDescription)"
            case .success(let url):
                Task {
                    do {
                        let plan = try await backupCoordinator.prepareMergeImport(from: url)
                        backupError = nil
                        pendingMergePlan = plan
                        showImportConfirm = true
                    } catch {
                        backupError = error.localizedDescription
                    }
                }
            }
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
                            dismiss()
                        } catch {
                            backupError = "合并导入失败：\(error.localizedDescription)"
                        }
                    }
                }
            }
        } message: {
            Text(pendingMergePlan?.previewDescription ?? "合并导入仅补充新增与更新记录，不会删除本地已有数据。")
        }
    }

    private func startFullExport() {
        guard !backupCoordinator.isBusy else { return }
        backupError = nil
        Task {
            do {
                let prepared = try await backupCoordinator.prepareFullExport()
                exportDocument = prepared.document
                exportFilename = prepared.defaultFilename
                exportedPhotoCount = prepared.photoCount
                showExporter = true
            } catch {
                backupError = "打包全量备份失败：\(error.localizedDescription)"
            }
        }
    }

    private func runConnectionTest() {
        testingConnection = true
        testResult = nil
        let cfg = AIConfig(model: modelID, thinkingEffort: thinkingEffort)
        let key = apiKeyText
        Task {
            defer { testingConnection = false }
            do {
                testResult = try await MealAIService.testConnection(config: cfg, apiKey: key)
                testFailed = false
            } catch {
                testResult = error.localizedDescription
                testFailed = true
            }
        }
    }
}

// MARK: - OpenRouter Model Picker

private struct OpenRouterModelPickerSheet: View {
    @ObservedObject var store: HealthStore
    @Binding var selectedModelID: String
    @Environment(\.dismiss) private var dismiss

    @State private var searchText = ""
    @State private var visionOnly = true

    private var filteredModels: [OpenRouterModel] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return store.openRouterModels.filter { model in
            if visionOnly && !model.supportsImageInput { return false }
            guard !query.isEmpty else { return true }
            return model.id.lowercased().contains(query) || model.name.lowercased().contains(query)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Picker("筛选", selection: $visionOnly) {
                        Text("支持图片").tag(true)
                        Text("全部模型").tag(false)
                    }
                    .pickerStyle(.segmented)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(HealthTheme.bg)

                Group {
                    if store.isLoadingModels && store.openRouterModels.isEmpty {
                        VStack(spacing: 12) {
                            ProgressView()
                            Text("正在从 OpenRouter 拉取模型列表…")
                                .font(.system(size: 13))
                                .foregroundColor(HealthTheme.ink3)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if let error = store.modelsError, store.openRouterModels.isEmpty {
                        VStack(spacing: 12) {
                            Text(error)
                                .font(.system(size: 13))
                                .foregroundColor(HealthTheme.danger)
                                .multilineTextAlignment(.center)
                            Button("重新拉取") {
                                Task { await store.loadOpenRouterModels(force: true) }
                            }
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(HealthTheme.accent)
                        }
                        .padding(24)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if filteredModels.isEmpty {
                        VStack(spacing: 8) {
                            Text("没有匹配的模型")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(HealthTheme.ink2)
                            if visionOnly {
                                Button("切换到「全部模型」") {
                                    visionOnly = false
                                }
                                .font(.system(size: 13))
                                .foregroundColor(HealthTheme.accent)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        List(filteredModels) { model in
                            Button {
                                selectedModelID = model.id
                                dismiss()
                            } label: {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(model.name)
                                            .font(.system(size: 14.5, weight: .medium))
                                            .foregroundColor(HealthTheme.ink)
                                            .lineLimit(1)
                                        HStack(spacing: 6) {
                                            Text(model.id)
                                                .font(.system(size: 11.5, design: .monospaced))
                                                .foregroundColor(HealthTheme.ink3)
                                                .lineLimit(1)
                                            if model.supportsImageInput {
                                                modelTag("图片", color: HealthTheme.accent, bg: HealthTheme.accentSoft)
                                            }
                                            if model.supportsReasoning {
                                                modelTag("思考", color: HealthTheme.gold, bg: HealthTheme.goldSoft)
                                            }
                                        }
                                    }
                                    Spacer()
                                    if model.id == selectedModelID {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundColor(HealthTheme.accent)
                                    }
                                }
                                .padding(.vertical, 2)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .listStyle(.plain)
                    }
                }
            }
            .navigationTitle("选择 OpenRouter 模型")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索模型名称或 ID（如 gemini / gpt-4o / qwen）")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                        .foregroundColor(HealthTheme.ink2)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        Task { await store.loadOpenRouterModels(force: true) }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundColor(HealthTheme.accent)
                    }
                    .disabled(store.isLoadingModels)
                    .accessibilityLabel("刷新模型列表")
                }
            }
            .task {
                await store.loadOpenRouterModels()
            }
        }
    }

    private func modelTag(_ text: String, color: Color, bg: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundColor(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(bg)
            .clipShape(Capsule())
    }
}
