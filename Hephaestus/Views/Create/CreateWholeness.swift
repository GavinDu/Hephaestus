import CoreGraphics
import Foundation
import UIKit
import Vision

/// Where a photo's own edge cut a subject off, and how much of it that is.
/// Read on the device from the cut-out's outline alone.
nonisolated struct CreateCut: Equatable, Sendable {
    struct Sides: OptionSet, Sendable {
        let rawValue: Int
        static let top = Sides(rawValue: 1)
        static let right = Sides(rawValue: 2)
        static let bottom = Sides(rawValue: 4)
        static let left = Sides(rawValue: 8)
    }

    /// The sides with a real cut. The tip of an ear is none.
    var sides: Sides = []
    /// How much is cut: 0 is whole, and more is worse.
    var missing = 0.0
    /// Whether anything at all goes on below the photo: one leg is a short
    /// cut, and still wants a shoe.
    var goesOnBelow = false

    static let none = CreateCut()

    /// The shortest cut that counts, as a share of the subject along that
    /// side. Anything shorter the game rounds off, and more of the top:
    /// that is mostly hair. The generator has the same limits.
    private static let least = 0.3
    private static let leastTop = 0.5

    /// `alpha` holds one byte a pixel, from the top left. A subject keeps a
    /// margin wherever its photo has one (`SubjectCutoutPolicy.paddedCrop`),
    /// so solid pixels on the very edge mean that the photo ended there.
    static func measure(alpha: [UInt8], width: Int, height: Int) -> CreateCut {
        guard width > 8, height > 8, alpha.count >= width * height else { return .none }
        func solid(_ x: Int, _ y: Int) -> Bool { alpha[y * width + x] >= 128 }
        var minX = width, maxX = -1, minY = height, maxY = -1
        for y in 0..<height {
            for x in 0..<width where solid(x, y) {
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX else { return .none }
        /// The share of the subject that touches a side. Something round
        /// touches it too, and is much wider a little way in.
        func share(_ length: Int, of size: Int, _ on: (_ i: Int, _ inward: Int) -> Bool) -> Double {
            let deep = max(3, size / 22)
            let edge = (0..<length).count { on($0, 0) || on($0, 1) }
            let inside = (0..<length).count { on($0, deep) }
            return Double(edge) < 0.5 * Double(inside) ? 0 : Double(edge) / Double(max(1, size))
        }
        let wide = maxX - minX + 1, tall = maxY - minY + 1
        let found: [(Sides, Double, Double)] = [
            (.top, share(width, of: wide) { solid($0, min(height - 1, $1)) }, leastTop),
            (.bottom, share(width, of: wide) { solid($0, max(0, height - 1 - $1)) }, least),
            (.left, share(height, of: tall) { solid(min(width - 1, $1), $0) }, least),
            (.right, share(height, of: tall) { solid(max(0, width - 1 - $1), $0) }, least),
        ]
        var out = CreateCut(goesOnBelow: found[1].1 > 0.05)
        for (side, share, limit) in found where share > limit {
            out.sides.insert(side)
            out.missing += share
        }
        return out
    }

    static func measure(_ image: CGImage) -> CreateCut {
        let scale = min(1, 220 / Double(max(image.width, image.height)))
        let width = max(1, Int(Double(image.width) * scale)), height = max(1, Int(Double(image.height) * scale))
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return .none }
        return measure(alpha: stride(from: 3, to: pixels.count, by: 4).map { pixels[$0] }, width: width, height: height)
    }
}

/// How much of a person a photo shows before it cuts them off. The game
/// draws the rest of them. It is one word: nothing about a face is kept or
/// sent.
nonisolated enum CreateFigure: String, CaseIterable, Sendable {
    case head, chest, waist, knees

    /// `below` is how far the photo goes on under a chin, in heights of the
    /// face. A whole person stands about nine of them below it.
    init(below: Double) {
        switch below {
        case ..<1: self = .head
        case ..<2.8: self = .chest
        case ..<5.2: self = .waist
        default: self = .knees
        }
    }

    /// Reads it from a photo whose subject was cut off at the bottom, at
    /// `edge` (0 at the top, 1 at the bottom). Nil for a group, since one
    /// body wouldn't do for them, and for somebody whose face doesn't show.
    /// `within` is where they are, when others are in the photo too.
    static func read(_ image: CGImage, edge: Double, within: CGRect? = nil) -> CreateFigure? {
        let request = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(cgImage: image, orientation: .up).perform([request])
        // Vision counts from the bottom.
        return read(faces: (request.results ?? []).filter {
            within?.contains(CGPoint(x: $0.boundingBox.midX, y: 1 - $0.boundingBox.midY)) ?? true
        }.map {
            (chin: 1 - Double($0.boundingBox.minY), height: Double($0.boundingBox.height))
        }, edge: edge)
    }

    static func read(faces: [(chin: Double, height: Double)], edge: Double) -> CreateFigure? {
        let faces = faces.sorted { $0.height > $1.height }
        guard let face = faces.first, face.height > 0, faces.dropFirst().allSatisfy({ $0.height < face.height * 0.5 }) else { return nil }
        return CreateFigure(below: max(0, edge - face.chin) / face.height)
    }
}

nonisolated extension SubjectCutout {
    /// A cut-off subject on a ground of its own, with each cut side on the
    /// picture's edge: the page never shows half of somebody in mid-air.
    static func tile(of image: UIImage, cut: CreateCut) -> UIImage? {
        guard !cut.sides.isEmpty, image.size.width > 0, image.size.height > 0 else { return nil }
        let side: CGFloat = 360, air = side * 0.08
        let left: CGFloat = cut.sides.contains(.left) ? 0 : air, right: CGFloat = cut.sides.contains(.right) ? 0 : air
        let top: CGFloat = cut.sides.contains(.top) ? 0 : air, bottom: CGFloat = cut.sides.contains(.bottom) ? 0 : air
        let room = CGRect(x: left, y: top, width: side - left - right, height: side - top - bottom)
        var scale = min(room.width / image.size.width, room.height / image.size.height)
        // Cut on two opposite sides, it has to reach both.
        if cut.sides.isSuperset(of: [.left, .right]) { scale = max(scale, side / image.size.width) }
        if cut.sides.isSuperset(of: [.top, .bottom]) { scale = max(scale, side / image.size.height) }
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        func place(_ low: Bool, _ high: Bool, _ start: CGFloat, _ length: CGFloat, _ own: CGFloat) -> CGFloat {
            low == high ? start + (length - own) / 2 : low ? 0 : side - own
        }
        let origin = CGPoint(
            x: place(cut.sides.contains(.left), cut.sides.contains(.right), room.minX, room.width, size.width),
            y: place(cut.sides.contains(.top), cut.sides.contains(.bottom), room.minY, room.height, size.height))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            UIColor(red: 0.78, green: 0.92, blue: 0.91, alpha: 1).setFill()
            UIRectFill(CGRect(x: 0, y: 0, width: side, height: side))
            image.draw(in: CGRect(origin: origin, size: size))
        }
    }
}

/// The whole view of somebody the creator gave the same name in two photos.
/// Only their own word says that it is the same one: nobody is recognized.
enum CreateStandIn {
    static func cutout(for picture: CreatePicture, among pictures: [CreatePicture]) -> SubjectCutout? {
        let name = CreateContentPolicy.cleaned(picture.caption).lowercased()
        guard picture.usesCutout, !name.isEmpty, picture.signals.cut.missing > 0 else { return nil }
        return pictures.first {
            $0.id != picture.id && $0.cutout != nil && $0.usesCutout && $0.signals.cut.missing == 0 &&
                CreateContentPolicy.cleaned($0.caption).lowercased() == name
        }?.cutout
    }
}
