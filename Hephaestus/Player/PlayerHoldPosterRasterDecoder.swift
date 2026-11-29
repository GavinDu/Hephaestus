import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Isolated post-transport seam, not yet connected to SwiftUI's hold image.
/// These bounds constrain the admitted source and returned raster, not
/// ImageIO's internal transient allocations. Scheduling and lease ownership
/// are separate integration requirements.
@MainActor
enum PlayerHoldPosterRasterDecoder {
    static let maximumDisplayDimension = 2048
    static let maximumReturnedBytes = 32 * 1024 * 1024

    static func targetAllowed(_ maximumDimension: Int) -> Bool {
        (1...maximumDisplayDimension).contains(maximumDimension)
    }

    /// Division first avoids overflow even for hostile metadata. The actual
    /// row stride, including padding, counts against the returned-byte cap.
    static func outputAllowed(width: Int, height: Int, bytesPerRow: Int,
                              bitsPerPixel: Int, maximumDimension: Int) -> Bool {
        guard targetAllowed(maximumDimension),
              (1...maximumDimension).contains(width),
              (1...maximumDimension).contains(height),
              (1...64).contains(bitsPerPixel),
              bytesPerRow > 0,
              bytesPerRow >= (width * bitsPerPixel + 7) / 8 else { return false }
        return bytesPerRow <= maximumReturnedBytes / height
    }

    static func decode(_ encoded: Data, maximumDimension: Int) -> CGImage? {
        guard !Task.isCancelled, targetAllowed(maximumDimension),
              !encoded.isEmpty,
              encoded.count <= PlayerHoldPosterResponseBudget.maximumBytes else { return nil }

        let metadataOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(encoded as CFData, metadataOptions),
              let identifier = CGImageSourceGetType(source),
              [UTType.png.identifier, UTType.jpeg.identifier].contains(identifier as String),
              CGImageSourceGetCount(source) == 1,
              CGImageSourceGetStatus(source) == .statusComplete,
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, metadataOptions) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              PlayerHoldPosterResponseBudget.dimensionsAllowed(width: width, height: height),
              !Task.isCancelled else { return nil }

        // Ask ImageIO to decode a display-size thumbnail, not a full-resolution
        // UIImage. Honor EXIF orientation without retaining the full image.
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumDimension,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let raster = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary),
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
              outputAllowed(width: raster.width, height: raster.height,
                            bytesPerRow: raster.bytesPerRow, bitsPerPixel: raster.bitsPerPixel,
                            maximumDimension: maximumDimension),
              !Task.isCancelled else { return nil }
        return raster
    }
}
