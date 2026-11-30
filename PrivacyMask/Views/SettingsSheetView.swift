import SwiftUI

struct SettingsSheetView: View {
    @Binding var options: DetectionOptions
    @Binding var exportFormat: ExportFormat
    let onDoneRescan: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var newKeyword: String = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(PrivacyCategory.autoDetectableCases) { category in
                        Toggle(isOn: binding(for: category)) {
                            Label(category.displayName, systemImage: category.systemImage)
                        }
                    }
                } header: {
                    Text("自动检测类型（纯本地 Vision）")
                }

                Section {
                    HStack {
                        TextField("输入姓名、微信号、地址等敏感词", text: $newKeyword)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit(addKeyword)
                        Button("添加", action: addKeyword)
                            .disabled(newKeyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    if options.customKeywords.isEmpty {
                        Text("暂无自定义敏感词")
                            .foregroundStyle(.secondary)
                            .font(.footnote)
                    } else {
                        ForEach(options.customKeywords, id: \.self) { keyword in
                            Text(keyword)
                        }
                        .onDelete(perform: deleteKeywords)
                    }
                } header: {
                    Text("自定义敏感词库")
                } footer: {
                    Text("添加后，OCR 识别到相同文字（忽略大小写）将自动打码。")
                }

                Section {
                    Picker("导出格式", selection: $exportFormat) {
                        ForEach(ExportFormat.allCases) { format in
                            Text(format.displayName).tag(format)
                        }
                    }
                } header: {
                    Text("导出选项")
                } footer: {
                    Text("无论选择哪种格式，导出时都会彻底清除 EXIF、GPS 定位、拍摄设备与隐藏缩略图。")
                }
            }
            .navigationTitle("隐私规则设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        onDoneRescan()
                        dismiss()
                    }
                }
            }
        }
    }

    private func binding(for category: PrivacyCategory) -> Binding<Bool> {
        Binding(
            get: { options.enabledCategories.contains(category) },
            set: { isOn in
                if isOn {
                    options.enabledCategories.insert(category)
                } else {
                    options.enabledCategories.remove(category)
                }
            }
        )
    }

    private func addKeyword() {
        let trimmed = newKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !options.customKeywords.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            options.customKeywords.append(trimmed)
        }
        newKeyword = ""
    }

    private func deleteKeywords(at offsets: IndexSet) {
        options.customKeywords.remove(atOffsets: offsets)
    }
}
