import CoreGraphics
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import Hephaestus

/// GET /v1/genres and the creator's picks on POST /v1/games.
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

    @Test func pickingAGenreKeepsASuitedStyleAndOtherwiseMovesToItsBest() throws {
        let c = try catalog()
        var s = GenreStyleSelection()
        s.pickStyle("sticker", in: c)
        s.pickGenre("tap", in: c)
        #expect(s.genreID == "tap")
        #expect(s.styleID == "sticker")

        var p = GenreStyleSelection()
        p.pickStyle("pixel", in: c)
        #expect(p.styleID == "pixel")
        p.pickGenre("tap", in: c)
        #expect(p.styleID == "drawn")
    }

    @Test func unsuitedOrUnknownPicksAreIgnored() throws {
        let c = try catalog()
        var s = GenreStyleSelection()
        s.pickGenre("racing", in: c)
        s.pickStyle("neon", in: c) // falling (the default) does not list neon
        #expect(s.genreID == nil)
        #expect(s.styleID == nil)
        #expect(s.shownGenreID(in: c) == "falling")
        #expect(s.shownStyleID(in: c) == "drawn")
    }

    @Test func nothingIsSentWithoutACatalog() throws {
        var s = GenreStyleSelection()
        s.pickGenre("tap", in: try catalog())
        let picks = s.requestPicks(catalog: nil)
        #expect(picks.genre == nil)
        #expect(picks.style == nil)
    }

    @Test func picksGoOnTheCreateRequestAndAreOmittedWhenUnset() throws {
        let c = try catalog()
        var s = GenreStyleSelection()
        s.pickGenre("tap", in: c)
        s.pickStyle("neon", in: c)
        let picks = s.requestPicks(catalog: c)
        let body = BackendAPI.CreateGameBody(
            ingest_id: "a1", elements: [], intent: "x", genre: picks.genre, style: picks.style)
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
}
