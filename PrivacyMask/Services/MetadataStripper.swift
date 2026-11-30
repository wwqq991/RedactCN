import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

enum MetadataStripper {
    static func inspect(data: Data) -> MetadataSummary {
        guard
            let source = CGImageSourceCreateWithData(data as CFData, nil),
            let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else {
            return .empty
        }

        let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any]
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]

        var lat = gps?[kCGImagePropertyGPSLatitude] as? Double
        var lon = gps?[kCGImagePropertyGPSLongitude] as? Double
        if let latRef = gps?[kCGImagePropertyGPSLatitudeRef] as? String, latRef == "S", let v = lat {
            lat = -v
        }
        if let lonRef = gps?[kCGImagePropertyGPSLongitudeRef] as? String, lonRef == "W", let v = lon {
            lon = -v
        }

        let make = tiff?[kCGImagePropertyTIFFMake] as? String
        let model = tiff?[kCGImagePropertyTIFFModel] as? String
        let deviceModel: String? = {
            let parts = [make, model].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            return parts.isEmpty ? nil : parts.joined(separator: " ")
        }()

        let capturedAt = (exif?[kCGImagePropertyExifDateTimeOriginal] as? String)
            ?? (tiff?[kCGImagePropertyTIFFDateTime] as? String)
        let software = tiff?[kCGImagePropertyTIFFSoftware] as? String

        var count = 0
        if let gps { count += gps.count }
        if let tiff { count += tiff.count }
        if let exif { count += exif.count }
        if props[kCGImagePropertyMakerAppleDictionary] != nil { count += 1 }
        if props[kCGImagePropertyIPTCDictionary] != nil { count += 1 }

        return MetadataSummary(
            hasGPS: gps != nil && (lat != nil || lon != nil),
            latitude: lat,
            longitude: lon,
            deviceModel: deviceModel,
            capturedAt: capturedAt,
            software: software,
            rawFieldCount: count
        )
    }

    /// Re-encodes image pixels without EXIF, GPS, TIFF, IPTC, XMP, or embedded thumbnails.
    static func stripAndEncode(
        image: UIImage,
        format: ExportFormat,
        jpegQuality: CGFloat = 0.92
    ) -> Data? {
        let cleanImage = image.normalizedUpOrientation()
        guard let cgImage = cleanImage.cgImage else { return nil }

        let utType: CFString = (format == .png)
            ? UTType.png.identifier as CFString
            : UTType.jpeg.identifier as CFString

        let mutableData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(mutableData, utType, 1, nil) else {
            return nil
        }

        var options: [CFString: Any] = [
            kCGImagePropertyOrientation: 1
        ]
        if format == .jpeg {
            options[kCGImageDestinationLossyCompressionQuality] = jpegQuality
        }

        CGImageDestinationAddImage(destination, cgImage, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            return nil
        }
        return mutableData as Data
    }
}
