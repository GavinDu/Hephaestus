import CoreGraphics
import Foundation
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import Hephaestus

/// GET /v1/genres, which names the ways to play and looks on a remix.
@MainActor
struct CreateGenreStylePickerTests {
    // Shape produced by the Go backend's GET /v1/genres.
    private let catalogJSON = """
    {
      "default_genre": "falling",
      "genres": [
        {"id": "falling", "name": "Falling things", "summary": "Things fall; catch or dodge them.",
         "controls": ["drag", "tap"], "styles": ["drawn", "sticker", "pixel"],
         "mechanics": [{"id": "catch", "roles": "goodies", "play": "catch the goodies"}]},
        {"id": "tap", "name": "Tap", "summary": "Tap things as they drift by.",
         "controls": ["tap"], "styles": ["drawn", "sticker", "neon", "future"],
         "mechanics": [{"id": "pop", "roles": "goodies", "play": "tap the goodies"}]}
      ],
      "styles": [
        {"id": "drawn", "name": "As drawn", "summary": "Your art exactly as drawn."},
        {"id": "sticker", "name": "Sticker", "summary": "Flat bright tones."},
        {"id": "pixel", "name": "Pixel", "summary": "Chunky pixels."},
        {"id": "neon", "name": "Neon", "summary": "Glowing tubes."}
      ]
    }
    """

    private func catalog() throws -> GenreCatalog {
        try JSONDecoder().decode(GenreCatalog.self, from: Data(catalogJSON.utf8))
    }

    @Test func decodesBackendCatalogAndListsSuitedStylesBestFirst() throws {
        let c = try catalog()
        #expect(c.genres.map(\.id) == ["falling", "tap"])
        #expect(c.defaultGenre?.id == "falling")
        #expect(c.styles(for: nil).map(\.id) == ["drawn", "sticker", "pixel"])
        // An unknown style id from a newer backend is skipped, not shown blank.
        #expect(c.styles(for: "tap").map(\.id) == ["drawn", "sticker", "neon"])
    }

    @Test func genreAndStyleAreOmittedWhenUnset() throws {
        let body = BackendAPI.CreateGameBody(
            ingest_id: "a1", elements: [], intent: "x", genre: "tap", style: "neon")
        let json = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(body)) as? [String: Any])
        #expect(json["genre"] as? String == "tap")
        #expect(json["style"] as? String == "neon")

        let plain = BackendAPI.CreateGameBody(ingest_id: "a1", elements: [], intent: "x")
        let plainJSON = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(plain)) as? [String: Any])
        #expect(plainJSON["genre"] == nil)
        #expect(plainJSON["style"] == nil)
        #expect(plainJSON["auto_confirm"] as? Bool == true)
    }
}

/// On-device preparation of what the creator picked: a video's sharpest
/// frame and the photo's subject lifted out of its background.
@MainActor
struct CreateSourcePreparationTests {
    @Test func videosAreRecognisedByContentType() {
        #expect(CreateSourceKind.from(contentTypes: [.movie]) == .video)
        #expect(CreateSourceKind.from(contentTypes: [.quickTimeMovie]) == .video)
        #expect(CreateSourceKind.from(contentTypes: [.mpeg4Movie, .jpeg]) == .video)
        #expect(CreateSourceKind.from(contentTypes: [.heic, .jpeg]) == .image)
        #expect(CreateSourceKind.from(contentTypes: []) == .image)
    }

    @Test func framesAreSampledAwayFromTheEnds() {
        let times = VideoKeyframePicker.sampleTimes(duration: 10, count: 5)
        #expect(times.count == 5)
        #expect(abs(times[0] - 0.5) < 1e-9)
        #expect(abs(times[4] - 9.5) < 1e-9)
        #expect(VideoKeyframePicker.sampleTimes(duration: 0).isEmpty)
        #expect(VideoKeyframePicker.sampleTimes(duration: 4, count: 1) == [2])
    }

    private func checkerboard(_ w: Int, _ h: Int, cell: Int) -> [UInt8] {
        (0..<(w * h)).map { i in ((i % w) / cell + (i / w) / cell) % 2 == 0 ? 0 : 255 }
    }

    private func blurred(_ px: [UInt8], _ w: Int, _ h: Int, radius r: Int) -> [UInt8] {
        var out = px
        for y in 0..<h {
            for x in 0..<w {
                var sum = 0, n = 0
                for dy in -r...r {
                    for dx in -r...r {
                        let xx = min(max(x + dx, 0), w - 1), yy = min(max(y + dy, 0), h - 1)
                        sum += Int(px[yy * w + xx]); n += 1
                    }
                }
                out[y * w + x] = UInt8(sum / n)
            }
        }
        return out
    }

    @Test func sharpFramesScoreAboveBlurredAndFlatOnes() {
        let w = 48, h = 32
        let sharp = checkerboard(w, h, cell: 4)
        let soft = blurred(sharp, w, h, radius: 3)
        let flat = [UInt8](repeating: 128, count: w * h)
        let sSharp = VideoKeyframePicker.sharpness(gray: sharp, width: w, height: h)
        let sSoft = VideoKeyframePicker.sharpness(gray: soft, width: w, height: h)
        let sFlat = VideoKeyframePicker.sharpness(gray: flat, width: w, height: h)
        #expect(sSharp > sSoft)
        #expect(sSoft > sFlat)
        #expect(sFlat == 0)
    }

    @Test func theSharpestFrameWinsAndTiesGoToTheMiddle() {
        #expect(VideoKeyframePicker.bestIndex(scores: [1, 5, 2]) == 1)
        #expect(VideoKeyframePicker.bestIndex(scores: [9, 1, 9, 1, 9]) == 2)
        #expect(VideoKeyframePicker.bestIndex(scores: [0, 0, 0]) == 1)
        #expect(VideoKeyframePicker.bestIndex(scores: []) == nil)
    }

    @Test func aDrawnRasterIsScoredThroughCoreGraphics() throws {
        let w = 64, h = 64
        let px = checkerboard(w, h, cell: 8)
        let provider = try #require(CGDataProvider(data: Data(px) as CFData))
        let image = try #require(CGImage(
            width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: w,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let raster = try #require(VideoKeyframePicker.grayRaster(image))
        #expect(raster.width == 64 && raster.height == 64)
        #expect(VideoKeyframePicker.sharpness(gray: raster.pixels, width: raster.width, height: raster.height) > 0)
    }

    @Test func subjectCutoutIsOfferedOnlyWhenItHelps() {
        #expect(!SubjectCutoutPolicy.shouldOffer(subjectFraction: 0.01))
        #expect(SubjectCutoutPolicy.shouldOffer(subjectFraction: 0.2))
        #expect(SubjectCutoutPolicy.shouldOffer(subjectFraction: 0.85))
        #expect(!SubjectCutoutPolicy.shouldOffer(subjectFraction: 0.95))
    }

    @Test func cutoutCropKeepsAMarginInsideThePicture() {
        let bounds = CGRect(x: 0, y: 0, width: 200, height: 100)
        let crop = SubjectCutoutPolicy.paddedCrop(CGRect(x: 50, y: 20, width: 100, height: 50), in: bounds)
        #expect(crop == CGRect(x: 44, y: 14, width: 112, height: 62))
        let edge = SubjectCutoutPolicy.paddedCrop(CGRect(x: 0, y: 0, width: 100, height: 100), in: bounds)
        #expect(edge.minX == 0 && edge.minY == 0 && edge.maxY == 100)
    }

    @Test func maskStatsFindTheSubjectBoxAndShare() {
        // A 10x10 mask with a 4x2 subject at (3, 5).
        let stats = MaskStats.measure(width: 10, height: 10) { x, y in
            (3...6).contains(x) && (5...6).contains(y) ? 1 : 0
        }
        #expect(stats.box == CGRect(x: 3, y: 5, width: 4, height: 2))
        #expect(abs(stats.fraction - 0.08) < 1e-9)
        let empty = MaskStats.measure(width: 4, height: 4) { _, _ in 0.2 }
        #expect(empty.fraction == 0)
    }

    @Test func aHugePhotoIsKeptSmallAndUpright() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 4000, height: 3000), format: format).image {
            UIColor(red: 0.1, green: 0.3, blue: 0.9, alpha: 1).setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 4000, height: 3000))
        }
        let sideways = UIImage(cgImage: try #require(photo.cgImage), scale: 1, orientation: .right)
        let file = try #require(sideways.jpegData(compressionQuality: 0.8))
        let loaded = try #require(CreateSourceImage.load(file))
        #expect(loaded.width == 1920 && loaded.height == 2560)

        // Vision may be missing on a simulator; the rest never depends on it.
        let prepared = try #require(PreparedSource.make(from: loaded))
        // More of it is kept for a place than for anything else.
        #expect(UIImage(data: prepared.jpeg)?.size == CGSize(width: 1200, height: 1600))
        #expect(prepared.placeJPEG.flatMap(UIImage.init(data:))?.size == CGSize(width: 1920, height: 2560))
        #expect(max(prepared.preview.width, prepared.preview.height) == 480)
        let color = try #require(prepared.signals.color)
        #expect(color.blue > 0.8 && color.red < 0.2)
        #expect(CreatePicture(prepared, isVideo: true)?.isVideo == true)
        #expect(CreateSourceImage.load(Data("not a picture".utf8)) == nil)
    }

    @Test func aCutoutIsSentSeeThroughOrOnWhite() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let shape = UIGraphicsImageRenderer(size: CGSize(width: 900, height: 600), format: format).image {
            UIColor.orange.setFill()
            $0.fill(CGRect(x: 300, y: 200, width: 300, height: 200))
        }
        let cutout = SubjectCutout(image: shape, subjectFraction: 0.1)
        let png = try #require(cutout.png), jpeg = try #require(cutout.jpeg)
        #expect(png.starts(with: [0x89, 0x50, 0x4E, 0x47]) && jpeg.starts(with: [0xFF, 0xD8]))
        let small = try #require(UIImage(data: png)?.cgImage)
        #expect(small.width == 512 && small.height == 341)
        let white = try #require(UIImage(data: jpeg)?.cgImage.flatMap(CreateAssetReader.averageColor))
        #expect(white.red > 0.9 && white.blue > 0.8)
    }
}
