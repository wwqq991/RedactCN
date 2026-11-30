import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import UIKit
import Vision

enum PrivacyDetector {
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    private struct PatternRule {
        let category: PrivacyCategory
        let regex: NSRegularExpression
        /// Capture group index to mask (0 = full match, 1 = mask only sensitive value after a label).
        let targetGroup: Int
        let validator: ((String) -> Bool)?
    }

    private static let textRules: [PatternRule] = {
        let specs: [(PrivacyCategory, String, Int, ((String) -> Bool)?)] = [
            // 1. 中国大陆手机号（含 +86 / 空格 / 连字符）
            (.phone, #"(?<!\d)(?:\+?86[-\s]?)?1[3-9]\d[-\s]?\d{4}[-\s]?\d{4}(?!\d)"#, 0, nil),
            // 1b. 中国大陆区号座机（如 010-88886666, 0755-88888888）
            (.phone, #"(?<!\d)0(?:10|2[0-57-9]|[3-9]\d{2})[-\s]\d{7,8}(?!\d)"#, 0, nil),

            // 2. 中国大陆 18 位身份证号（带 GB 11643-1999 校验码校验）
            (.idCard, #"(?<!\d)[1-9]\d{5}(?:19|20)\d{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])\d{3}[0-9Xx](?![0-9Xx])"#, 0, isValidChineseIDCard),
            // 2b. 护照 / 港澳台通行证（带标签触发防误杀）
            (.idCard, #"(?:护照号?|通行证号?|证件号(?:码)?|身份证号?)[:：\s]*([A-Za-z0-9]{7,18})"#, 1, nil),

            // 3. 中国大陆车牌号（蓝牌/黄牌 7 位、新能源绿牌 8 位、港澳两地牌）
            (.licensePlate, #"[京津沪渝冀豫云辽黑湘皖鲁新苏浙赣鄂桂甘晋蒙陕吉闽贵粤青藏川宁琼][A-Z][·•\-\s]?(?:[DF][A-HJ-NP-Z0-9]{5}|[A-HJ-NP-Z0-9]{5}[DF]|[A-HJ-NP-Z0-9]{5}|[A-HJ-NP-Z0-9]{4}[挂学警港澳])"#, 0, nil),

            // 4. 微信 / QQ / 支付宝账号
            (.socialAccount, #"(?<![A-Za-z0-9_])wxid_[A-Za-z0-9_-]{6,24}(?![A-Za-z0-9_])"#, 0, nil),
            (.socialAccount, #"(?:微信号?|微信ID|VX|vx|WeChat)[:：\s]*([A-Za-z][-_A-Za-z0-9]{5,19})"#, 1, nil),
            (.socialAccount, #"(?:QQ|qq|扣扣)(?:号|号码)?[:：\s]*([1-9]\d{4,10})(?!\d)"#, 1, nil),
            (.socialAccount, #"(?:支付宝|Alipay)(?:账号|账户)?[:：\s]*([A-Za-z0-9._%+-@*]{4,32})"#, 1, nil),

            // 5. 国内详细地址与门牌号
            (.chinaAddress, #"(?:收货地址|收件地址|寄件地址|详细地址|家庭住址|联系地址|配送地址|住址|地址)[:：\s]*([\u4e00-\u9fa5A-Za-z0-9\-·#（）()]{5,48})"#, 1, nil),
            (.chinaAddress, #"(?:[京津沪渝黑吉辽蒙冀晋陕甘宁青新鲁苏浙皖闽赣豫鄂湘粤桂琼川贵云藏]{1,3}(?:省|市|自治区))?(?:[\u4e00-\u9fa5]{2,7}(?:市|区|县|旗|镇|街道))[\u4e00-\u9fa5A-Za-z0-9\-]{2,32}(?:路|街|道|巷|弄|村|社区|花园|小区|广场|大厦|公寓|中心|号楼|栋|幢|座|单元|室|号)"#, 0, nil),
            (.chinaAddress, #"(?:\d{1,3}|[A-Za-z])(?:号楼|栋|幢|座)\s*(?:\d{1,2}单元\s*)?\d{2,5}(?:室|房|户)"#, 0, nil),

            // 6. 实名信息（快递单 / 车票 / 发票 / 挂号单等强上下文标签，仅遮挡姓名值）
            (.realName, #"(?:收件人|收货人|寄件人|发件人|乘车人|乘机人|旅客|持卡人|户名|开户人|联系人|就诊人|患者姓名|患者|购票人|姓名)[:：\s]*([\u4e00-\u9fa5·]{2,6})"#, 1, nil),

            // 7. 快递单号 & 交易/订单号
            (.expressOrder, #"(?<![A-Za-z0-9])(?:SF\d{13}|JD[A-Z0-9]{11,15}|YT\d{13}|ZT\d{12,14}|JT\d{13}|75\d{12}|78\d{12}|46\d{12})(?![A-Za-z0-9])"#, 0, nil),
            (.expressOrder, #"(?:快递单号|运单号|物流单号|订单号|订单编号|交易单号|商户单号|支付单号|单号)[:：\s]*([A-Za-z0-9\-]{8,32})"#, 1, nil),

            // 8. 银行卡号（Luhn 校验 + 4 位分组/银联 Visa Master 反光容错）& 统一社会信用代码
            (.bankCard, #"(?<!\d)(?:\d{4}[-\s]?){3}\d{4,7}(?!\d)"#, 0, isLikelyBankCard),
            (.bankCard, #"(?<![A-Z0-9])[159Y][1239][0-9]{6}[0-9A-HJ-NPQRTUWXY]{10}(?![A-Z0-9])"#, 0, nil),

            // 9. 邮箱
            (.email, #"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#, 0, nil),

            // 10. IPv4 地址
            (.ipAddress, #"(?<!\d)(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)(?!\d)"#, 0, nil),

            // 11. 常见 API Key / Token
            (.secretToken, #"(?:sk-[A-Za-z0-9_-]{16,}|gh[pousr]_[A-Za-z0-9]{20,}|AKIA[0-9A-Z]{16}|LTAI[0-9A-Za-z]{12,}|Bearer\s+[A-Za-z0-9._-]{16,}|AIza[0-9A-Za-z_-]{25,})"#, 0, nil)
        ]

        return specs.compactMap { category, pattern, targetGroup, validator in
            guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
                return nil
            }
            return PatternRule(category: category, regex: regex, targetGroup: targetGroup, validator: validator)
        }
    }()

    static func detect(in image: UIImage, options: DetectionOptions) async -> [DetectedRegion] {
        let normalized = image.normalizedUpOrientation()
        guard let cgImage = normalized.cgImage else { return [] }

        return await Task.detached(priority: .userInitiated) {
            performDetection(cgImage: cgImage, options: options)
        }.value
    }

    private static func performDetection(cgImage: CGImage, options: DetectionOptions) -> [DetectedRegion] {
        var results: [DetectedRegion] = []
        var requests: [VNRequest] = []

        let needsTextOCR = options.enabledCategories.contains(where: \.isTextBased)

        let textRequest = makeTextRequest()
        if needsTextOCR {
            requests.append(textRequest)
        }

        let faceRequest = VNDetectFaceRectanglesRequest()
        if options.enabledCategories.contains(.face) {
            requests.append(faceRequest)
        }

        let barcodeRequest = VNDetectBarcodesRequest()
        if options.enabledCategories.contains(.barcode) {
            requests.append(barcodeRequest)
        }

        guard !requests.isEmpty else { return [] }

        // Pass 1: Original image
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        do {
            try handler.perform(requests)
        } catch {
            return []
        }

        if needsTextOCR, let observations = textRequest.results {
            results.append(contentsOf: extractSensitiveTextRegions(from: observations, options: options))
        }

        if options.enabledCategories.contains(.face), let faces = faceRequest.results {
            for face in faces {
                let quad = convertVisionRect(face.boundingBox).expanded(padWidth: 0.015, padHeight: 0.02)
                results.append(DetectedRegion(category: .face, quad: quad))
            }
        }

        if options.enabledCategories.contains(.barcode), let barcodes = barcodeRequest.results {
            for code in barcodes {
                let quad = convertVisionQuad(code).expanded(padWidth: 0.01, padHeight: 0.01)
                results.append(DetectedRegion(category: .barcode, quad: quad))
            }
        }

        // Pass 2: Glare-resistant enhanced image (recovers glossy card / embossed digits under reflection)
        if needsTextOCR, let enhancedImage = makeGlareReducedCGImage(from: cgImage) {
            let enhancedTextRequest = makeTextRequest()
            let enhancedHandler = VNImageRequestHandler(cgImage: enhancedImage, orientation: .up, options: [:])
            if (try? enhancedHandler.perform([enhancedTextRequest])) != nil,
               let observations = enhancedTextRequest.results {
                results.append(contentsOf: extractSensitiveTextRegions(from: observations, options: options))
            }
        }

        return deduplicate(results)
    }

    private static func makeTextRequest() -> VNRecognizeTextRequest {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
        request.minimumTextHeight = 0.012
        return request
    }

    /// Suppresses specular highlights on glossy cards and boosts local contrast + edge clarity for OCR.
    private static func makeGlareReducedCGImage(from cgImage: CGImage) -> CGImage? {
        let input = CIImage(cgImage: cgImage)

        let highlightShadow = CIFilter.highlightShadowAdjust()
        highlightShadow.inputImage = input
        highlightShadow.highlightAmount = 0.25
        highlightShadow.shadowAmount = 0.35

        guard let step1 = highlightShadow.outputImage else { return nil }

        let colorControls = CIFilter.colorControls()
        colorControls.inputImage = step1
        colorControls.saturation = 0.0
        colorControls.contrast = 1.45
        colorControls.brightness = -0.02

        guard let step2 = colorControls.outputImage else { return nil }

        let sharpen = CIFilter.unsharpMask()
        sharpen.inputImage = step2
        sharpen.radius = 2.0
        sharpen.intensity = 0.85

        guard let output = sharpen.outputImage?.cropped(to: input.extent) else { return nil }
        return ciContext.createCGImage(output, from: input.extent)
    }

    private static func extractSensitiveTextRegions(
        from observations: [VNRecognizedTextObservation],
        options: DetectionOptions
    ) -> [DetectedRegion] {
        var regions: [DetectedRegion] = []
        let activeRules = textRules.filter { options.enabledCategories.contains($0.category) }
        let keywords = options.enabledCategories.contains(.customKeyword)
            ? options.customKeywords.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            : []

        for observation in observations {
            guard let candidate = observation.topCandidates(1).first else { continue }
            let text = candidate.string
            let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)

            // Built-in regex patterns
            for rule in activeRules {
                let matches = rule.regex.matches(in: text, options: [], range: nsRange)
                for match in matches {
                    let groupIndex = (rule.targetGroup < match.numberOfRanges && match.range(at: rule.targetGroup).location != NSNotFound)
                        ? rule.targetGroup
                        : 0
                    let targetNSRange = match.range(at: groupIndex)
                    guard let swiftRange = Range(targetNSRange, in: text) else { continue }
                    let matchedString = String(text[swiftRange])

                    if let validator = rule.validator, !validator(matchedString) {
                        continue
                    }

                    let quad = orientedQuad(for: swiftRange, candidate: candidate, fallback: observation)
                    regions.append(
                        DetectedRegion(
                            category: rule.category,
                            quad: quad,
                            matchedText: matchedString
                        )
                    )
                }
            }

            // Custom user keywords (case-insensitive)
            for keyword in keywords {
                var searchStart = text.startIndex
                while searchStart < text.endIndex,
                      let foundRange = text.range(
                        of: keyword,
                        options: [.caseInsensitive, .diacriticInsensitive],
                        range: searchStart..<text.endIndex
                      ) {
                    let quad = orientedQuad(for: foundRange, candidate: candidate, fallback: observation)
                    regions.append(
                        DetectedRegion(
                            category: .customKeyword,
                            quad: quad,
                            matchedText: String(text[foundRange])
                        )
                    )
                    searchStart = foundRange.upperBound
                }
            }
        }

        return regions
    }

    // MARK: - Validators

    /// GB 11643-1999 18-digit Chinese Resident ID checksum validation.
    private static func isValidChineseIDCard(_ raw: String) -> Bool {
        let chars = Array(raw.uppercased())
        guard chars.count == 18 else { return false }
        let weights = [7, 9, 10, 5, 8, 4, 2, 1, 6, 3, 7, 9, 10, 5, 8, 4, 2]
        let checkCodes: [Character] = ["1", "0", "X", "9", "8", "7", "6", "5", "4", "3", "2"]
        var sum = 0
        for i in 0..<17 {
            guard let digit = chars[i].wholeNumberValue else { return false }
            sum += digit * weights[i]
        }
        return chars[17] == checkCodes[sum % 11]
    }

    /// Bank card validator: passes Luhn OR standard 4-digit grouped card layout OR common BIN prefixes (62/4/5)
    /// so a single misread digit under card glare still gets safely redacted.
    private static func isLikelyBankCard(_ raw: String) -> Bool {
        let digits = raw.compactMap(\.wholeNumberValue)
        guard (16...19).contains(digits.count) else { return false }
        if isValidLuhn(digits) { return true }
        let hasCardGrouping = raw.contains(" ") || raw.contains("-")
        if hasCardGrouping { return true }
        let joined = digits.map(String.init).joined()
        return joined.hasPrefix("62") || joined.hasPrefix("4") || joined.hasPrefix("5")
    }

    private static func isValidLuhn(_ digits: [Int]) -> Bool {
        var sum = 0
        for (idx, digit) in digits.reversed().enumerated() {
            if idx % 2 == 1 {
                let doubled = digit * 2
                sum += doubled > 9 ? doubled - 9 : doubled
            } else {
                sum += digit
            }
        }
        return sum % 10 == 0
    }

    // MARK: - Geometry

    private static func orientedQuad(
        for range: Range<String.Index>,
        candidate: VNRecognizedText,
        fallback observation: VNRecognizedTextObservation
    ) -> NormalizedQuad {
        if let rectObs = try? candidate.boundingBox(for: range) {
            return convertVisionQuad(rectObs).expanded(padWidth: 0.006, padHeight: 0.004)
        }
        return convertVisionQuad(observation).expanded(padWidth: 0.006, padHeight: 0.004)
    }

    private static func convertVisionQuad(_ obs: VNRectangleObservation) -> NormalizedQuad {
        func flipY(_ p: CGPoint) -> CGPoint {
            CGPoint(x: min(max(p.x, 0), 1), y: min(max(1.0 - p.y, 0), 1))
        }
        return NormalizedQuad(
            topLeft: flipY(obs.topLeft),
            topRight: flipY(obs.topRight),
            bottomRight: flipY(obs.bottomRight),
            bottomLeft: flipY(obs.bottomLeft)
        )
    }

    private static func convertVisionRect(_ visionRect: CGRect) -> NormalizedQuad {
        let rect = CGRect(
            x: max(0, visionRect.origin.x),
            y: max(0, 1.0 - visionRect.origin.y - visionRect.height),
            width: min(1.0, visionRect.width),
            height: min(1.0, visionRect.height)
        )
        return NormalizedQuad(rect: rect)
    }

    private static func deduplicate(_ regions: [DetectedRegion]) -> [DetectedRegion] {
        var unique: [DetectedRegion] = []
        for region in regions {
            let isDuplicate = unique.contains { existing in
                let r1 = existing.normalizedRect
                let r2 = region.normalizedRect
                let inter = r1.intersection(r2)
                guard !inter.isNull else { return false }

                let interArea = inter.width * inter.height
                let minRectArea = min(r1.width * r1.height, r2.width * r2.height)
                let rectOverlap = minRectArea > 0 ? (interArea / minRectArea) : 0

                let c1 = existing.quad.center
                let c2 = region.quad.center
                let centerDist = hypot(c1.x - c2.x, c1.y - c2.y)
                let minSpan = min(max(r1.width, r1.height), max(r2.width, r2.height))

                return rectOverlap > 0.72 || (rectOverlap > 0.45 && centerDist < minSpan * 0.25)
            }
            if !isDuplicate {
                unique.append(region)
            }
        }
        return unique
    }
}
