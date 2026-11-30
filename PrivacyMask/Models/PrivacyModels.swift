import Foundation
import CoreGraphics

enum PrivacyCategory: String, CaseIterable, Identifiable, Codable, Sendable {
    case phone
    case idCard
    case licensePlate
    case socialAccount
    case chinaAddress
    case realName
    case expressOrder
    case bankCard
    case email
    case ipAddress
    case secretToken
    case customKeyword
    case face
    case barcode
    case manual

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .phone: return "手机号/座机"
        case .idCard: return "身份证/证件号"
        case .licensePlate: return "中国车牌号"
        case .socialAccount: return "微信/QQ/支付宝"
        case .chinaAddress: return "详细地址/门牌"
        case .realName: return "收件人/姓名"
        case .expressOrder: return "快递/订单号"
        case .bankCard: return "银行卡/信用代码"
        case .email: return "邮箱"
        case .ipAddress: return "IP 地址"
        case .secretToken: return "密钥/Token"
        case .customKeyword: return "自定义敏感词"
        case .face: return "人脸"
        case .barcode: return "二维码/条形码"
        case .manual: return "手动打码"
        }
    }

    var systemImage: String {
        switch self {
        case .phone: return "phone.fill"
        case .idCard: return "person.text.rectangle.fill"
        case .licensePlate: return "car.fill"
        case .socialAccount: return "message.fill"
        case .chinaAddress: return "house.fill"
        case .realName: return "person.fill"
        case .expressOrder: return "shippingbox.fill"
        case .bankCard: return "creditcard.fill"
        case .email: return "envelope.fill"
        case .ipAddress: return "network"
        case .secretToken: return "key.fill"
        case .customKeyword: return "text.magnifyingglass"
        case .face: return "face.smiling.inverse"
        case .barcode: return "qrcode"
        case .manual: return "hand.draw.fill"
        }
    }

    static var autoDetectableCases: [PrivacyCategory] {
        allCases.filter { $0 != .manual }
    }

    var isTextBased: Bool {
        switch self {
        case .face, .barcode, .manual:
            return false
        default:
            return true
        }
    }
}

enum MaskStyle: String, CaseIterable, Identifiable, Sendable {
    case solidBlack
    case pixelate
    case blur

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .solidBlack: return "纯黑遮挡"
        case .pixelate: return "马赛克"
        case .blur: return "高斯模糊"
        }
    }

    var systemImage: String {
        switch self {
        case .solidBlack: return "rectangle.fill"
        case .pixelate: return "checkerboard.rectangle"
        case .blur: return "drop.fill"
        }
    }
}

enum ExportFormat: String, CaseIterable, Identifiable, Sendable {
    case jpeg
    case png

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .jpeg: return "JPEG（体积小）"
        case .png: return "PNG（无损）"
        }
    }

    var fileExtension: String {
        switch self {
        case .jpeg: return "jpg"
        case .png: return "png"
        }
    }
}

/// Top-left origin normalized quadrilateral in [0, 1] x [0, 1].
struct NormalizedQuad: Equatable, Sendable {
    var topLeft: CGPoint
    var topRight: CGPoint
    var bottomRight: CGPoint
    var bottomLeft: CGPoint

    init(topLeft: CGPoint, topRight: CGPoint, bottomRight: CGPoint, bottomLeft: CGPoint) {
        self.topLeft = topLeft
        self.topRight = topRight
        self.bottomRight = bottomRight
        self.bottomLeft = bottomLeft
    }

    init(rect: CGRect) {
        self.topLeft = CGPoint(x: rect.minX, y: rect.minY)
        self.topRight = CGPoint(x: rect.maxX, y: rect.minY)
        self.bottomRight = CGPoint(x: rect.maxX, y: rect.maxY)
        self.bottomLeft = CGPoint(x: rect.minX, y: rect.maxY)
    }

    var points: [CGPoint] {
        [topLeft, topRight, bottomRight, bottomLeft]
    }

    var boundingRect: CGRect {
        let xs = [topLeft.x, topRight.x, bottomRight.x, bottomLeft.x]
        let ys = [topLeft.y, topRight.y, bottomRight.y, bottomLeft.y]
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else {
            return .zero
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    var center: CGPoint {
        CGPoint(
            x: (topLeft.x + topRight.x + bottomRight.x + bottomLeft.x) / 4.0,
            y: (topLeft.y + topRight.y + bottomRight.y + bottomLeft.y) / 4.0
        )
    }

    /// Approximate area using the shoelace formula (works for tilted quads).
    var area: CGFloat {
        let pts = points
        var sum: CGFloat = 0
        for i in 0..<4 {
            let p1 = pts[i]
            let p2 = pts[(i + 1) % 4]
            sum += (p1.x * p2.y - p2.x * p1.y)
        }
        return abs(sum) * 0.5
    }

    /// Expands the quad along its own local width & height axes (preserves tilt angle).
    func expanded(padWidth: CGFloat, padHeight: CGFloat) -> NormalizedQuad {
        let topVec = CGPoint(x: topRight.x - topLeft.x, y: topRight.y - topLeft.y)
        let leftVec = CGPoint(x: bottomLeft.x - topLeft.x, y: bottomLeft.y - topLeft.y)

        let topLen = max(hypot(topVec.x, topVec.y), 1e-6)
        let leftLen = max(hypot(leftVec.x, leftVec.y), 1e-6)

        let ux = CGPoint(x: topVec.x / topLen, y: topVec.y / topLen)
        let uy = CGPoint(x: leftVec.x / leftLen, y: leftVec.y / leftLen)

        let dx = CGPoint(x: ux.x * padWidth, y: ux.y * padWidth)
        let dy = CGPoint(x: uy.x * padHeight, y: uy.y * padHeight)

        func clamp(_ p: CGPoint) -> CGPoint {
            CGPoint(x: min(max(p.x, 0), 1), y: min(max(p.y, 0), 1))
        }

        return NormalizedQuad(
            topLeft: clamp(CGPoint(x: topLeft.x - dx.x - dy.x, y: topLeft.y - dx.y - dy.y)),
            topRight: clamp(CGPoint(x: topRight.x + dx.x - dy.x, y: topRight.y + dx.y - dy.y)),
            bottomRight: clamp(CGPoint(x: bottomRight.x + dx.x + dy.x, y: bottomRight.y + dx.y + dy.y)),
            bottomLeft: clamp(CGPoint(x: bottomLeft.x - dx.x + dy.x, y: bottomLeft.y - dx.y + dy.y))
        )
    }
}

struct DetectedRegion: Identifiable, Equatable, Sendable {
    let id: UUID
    let category: PrivacyCategory
    /// Oriented normalized quadrilateral in [0, 1] x [0, 1] (top-left origin).
    let quad: NormalizedQuad
    let matchedText: String?
    var isEnabled: Bool

    var normalizedRect: CGRect {
        quad.boundingRect
    }

    init(
        id: UUID = UUID(),
        category: PrivacyCategory,
        quad: NormalizedQuad,
        matchedText: String? = nil,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.category = category
        self.quad = quad
        self.matchedText = matchedText
        self.isEnabled = isEnabled
    }

    init(
        id: UUID = UUID(),
        category: PrivacyCategory,
        normalizedRect: CGRect,
        matchedText: String? = nil,
        isEnabled: Bool = true
    ) {
        self.init(
            id: id,
            category: category,
            quad: NormalizedQuad(rect: normalizedRect),
            matchedText: matchedText,
            isEnabled: isEnabled
        )
    }
}

struct MetadataSummary: Equatable, Sendable {
    let hasGPS: Bool
    let latitude: Double?
    let longitude: Double?
    let deviceModel: String?
    let capturedAt: String?
    let software: String?
    let rawFieldCount: Int

    var hasAnySensitiveMetadata: Bool {
        hasGPS || deviceModel != nil || capturedAt != nil || software != nil || rawFieldCount > 0
    }

    static let empty = MetadataSummary(
        hasGPS: false,
        latitude: nil,
        longitude: nil,
        deviceModel: nil,
        capturedAt: nil,
        software: nil,
        rawFieldCount: 0
    )
}

struct DetectionOptions: Equatable, Sendable {
    var enabledCategories: Set<PrivacyCategory>
    var customKeywords: [String]

    static let defaultsKeyCategories = "PrivacyMask.enabledCategories.v2"
    static let defaultsKeyKeywords = "PrivacyMask.customKeywords"

    static var defaultOptions: DetectionOptions {
        DetectionOptions(
            enabledCategories: Set(PrivacyCategory.autoDetectableCases),
            customKeywords: []
        )
    }

    static func load() -> DetectionOptions {
        let defaults = UserDefaults.standard
        let categories: Set<PrivacyCategory>
        if let rawList = defaults.stringArray(forKey: defaultsKeyCategories) {
            categories = Set(rawList.compactMap { PrivacyCategory(rawValue: $0) })
        } else {
            categories = Set(PrivacyCategory.autoDetectableCases)
        }
        let keywords = defaults.stringArray(forKey: defaultsKeyKeywords) ?? []
        return DetectionOptions(enabledCategories: categories, customKeywords: keywords)
    }

    func save() {
        let defaults = UserDefaults.standard
        defaults.set(enabledCategories.map(\.rawValue), forKey: Self.defaultsKeyCategories)
        defaults.set(customKeywords, forKey: Self.defaultsKeyKeywords)
    }
}
