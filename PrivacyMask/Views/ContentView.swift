import PhotosUI
import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var viewModel = EditorViewModel()
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showSettings = false
    @State private var showMetadataDetail = false
    @State private var showCamera = false

    var body: some View {
        NavigationStack {
            Group {
                if let original = viewModel.originalImage, let preview = viewModel.previewImage {
                    editorView(original: original, preview: preview)
                } else {
                    emptyStateView
                }
            }
            .navigationTitle("隐盾")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if viewModel.originalImage != nil {
                        Button("清空") {
                            viewModel.clearCurrentImage()
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                }
            }
            .overlay(alignment: .top) {
                if let message = viewModel.toastMessage {
                    Text(message)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Color.black.opacity(0.82), in: Capsule())
                        .padding(.top, 10)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.2), value: viewModel.toastMessage)
            .sheet(isPresented: $showSettings) {
                SettingsSheetView(
                    options: $viewModel.options,
                    exportFormat: $viewModel.exportFormat,
                    onDoneRescan: {
                        if viewModel.originalImage != nil {
                            Task { await viewModel.scanCurrentImage() }
                        }
                    }
                )
            }
            .sheet(isPresented: $viewModel.showShareSheet) {
                if let url = viewModel.shareFileURL {
                    ShareSheet(items: [url])
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                CameraPicker { captured in
                    Task { await viewModel.loadCapturedImage(captured) }
                }
                .ignoresSafeArea()
            }
            .alert("原图隐私元数据", isPresented: $showMetadataDetail) {
                Button("知道了", role: .cancel) {}
            } message: {
                Text(metadataDetailMessage)
            }
            .onChange(of: selectedPhotoItem) { newItem in
                guard newItem != nil else { return }
                Task {
                    await viewModel.loadPhotoItem(newItem)
                    selectedPhotoItem = nil
                }
            }
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 24) {
            Spacer()

            VStack(spacing: 12) {
                Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                    .font(.system(size: 56))
                    .foregroundStyle(Color.accentColor)

                Text("本地图片隐私脱敏")
                    .font(.title2.bold())

                Text("纯离线识别手机号、身份证、车牌、微信/QQ、地址、快递单号、银行卡、人脸与二维码，导出自动清除 GPS 与 EXIF 元数据。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            }

            VStack(spacing: 12) {
                PhotosPicker(selection: $selectedPhotoItem, matching: .images, photoLibrary: .shared()) {
                    Label("从相册选择图片", systemImage: "photo.on.rectangle.angled")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.borderedProminent)

                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button {
                        showCamera = true
                    } label: {
                        Label("拍照并立即处理", systemImage: "camera.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.bordered)
                }

                Button {
                    Task { await viewModel.pasteFromClipboard() }
                } label: {
                    Label("粘贴剪贴板图片", systemImage: "doc.on.clipboard")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.bordered)
            }
            .padding(.horizontal, 32)

            Spacer()

            Text("100% 本地处理 · 不联网 · 不上传图片")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.bottom, 16)
        }
    }

    private func editorView(original: UIImage, preview: UIImage) -> some View {
        VStack(spacing: 0) {
            // Status summary bar
            HStack(spacing: 10) {
                Button {
                    showMetadataDetail = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: viewModel.metadataSummary.hasGPS ? "location.slash.fill" : "checkmark.shield.fill")
                        Text(metadataBadgeText)
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(viewModel.metadataSummary.hasGPS ? .orange : .green)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        (viewModel.metadataSummary.hasGPS ? Color.orange : Color.green).opacity(0.14),
                        in: Capsule()
                    )
                }

                Spacer()

                if viewModel.isScanning {
                    ProgressView()
                        .controlSize(.small)
                    Text("识别中…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("已打码 \(viewModel.activeRegionCount)/\(viewModel.regions.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Button {
                        Task { await viewModel.scanCurrentImage() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption.weight(.semibold))
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color(.secondarySystemBackground))

            // Main interactive canvas
            RedactionCanvasView(
                originalImage: original,
                previewImage: preview,
                regions: viewModel.regions,
                showOutlines: viewModel.showBoxOutlines,
                isDrawingManualBox: viewModel.isDrawingManualBox,
                onToggleRegion: viewModel.toggleRegion,
                onAddManualRegion: viewModel.addManualRegion
            )
            .padding(8)
            .background(Color(.systemGroupedBackground))

            // Hint line
            Text(
                viewModel.isDrawingManualBox
                    ? "手指在图片上拖动画框即可手动补码"
                    : "轻点绿框可取消/恢复打码 · 长按图片对比原图"
            )
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(.vertical, 4)

            // Bottom control panel
            VStack(spacing: 10) {
                Picker("打码样式", selection: $viewModel.maskStyle) {
                    ForEach(MaskStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }
                .pickerStyle(.segmented)

                HStack(spacing: 10) {
                    Button {
                        viewModel.isDrawingManualBox.toggle()
                    } label: {
                        Label(
                            viewModel.isDrawingManualBox ? "完成补码" : "手动补码",
                            systemImage: "hand.draw"
                        )
                        .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                    .tint(viewModel.isDrawingManualBox ? .orange : .accentColor)

                    if viewModel.manualRegionCount > 0 {
                        Button {
                            viewModel.undoLastManualRegion()
                        } label: {
                            Image(systemName: "arrow.uturn.backward")
                                .font(.caption.weight(.medium))
                        }
                        .buttonStyle(.bordered)
                    }

                    Button {
                        viewModel.showBoxOutlines.toggle()
                    } label: {
                        Image(systemName: viewModel.showBoxOutlines ? "eye" : "eye.slash")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.bordered)

                    Spacer()

                    if !viewModel.regions.isEmpty {
                        Button(viewModel.activeRegionCount > 0 ? "全取消" : "全打码") {
                            viewModel.setAllRegionsEnabled(viewModel.activeRegionCount == 0)
                        }
                        .font(.caption)
                    }
                }

                HStack(spacing: 10) {
                    PhotosPicker(selection: $selectedPhotoItem, matching: .images, photoLibrary: .shared()) {
                        Image(systemName: "photo")
                            .font(.subheadline.weight(.medium))
                    }
                    .buttonStyle(.bordered)

                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button {
                            showCamera = true
                        } label: {
                            Image(systemName: "camera")
                                .font(.subheadline.weight(.medium))
                        }
                        .buttonStyle(.bordered)
                    }

                    Button {
                        viewModel.copyToClipboard()
                    } label: {
                        Label("复制", systemImage: "doc.on.doc")
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        Task { await viewModel.saveToPhotoLibrary() }
                    } label: {
                        Label("保存", systemImage: "square.and.arrow.down")
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)

                    Button {
                        viewModel.prepareShare()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .font(.subheadline.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(.systemBackground))
        }
    }

    private var metadataBadgeText: String {
        if viewModel.metadataSummary.hasGPS {
            return "含 GPS 定位 · 导出清除"
        } else if viewModel.metadataSummary.hasAnySensitiveMetadata {
            return "含 \(viewModel.metadataSummary.rawFieldCount) 项 EXIF · 导出清除"
        } else {
            return "无敏感元数据"
        }
    }

    private var metadataDetailMessage: String {
        let s = viewModel.metadataSummary
        if !s.hasAnySensitiveMetadata {
            return "未在原图中检测到 GPS、设备型号或拍摄时间等 EXIF 元数据。导出时仍会重新编码以确保纯净。"
        }
        var lines: [String] = []
        if s.hasGPS, let lat = s.latitude, let lon = s.longitude {
            lines.append(String(format: "GPS 坐标：%.5f, %.5f", lat, lon))
        }
        if let model = s.deviceModel {
            lines.append("拍摄设备：\(model)")
        }
        if let date = s.capturedAt {
            lines.append("拍摄时间：\(date)")
        }
        if let software = s.software {
            lines.append("处理软件：\(software)")
        }
        lines.append("导出/保存/分享时会自动彻底清除以上所有信息。")
        return lines.joined(separator: "\n")
    }
}
