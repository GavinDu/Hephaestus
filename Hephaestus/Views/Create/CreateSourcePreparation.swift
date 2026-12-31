import AVFoundation
import CoreGraphics
import CoreImage
import CoreMedia
import CoreVideo
import ImageIO
import CoreTransferable
import UIKit
import UniformTypeIdentifiers
import Vision

/// What the creator picked in the photo library.
enum CreateSourceKind: Equatable {
    case image
    case video

    /// A pick that can be loaded as a movie is a video; anything else is
    /// treated as an image (and fails cleanly if it does not decode).
    static func from(contentTypes: [UTType]) -> CreateSourceKind {
        contentTypes.contains { $0.conforms(to: .movie) } ? .video : .image
    }
}

/// A picked video, copied out of the photo library into a temporary file
/// that the app owns and deletes once its frame has been picked.
nonisolated struct CreatePickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent("create-\(UUID().uuidString).\(ext)")
            try FileManager.default.copyItem(at: received.file, to: dest)
            return CreatePickedMovie(url: dest)
        }
    }
}

// MARK: - Video keyframes

/// Picks the sharpest frame of a video, on device, so only one still is
/// uploaded. Frames are sampled evenly away from the ends (where phones
/// are still moving) and scored by the variance of a Laplacian over a
/// small grayscale copy: blur and motion lower it, crisp lines raise it.
nonisolated enum VideoKeyframePicker {
    static let sampleCount = 12
    static let scoreEdge = 160

    /// Evenly spaced times inside the middle 90% of the clip.
    static func sampleTimes(duration: Double, count: Int = sampleCount) -> [Double] {
        guard duration > 0, count > 0 else { return [] }
        if count == 1 { return [duration / 2] }
        let start = duration * 0.05, end = duration * 0.95
        let step = (end - start) / Double(count - 1)
        return (0..<count).map { start + Double($0) * step }
    }

    /// Variance of the 4-neighbour Laplacian over a grayscale raster.
    static func sharpness(gray: [UInt8], width: Int, height: Int) -> Double {
        guard width >= 3, height >= 3, gray.count >= width * height else { return 0 }
        var sum = 0.0, sumSq = 0.0, n = 0.0
        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) {
                let i = y * width + x
                let c = 4 * Double(gray[i])
                let lap = c - Double(gray[i - 1]) - Double(gray[i + 1])
                    - Double(gray[i - width]) - Double(gray[i + width])
                sum += lap
                sumSq += lap * lap
                n += 1
            }
        }
        let mean = sum / n
        return sumSq / n - mean * mean
    }

    /// The sharpest frame; on a tie (within 2%) the one nearest the middle
    /// of the clip, which is usually what the creator was filming.
    static func bestIndex(scores: [Double]) -> Int? {
        guard let top = scores.max(), top > 0 else { return scores.isEmpty ? nil : scores.count / 2 }
        let mid = Double(scores.count - 1) / 2
        return scores.indices
            .filter { scores[$0] >= top * 0.98 }
            .min { abs(Double($0) - mid) < abs(Double($1) - mid) }
    }

    /// Frames nearly as sharp as the best one, sharpest first.
    static func spareIndices(scores: [Double], best: Int, most: Int = 4) -> [Int] {
        guard scores.indices.contains(best), scores[best] > 0 else { return [] }
        return Array(scores.indices.filter { $0 != best && scores[$0] >= scores[best] * 0.6 }
            .sorted { scores[$0] > scores[$1] }.prefix(most))
    }

    /// Draws an image into a small grayscale raster for scoring.
    static func grayRaster(_ image: CGImage, maxEdge: Int = scoreEdge) -> (pixels: [UInt8], width: Int, height: Int)? {
        let scale = min(1, Double(maxEdge) / Double(max(image.width, image.height)))
        let w = max(3, Int(Double(image.width) * scale)), h = max(3, Int(Double(image.height) * scale))
        var pixels = [UInt8](repeating: 0, count: w * h)
        let drawn = pixels.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(
                data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return drawn ? (pixels, w, h) : nil
    }

    /// The sharpest frame of the video at `url`, upright and bounded, and
    /// one from near each end, the early one first, which help say what the
    /// video shows and which way things went. `spares`
    /// are other sharp ones, best first.
    static func pickFrames(from url: URL) async throws -> (best: CGImage, others: [CGImage], spares: [CGImage], taken: Date?)? {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0 else { return nil }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: CreateSourceImage.maxEdge, height: CreateSourceImage.maxEdge)
        let tolerance = CMTime(seconds: 0.1, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        var frames: [CGImage] = []
        var times: [CMTime] = []
        var scores: [Double] = []
        for t in sampleTimes(duration: duration) {
            try Task.checkCancellation()
            guard let sample = try? await generator.image(at: CMTime(seconds: t, preferredTimescale: 600)) else {
                continue
            }
            let frame = sample.image
            frames.append(frame)
            times.append(sample.actualTime)
            if let r = grayRaster(frame) {
                scores.append(sharpness(gray: r.pixels, width: r.width, height: r.height))
            } else {
                scores.append(0)
            }
        }
        guard let best = bestIndex(scores: scores) else { return nil }
        // The one that is used is taken again in full.
        generator.maximumSize = CGSize(width: CreateSourceImage.placeEdge, height: CreateSourceImage.placeEdge)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let full = try? await generator.image(at: times[best]).image
        let ends = frames.count > 1 ? [frames.count / 5, frames.count * 4 / 5] : []
        var taken: Date?
        if let made = try? await asset.load(.creationDate) { taken = (try? await made.load(.dateValue)) ?? nil }
        return (full ?? frames[best], ends.map { frames[$0] }, spareIndices(scores: scores, best: best).map { frames[$0] }, taken)
    }
}

// MARK: - Subject cutout

/// When to offer the lifted subject instead of the whole picture.
nonisolated enum SubjectCutoutPolicy {
    /// Offer a cutout only when the subject is a real part of the picture:
    /// not a speck, and not nearly the whole frame (a drawing that fills
    /// the paper gains nothing from it).
    static func shouldOffer(subjectFraction: Double) -> Bool {
        subjectFraction >= 0.03 && subjectFraction <= 0.85
    }

    /// The subject's box grown by a margin of its larger side, kept inside
    /// the picture, so its outline is never cut.
    static func paddedCrop(_ box: CGRect, in bounds: CGRect, margin: CGFloat = 0.06) -> CGRect {
        let pad = max(box.width, box.height) * margin
        return box.insetBy(dx: -pad, dy: -pad).intersection(bounds).integral
    }
}

/// How much of a mask is subject, and where it is (top-left origin).
nonisolated struct MaskStats: Equatable {
    var fraction: Double
    var box: CGRect

    /// `value(x, y)` is the mask in 0...1; above 0.5 counts as subject.
    static func measure(width: Int, height: Int, value: (Int, Int) -> Float) -> MaskStats {
        var count = 0
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width where value(x, y) > 0.5 {
                count += 1
                minX = min(minX, x); maxX = max(maxX, x)
                minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard count > 0, width > 0, height > 0 else { return MaskStats(fraction: 0, box: .zero) }
        return MaskStats(
            fraction: Double(count) / Double(width * height),
            box: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
        )
    }
}

/// The creator's subject lifted out of a photo, see-through around it and
/// cropped with a margin. Nothing but this still is uploaded.
nonisolated struct SubjectCutout {
    var image: UIImage
    var subjectFraction: Double
    /// How the page shows a subject that the photo cut off; nil for a whole
    /// one.
    var tile: UIImage? = nil

    /// The longest side a cutout is sent at: the generator draws no bigger.
    static let maxEdge: CGFloat = 512

    /// For a backend that keeps the outline as it is.
    var png: Data? { CreateSourceImage.redraw(image, maxEdge: Self.maxEdge, onWhite: false).pngData() }

    /// On plain white, which keeps an older backend's own background
    /// removal simple.
    var jpeg: Data? { CreateSourceImage.redraw(image, maxEdge: Self.maxEdge, onWhite: true).jpegData(compressionQuality: 0.9) }
}

/// Cuts a masked subject out of its picture. `CreateObjectFinder` says what
/// there is to cut.
nonisolated enum SubjectLifter {
    private static let context = CIContext()

    /// The subject alone, see-through around it, and where in the picture
    /// it was, from the top left. A margin is kept wherever the picture has
    /// one.
    static func cut(_ image: CGImage, mask: CVPixelBuffer, stats: MaskStats) -> (image: CGImage, crop: CGRect)? {
        let source = CIImage(cgImage: image)
        let extent = source.extent
        let clear = CIImage(color: .clear).cropped(to: extent)
        let maskImage = CIImage(cvPixelBuffer: mask)
        let blended = source.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: clear,
            kCIInputMaskImageKey: maskImage,
        ])
        // Mask stats are top-left origin; Core Image is bottom-left.
        let crop = SubjectCutoutPolicy.paddedCrop(
            stats.box, in: CGRect(x: 0, y: 0, width: extent.width, height: extent.height))
        let ciCrop = CGRect(x: crop.minX, y: extent.height - crop.maxY, width: crop.width, height: crop.height)
        return context.createCGImage(blended, from: ciCrop).map { ($0, crop) }
    }

    static func measure(_ buffer: CVPixelBuffer) -> MaskStats? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer)
        let row = CVPixelBufferGetBytesPerRow(buffer)
        switch CVPixelBufferGetPixelFormatType(buffer) {
        case kCVPixelFormatType_OneComponent32Float:
            return MaskStats.measure(width: w, height: h) { x, y in
                base.advanced(by: y * row).assumingMemoryBound(to: Float32.self)[x]
            }
        case kCVPixelFormatType_OneComponent8:
            return MaskStats.measure(width: w, height: h) { x, y in
                Float(base.advanced(by: y * row).assumingMemoryBound(to: UInt8.self)[x]) / 255
            }
        default:
            return nil
        }
    }
}

/// Upright, bounded copies of a picked picture.
nonisolated enum CreateSourceImage {
    /// The longest side a picture is read at: who is in it is found as well
    /// as in a larger one, and much faster.
    static let maxEdge: CGFloat = 1280
    /// The longest side kept of a picture for when it is a place. Behind play
    /// an upright strip of it fills the screen, which is a small part of a
    /// wide photo.
    static let placeEdge: CGFloat = 2560
    /// The longest side kept, and sent, of any other picture, and of places
    /// when there are too many to send in full.
    static let sentEdge: CGFloat = 1600
    /// The longest side shown on Create.
    static let previewEdge: CGFloat = 480

    /// Decodes no more of a photo than is kept: a full-size one takes about
    /// fifty megabytes of memory, and a creator can add ten.
    static func load(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: placeEdge,
        ]
        guard let small = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        // A see-through drawing goes on white, not black.
        return redraw(UIImage(cgImage: small), maxEdge: placeEdge, onWhite: true).cgImage
    }

    /// When a photo was taken, by the camera's own clock. It only puts the
    /// photos of one day in order, on the device, and is never sent.
    static func taken(_ data: Data) -> Date? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let all = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let exif = all[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let text = exif[kCGImagePropertyExifDateTimeOriginal] as? String else { return nil }
        return taken(text)
    }

    static func taken(_ text: String) -> Date? {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(identifier: "UTC")
        format.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return format.date(from: text)
    }

    static func redraw(_ image: UIImage, maxEdge: CGFloat, onWhite: Bool) -> UIImage {
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let scale = min(1, maxEdge / max(pixels.width, pixels.height, 1))
        let target = CGSize(width: max(1, (pixels.width * scale).rounded()),
                            height: max(1, (pixels.height * scale).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = onWhite
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            if onWhite {
                UIColor.white.setFill()
                UIRectFill(CGRect(origin: .zero, size: target))
            }
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }
}

/// Everything Create keeps of one picked photo or video, made on the
/// device and away from the main thread.
nonisolated struct PreparedSource: Sendable {
    /// Something else that is in it, cut out on its own.
    struct Part: Sendable {
        var jpeg: Data
        var preview: CGImage
        var cutout: CGImage
        var fraction: Double
        var tile: CGImage?
        var signals: CreateAssetSignals
    }

    var jpeg: Data
    /// A larger one for a place, when there is more to keep.
    var placeJPEG: Data?
    var preview: CGImage
    var cutout: CGImage?
    var cutoutFraction = 0.0
    var tile: CGImage?
    var signals: CreateAssetSignals
    /// What is in it besides its main subject, the most telling first.
    var parts: [Part] = []

    /// `others` are an early and a late frame of the same video. When its
    /// best frame cuts the subject off and a spare one shows more of it, that
    /// one is used.
    static func make(from full: CGImage, others: [CGImage] = [], spares: [CGImage] = [], taken: Date? = nil) -> PreparedSource? {
        // Everything is read in a smaller copy; only what is sent is `full`.
        let best = CreateSourceImage.redraw(UIImage(cgImage: full), maxEdge: CreateSourceImage.maxEdge, onWhite: true).cgImage ?? full
        var still = best, largest = full, found = offered(CreateObjectFinder.find(in: best, full: full))
        if let main = found.first, main.cut.missing > 0 {
            for spare in spares {
                let other = offered(CreateObjectFinder.find(in: spare, full: spare))
                guard let better = other.first, better.isPerson == main.isPerson else { continue }
                if better.cut.missing < found[0].cut.missing { (still, largest, found) = (spare, spare, other) }
                if found[0].cut.missing == 0 { break }
            }
        }
        if !others.isEmpty { found = CreateObjectFinder.follow(found, early: others.first, late: others.count > 1 ? others.last : nil) }

        let sent = CreateSourceImage.redraw(UIImage(cgImage: largest), maxEdge: CreateSourceImage.sentEdge, onWhite: true)
        guard let jpeg = sent.jpegData(compressionQuality: 0.85),
              let preview = CreateSourceImage.redraw(UIImage(cgImage: still), maxEdge: CreateSourceImage.previewEdge, onWhite: true).cgImage
        else { return nil }

        let photo = UUID(), size = CGSize(width: still.width, height: still.height)
        func spot(_ object: CreateObject) -> CreateSpot {
            // The longer side is 1, so that near is as near down as across.
            let unit = max(size.width, size.height, 1)
            let box = CGRect(x: object.box.minX * size.width / unit, y: object.box.minY * size.height / unit,
                             width: object.box.width * size.width / unit, height: object.box.height * size.height / unit)
            return CreateSpot(photo: photo, box: box, taken: taken,
                              heading: object.heading.map { CGVector(dx: $0.dx * size.width / unit, dy: $0.dy * size.height / unit) },
                              likeness: object.likeness)
        }
        var signals = CreateAssetReader.read(still, others: others, main: found.first, parts: Array(found.dropFirst()))
        signals.spot = found.first.map(spot) ?? CreateSpot(photo: photo, box: CGRect(x: 0, y: 0, width: 1, height: 1), taken: taken)
        if let main = found.first, main.cut.goesOnBelow, main.isPerson {
            signals.figure = CreateFigure.read(still, edge: main.box.maxY)
        }
        let cutout = found.first.map { small($0.image) }
        let isLarger = max(largest.width, largest.height) > Int(CreateSourceImage.sentEdge)
        return PreparedSource(
            jpeg: jpeg, placeJPEG: isLarger ? UIImage(cgImage: largest).jpegData(compressionQuality: 0.85) : nil, preview: preview,
            cutout: cutout, cutoutFraction: found.first?.fraction ?? 0,
            tile: cutout.flatMap { SubjectCutout.tile(of: UIImage(cgImage: $0), cut: found[0].cut)?.cgImage }, signals: signals,
            parts: found.dropFirst().compactMap { object in
                let image = small(object.image)
                guard let around = object.around, let jpeg = UIImage(cgImage: around).jpegData(compressionQuality: 0.85) else { return nil }
                var signals = object.signals
                signals.spot = spot(object)
                if object.isPerson, object.cut.goesOnBelow { signals.figure = CreateFigure.read(still, edge: object.box.maxY, within: object.box) }
                return Part(jpeg: jpeg, preview: around, cutout: image, fraction: object.fraction,
                            tile: SubjectCutout.tile(of: UIImage(cgImage: image), cut: object.cut)?.cgImage, signals: signals)
            })
    }

    private static func small(_ image: CGImage) -> CGImage {
        CreateSourceImage.redraw(UIImage(cgImage: image), maxEdge: SubjectCutout.maxEdge, onWhite: false).cgImage ?? image
    }

    /// Nothing is cut out of a photo that is nearly all one thing: a drawing
    /// that fills the paper gains nothing from it. Next to other things a
    /// smaller one counts too.
    private static func offered(_ found: [CreateObject]) -> [CreateObject] {
        guard let main = found.first else { return [] }
        if found.count == 1 { return SubjectCutoutPolicy.shouldOffer(subjectFraction: main.fraction) ? found : [] }
        return main.fraction <= 0.85 ? found : Array(found.dropFirst())
    }
}
