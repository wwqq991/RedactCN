import Photos
import PhotosUI
import SwiftUI
import UIKit

@MainActor
final class EditorViewModel: ObservableObject {
    @Published var originalImage: UIImage?
    @Published var previewImage: UIImage?
    @Published var metadataSummary: MetadataSummary = .empty
    @Published var regions: [DetectedRegion] = []
    @Published var maskStyle: MaskStyle = .solidBlack {
        didSet { rerenderPreview() }
    }
    @Published var exportFormat: ExportFormat = .jpeg
    @Published var options: DetectionOptions = DetectionOptions.load() {
        didSet { options.save() }
    }

    @Published var isScanning: Bool = false
    @Published var isDrawingManualBox: Bool = false
    @Published var showBoxOutlines: Bool = true
    @Published var toastMessage: String?
    @Published var shareFileURL: URL?
    @Published var showShareSheet: Bool = false

    private var toastTask: Task<Void, Never>?

    var activeRegionCount: Int {
        regions.filter(\.isEnabled).count
    }

    var manualRegionCount: Int {
        regions.filter { $0.category == .manual }.count
    }

    func loadPhotoItem(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                showToast("无法读取所选图片")
                return
            }
            await loadImageData(data)
        } catch {
            showToast("读取图片失败：\(error.localizedDescription)")
        }
    }

    func pasteFromClipboard() async {
        if let image = UIPasteboard.general.image {
            await loadCapturedImage(image)
        } else {
            showToast("剪贴板里没有图片")
        }
    }

    func loadCapturedImage(_ image: UIImage) async {
        let normalized = image.normalizedUpOrientation()
        originalImage = normalized
        previewImage = normalized
        metadataSummary = .empty
        regions = []
        isDrawingManualBox = false
        await scanCurrentImage()
    }

    func loadImageData(_ data: Data) async {
        guard let rawImage = UIImage(data: data) else {
            showToast("不支持的图片格式")
            return
        }
        let summary = MetadataStripper.inspect(data: data)
        let normalized = rawImage.normalizedUpOrientation()

        metadataSummary = summary
        originalImage = normalized
        previewImage = normalized
        regions = []
        isDrawingManualBox = false

        await scanCurrentImage()
    }

    func scanCurrentImage() async {
        guard let image = originalImage else { return }
        isScanning = true
        let manualBoxes = regions.filter { $0.category == .manual }
        let detected = await PrivacyDetector.detect(in: image, options: options)
        regions = detected + manualBoxes
        isScanning = false
        rerenderPreview()
    }

    func toggleRegion(_ id: UUID) {
        guard let idx = regions.firstIndex(where: { $0.id == id }) else { return }
        regions[idx].isEnabled.toggle()
        rerenderPreview()
    }

    func addManualRegion(_ normalizedRect: CGRect) {
        guard normalizedRect.width >= 0.015, normalizedRect.height >= 0.015 else { return }
        let region = DetectedRegion(
            category: .manual,
            normalizedRect: normalizedRect,
            matchedText: nil,
            isEnabled: true
        )
        regions.append(region)
        rerenderPreview()
    }

    func undoLastManualRegion() {
        if let idx = regions.lastIndex(where: { $0.category == .manual }) {
            regions.remove(at: idx)
            rerenderPreview()
        }
    }

    func setAllRegionsEnabled(_ enabled: Bool) {
        for idx in regions.indices {
            regions[idx].isEnabled = enabled
        }
        rerenderPreview()
    }

    func clearCurrentImage() {
        originalImage = nil
        previewImage = nil
        metadataSummary = .empty
        regions = []
        isDrawingManualBox = false
    }

    func rerenderPreview() {
        guard let original = originalImage else {
            previewImage = nil
            return
        }
        previewImage = ImageRedactor.render(image: original, regions: regions, style: maskStyle)
    }

    func buildCleanExportData() -> Data? {
        guard let original = originalImage else { return nil }
        let finalImage = ImageRedactor.render(image: original, regions: regions, style: maskStyle)
        return MetadataStripper.stripAndEncode(image: finalImage, format: exportFormat)
    }

    func saveToPhotoLibrary() async {
        guard let cleanData = buildCleanExportData() else {
            showToast("导出失败")
            return
        }

        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            showToast("请在系统设置中允许访问相册以保存图片")
            return
        }

        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, data: cleanData, options: nil)
            }
            showToast("已清除元数据并保存到相册")
        } catch {
            showToast("保存失败：\(error.localizedDescription)")
        }
    }

    func copyToClipboard() {
        guard
            let cleanData = buildCleanExportData(),
            let cleanImage = UIImage(data: cleanData)
        else {
            showToast("复制失败")
            return
        }
        UIPasteboard.general.image = cleanImage
        showToast("已复制干净图片到剪贴板")
    }

    func prepareShare() {
        guard let cleanData = buildCleanExportData() else {
            showToast("生成分享文件失败")
            return
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let fileName = "PrivacyMask_\(formatter.string(from: Date())).\(exportFormat.fileExtension)"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try cleanData.write(to: url, options: .atomic)
            shareFileURL = url
            showShareSheet = true
        } catch {
            showToast("写入临时文件失败")
        }
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        toastMessage = message
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if !Task.isCancelled {
                toastMessage = nil
            }
        }
    }
}
