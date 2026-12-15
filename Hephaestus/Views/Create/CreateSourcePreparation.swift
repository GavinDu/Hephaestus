import AVFoundation
import CoreGraphics
import CoreImage
import CoreMedia
import CoreVideo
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

    /// The sharpest frame of the video at `url`, upright, at most 1600 px.
    static func pickFrame(from url: URL) async throws -> CGImage? {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0 else { return nil }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1600, height: 1600)
        let tolerance = CMTime(seconds: 0.1, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        var frames: [CGImage] = []
        var scores: [Double] = []
        for t in sampleTimes(duration: duration) {
            try Task.checkCancellation()
            guard let sample = try? await generator.image(at: CMTime(seconds: t, preferredTimescale: 600)) else {
                continue
            }
            let frame = sample.image
            frames.append(frame)
            if let r = grayRaster(frame) {
                scores.append(sharpness(gray: r.pixels, width: r.width, height: r.height))
            } else {
                scores.append(0)
            }
        }
        guard let best = bestIndex(scores: scores) else { return nil }
        return frames[best]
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

/// The creator's subject lifted out of a photo, on plain white, cropped
/// with a margin. White keeps the server's own background removal simple
/// and the subject's outline intact; nothing but this still is uploaded.
struct SubjectCutout {
    var image: UIImage
    var jpeg: Data
    var subjectFraction: Double
}

nonisolated enum SubjectLifter {
    /// Lifts the foreground subject with Vision. Returns nil when there is
    /// no subject, when the policy says it would not help, or when the
    /// device cannot run subject lifting (for example the simulator).
    static func lift(from image: CGImage) -> (image: CGImage, jpeg: Data, fraction: Double)? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up)
        do {
            try handler.perform([request])
        } catch {
            return nil
        }
        guard let observation = request.results?.first, !observation.allInstances.isEmpty,
              let mask = try? observation.generateScaledMaskForImage(
                forInstances: observation.allInstances, from: handler)
        else { return nil }

        guard let stats = measure(mask), SubjectCutoutPolicy.shouldOffer(subjectFraction: stats.fraction)
        else { return nil }

        let source = CIImage(cgImage: image)
        let extent = source.extent
        let white = CIImage(color: .white).cropped(to: extent)
        let maskImage = CIImage(cvPixelBuffer: mask)
        let blended = source.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: white,
            kCIInputMaskImageKey: maskImage,
        ])
        // Mask stats are top-left origin; Core Image is bottom-left.
        let crop = SubjectCutoutPolicy.paddedCrop(
            stats.box, in: CGRect(x: 0, y: 0, width: extent.width, height: extent.height))
        let ciCrop = CGRect(x: crop.minX, y: extent.height - crop.maxY, width: crop.width, height: crop.height)
        let context = CIContext()
        guard let out = context.createCGImage(blended, from: ciCrop),
              let jpeg = UIImage(cgImage: out).jpegData(compressionQuality: 0.9)
        else { return nil }
        return (out, jpeg, stats.fraction)
    }

    private static func measure(_ buffer: CVPixelBuffer) -> MaskStats? {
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

/// Upright, bounded copy of a picked picture, ready for Vision and upload.
enum CreateSourceImage {
    static let maxEdge: CGFloat = 2048

    static func upright(_ image: UIImage, maxEdge: CGFloat = maxEdge) -> CGImage? {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let scale = min(1, maxEdge / max(size.width, size.height))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let rendered = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            UIColor.white.setFill()
            UIRectFill(CGRect(origin: .zero, size: target))
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return rendered.cgImage
    }
}
