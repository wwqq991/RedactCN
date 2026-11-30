import SwiftUI

struct RedactionCanvasView: View {
    let originalImage: UIImage
    let previewImage: UIImage
    let regions: [DetectedRegion]
    let showOutlines: Bool
    let isDrawingManualBox: Bool
    let onToggleRegion: (UUID) -> Void
    let onAddManualRegion: (CGRect) -> Void

    @State private var isComparingOriginal = false
    @State private var dragStart: CGPoint?
    @State private var dragCurrent: CGPoint?

    var body: some View {
        GeometryReader { geometry in
            let imageFrame = aspectFitFrame(
                imageSize: originalImage.size,
                in: geometry.size
            )

            ZStack(alignment: .topLeading) {
                Color.clear

                Image(uiImage: isComparingOriginal ? originalImage : previewImage)
                    .resizable()
                    .frame(width: imageFrame.width, height: imageFrame.height)
                    .position(x: imageFrame.midX, y: imageFrame.midY)

                // Interactive region outlines (oriented quads)
                if showOutlines && !isComparingOriginal {
                    ForEach(regions) { region in
                        let shape = QuadShape(quad: region.quad, imageFrame: imageFrame)
                        shape
                            .fill(region.isEnabled ? Color.clear : Color.secondary.opacity(0.14))
                            .overlay(
                                shape.stroke(
                                    region.isEnabled ? Color.green : Color.secondary.opacity(0.75),
                                    style: StrokeStyle(
                                        lineWidth: region.isEnabled ? 1.8 : 1.2,
                                        lineJoin: .round,
                                        dash: region.isEnabled ? [] : [4, 3]
                                    )
                                )
                            )
                            .contentShape(shape)
                            .onTapGesture {
                                guard !isDrawingManualBox else { return }
                                onToggleRegion(region.id)
                            }
                    }
                }

                // Live manual drag box
                if let draft = currentDraftRect(in: imageFrame) {
                    Rectangle()
                        .fill(Color.accentColor.opacity(0.22))
                        .overlay(
                            Rectangle()
                                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                        )
                        .frame(width: draft.width, height: draft.height)
                        .position(x: draft.midX, y: draft.midY)
                }

                // Compare badge
                if isComparingOriginal {
                    Text("原图对比")
                        .font(.caption.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.ultraThinMaterial, in: Capsule())
                        .position(x: geometry.size.width / 2, y: max(20, imageFrame.minY + 20))
                }
            }
            .contentShape(Rectangle())
            .gesture(
                isDrawingManualBox
                    ? AnyGesture(manualDrawGesture(in: imageFrame).map { _ in () })
                    : AnyGesture(comparePressGesture.map { _ in () })
            )
        }
    }

    private var comparePressGesture: some Gesture {
        LongPressGesture(minimumDuration: 0.25)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .onChanged { value in
                switch value {
                case .second(true, _):
                    isComparingOriginal = true
                default:
                    break
                }
            }
            .onEnded { _ in
                isComparingOriginal = false
            }
    }

    private func manualDrawGesture(in imageFrame: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .local)
            .onChanged { value in
                if dragStart == nil {
                    dragStart = clamp(value.startLocation, to: imageFrame)
                }
                dragCurrent = clamp(value.location, to: imageFrame)
            }
            .onEnded { _ in
                defer {
                    dragStart = nil
                    dragCurrent = nil
                }
                guard let draft = currentDraftRect(in: imageFrame), imageFrame.width > 0, imageFrame.height > 0 else {
                    return
                }
                let normalized = CGRect(
                    x: (draft.minX - imageFrame.minX) / imageFrame.width,
                    y: (draft.minY - imageFrame.minY) / imageFrame.height,
                    width: draft.width / imageFrame.width,
                    height: draft.height / imageFrame.height
                )
                onAddManualRegion(normalized)
            }
    }

    private func currentDraftRect(in imageFrame: CGRect) -> CGRect? {
        guard let start = dragStart, let current = dragCurrent else { return nil }
        let minX = min(start.x, current.x)
        let minY = min(start.y, current.y)
        let width = abs(current.x - start.x)
        let height = abs(current.y - start.y)
        let rect = CGRect(x: minX, y: minY, width: width, height: height).intersection(imageFrame)
        return rect.isNull ? nil : rect
    }

    private func clamp(_ point: CGPoint, to rect: CGRect) -> CGPoint {
        CGPoint(
            x: min(max(point.x, rect.minX), rect.maxX),
            y: min(max(point.y, rect.minY), rect.maxY)
        )
    }

    private func aspectFitFrame(imageSize: CGSize, in containerSize: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, containerSize.width > 0, containerSize.height > 0 else {
            return .zero
        }
        let scale = min(containerSize.width / imageSize.width, containerSize.height / imageSize.height)
        let width = imageSize.width * scale
        let height = imageSize.height * scale
        let originX = (containerSize.width - width) / 2
        let originY = (containerSize.height - height) / 2
        return CGRect(x: originX, y: originY, width: width, height: height)
    }
}

private struct QuadShape: Shape {
    let quad: NormalizedQuad
    let imageFrame: CGRect

    func path(in rect: CGRect) -> Path {
        func mapPoint(_ p: CGPoint) -> CGPoint {
            CGPoint(
                x: imageFrame.minX + p.x * imageFrame.width,
                y: imageFrame.minY + p.y * imageFrame.height
            )
        }
        var path = Path()
        path.move(to: mapPoint(quad.topLeft))
        path.addLine(to: mapPoint(quad.topRight))
        path.addLine(to: mapPoint(quad.bottomRight))
        path.addLine(to: mapPoint(quad.bottomLeft))
        path.closeSubpath()
        return path
    }
}
