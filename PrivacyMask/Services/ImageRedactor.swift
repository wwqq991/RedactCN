import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

extension UIImage {
    /// Draws the image into an upright bitmap so Vision, SwiftUI, and CoreGraphics share identical coordinates.
    func normalizedUpOrientation() -> UIImage {
        if imageOrientation == .up, cgImage != nil {
            return self
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false
        let pixelSize = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: pixelSize, format: format)
        return renderer.image { _ in
            self.draw(in: CGRect(origin: .zero, size: pixelSize))
        }
    }
}

enum ImageRedactor {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    static func render(
        image: UIImage,
        regions: [DetectedRegion],
        style: MaskStyle
    ) -> UIImage {
        let base = image.normalizedUpOrientation()
        let activeRegions = regions.filter(\.isEnabled)
        guard !activeRegions.isEmpty else { return base }

        let pixelWidth = CGFloat(base.cgImage?.width ?? Int(base.size.width * base.scale))
        let pixelHeight = CGFloat(base.cgImage?.height ?? Int(base.size.height * base.scale))
        let canvasSize = CGSize(width: pixelWidth, height: pixelHeight)

        let filteredOverlay: UIImage?
        switch style {
        case .solidBlack:
            filteredOverlay = nil
        case .pixelate:
            filteredOverlay = makePixelatedImage(from: base, canvasSize: canvasSize)
        case .blur:
            filteredOverlay = makeBlurredImage(from: base, canvasSize: canvasSize)
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = false

        let renderer = UIGraphicsImageRenderer(size: canvasSize, format: format)
        return renderer.image { context in
            let fullRect = CGRect(origin: .zero, size: canvasSize)
            base.draw(in: fullRect)

            let cgContext = context.cgContext
            for region in activeRegions {
                let p0 = CGPoint(x: region.quad.topLeft.x * canvasSize.width, y: region.quad.topLeft.y * canvasSize.height)
                let p1 = CGPoint(x: region.quad.topRight.x * canvasSize.width, y: region.quad.topRight.y * canvasSize.height)
                let p2 = CGPoint(x: region.quad.bottomRight.x * canvasSize.width, y: region.quad.bottomRight.y * canvasSize.height)
                let p3 = CGPoint(x: region.quad.bottomLeft.x * canvasSize.width, y: region.quad.bottomLeft.y * canvasSize.height)

                let widthSpan = hypot(p1.x - p0.x, p1.y - p0.y)
                let heightSpan = hypot(p3.x - p0.x, p3.y - p0.y)
                guard widthSpan >= 2, heightSpan >= 2 else { continue }

                let clipPath = UIBezierPath()
                clipPath.move(to: p0)
                clipPath.addLine(to: p1)
                clipPath.addLine(to: p2)
                clipPath.addLine(to: p3)
                clipPath.close()

                cgContext.saveGState()
                clipPath.addClip()

                switch style {
                case .solidBlack:
                    UIColor.black.setFill()
                    clipPath.fill()
                case .pixelate, .blur:
                    if let overlay = filteredOverlay {
                        overlay.draw(in: fullRect)
                    } else {
                        UIColor.black.setFill()
                        clipPath.fill()
                    }
                }

                cgContext.restoreGState()
            }
        }
    }

    private static func makePixelatedImage(from image: UIImage, canvasSize: CGSize) -> UIImage? {
        guard let cgImage = image.cgImage else { return nil }
        let ciImage = CIImage(cgImage: cgImage)
        let filter = CIFilter.pixellate()
        filter.inputImage = ciImage
        let blockScale = max(12.0, min(canvasSize.width, canvasSize.height) / 48.0)
        filter.scale = Float(blockScale)

        guard
            let output = filter.outputImage?.cropped(to: ciImage.extent),
            let rendered = ciContext.createCGImage(output, from: ciImage.extent)
        else {
            return nil
        }
        return UIImage(cgImage: rendered, scale: 1.0, orientation: .up)
    }

    private static func makeBlurredImage(from image: UIImage, canvasSize: CGSize) -> UIImage? {
        guard let cgImage = image.cgImage else { return nil }
        let ciImage = CIImage(cgImage: cgImage)
        let filter = CIFilter.gaussianBlur()
        filter.inputImage = ciImage.clampedToExtent()
        let radius = max(12.0, min(canvasSize.width, canvasSize.height) / 55.0)
        filter.radius = Float(radius)

        guard
            let output = filter.outputImage?.cropped(to: ciImage.extent),
            let rendered = ciContext.createCGImage(output, from: ciImage.extent)
        else {
            return nil
        }
        return UIImage(cgImage: rendered, scale: 1.0, orientation: .up)
    }
}
