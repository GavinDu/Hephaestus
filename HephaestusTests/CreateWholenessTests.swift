import Foundation
import Testing
import UIKit
@testable import Hephaestus

/// Nobody in a game is half cut off: what the phone finds out about it.
@MainActor
struct CreateWholenessTests {
    /// A round thing of radius 40 in a picture of this size.
    private func ball(width: Int, height: Int, x: Int, y: Int) -> CreateCut {
        var alpha = [UInt8](repeating: 0, count: width * height)
        for row in 0..<height {
            for column in 0..<width where (column - x) * (column - x) + (row - y) * (row - y) <= 1600 { alpha[row * width + column] = 255 }
        }
        return CreateCut.measure(alpha: alpha, width: width, height: height)
    }

    @Test func aCutIsFoundOnTheSideWhereThePhotoEnded() {
        #expect(ball(width: 100, height: 100, x: 50, y: 50) == .none)
        #expect(ball(width: 100, height: 60, x: 50, y: 50).sides == .bottom)
        #expect(ball(width: 60, height: 100, x: 50, y: 50).sides == .right)
        #expect(ball(width: 60, height: 100, x: 10, y: 50).sides == .left)
        #expect(ball(width: 60, height: 60, x: 10, y: 50).sides == [.left, .bottom])
        // More of it missing is worse, and a graze is nothing.
        #expect(ball(width: 100, height: 50, x: 50, y: 50).missing > ball(width: 100, height: 80, x: 50, y: 50).missing)
        #expect(ball(width: 100, height: 91, x: 50, y: 50).sides.isEmpty)
        #expect(CreateCut.measure(alpha: [], width: 0, height: 0) == .none)
    }

    @Test func howMuchOfAPersonShowsIsOneWord() {
        // Taken from photos of one person, cropped at each height.
        let cases: [(chin: Double, height: Double, figure: CreateFigure)] =
            [(0.544, 0.214, .chest), (0.487, 0.145, .waist), (0.307, 0.09, .knees), (0.85, 0.6, .head)]
        for one in cases {
            #expect(CreateFigure.read(faces: [(chin: one.chin, height: one.height)], edge: 1) == one.figure)
        }
        #expect(CreateFigure.read(faces: [], edge: 1) == nil)
        // One body wouldn't do for two people, and somebody far behind is
        // not one of them.
        #expect(CreateFigure.read(faces: [(chin: 0.5, height: 0.2), (chin: 0.5, height: 0.18)], edge: 1) == nil)
        #expect(CreateFigure.read(faces: [(chin: 0.3, height: 0.05), (chin: 0.544, height: 0.214)], edge: 1) == .chest)
    }

    private func piece(_ labels: [String], missing: Double) -> CreateRecommender.Piece {
        var signals = CreateAssetSignals(labels: labels, hasSubject: true)
        signals.cut.missing = missing
        return CreateRecommender.Piece(signals: signals)
    }

    @Test func theMostCompletePhotoPlaysTheHero() throws {
        let catalog = try CreateCatalogFixture.catalog()
        let half = piece(["dog"], missing: 0.9), most = piece(["dog"], missing: 0.4), whole = piece(["dog"], missing: 0)
        let ball = piece(["ball"], missing: 0)
        func hero(_ pieces: [CreateRecommender.Piece]) -> UUID? {
            CreateRecommender.recommend(pieces: pieces, idea: "", own: TemplateSelection(), catalog: catalog).roles.first { $0.value == .hero }?.key
        }
        #expect(hero([half, most, whole]) == whole.id)
        #expect(hero([half, most]) == most.id)
        // Half a dog is still a better hero than a whole ball.
        #expect(hero([ball, half]) == half.id)
        // The creator's own choice stands.
        var chosen = half
        chosen.role = .hero
        #expect(hero([chosen, whole]) == chosen.id)
    }

    private func picture(_ color: UIColor, caption: String, missing: Double, figure: CreateFigure? = nil) throws -> CreatePicture {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).image { color.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 40, height: 40)) }
        var picture = CreatePicture(data: try #require(image.jpegData(compressionQuality: 0.8)), preview: image,
                                    cutout: SubjectCutout(image: image, subjectFraction: 0.4))
        picture.caption = caption
        picture.signals.cut.missing = missing
        picture.signals.figure = figure
        return picture
    }

    private func kit(_ pictures: [CreatePicture], drawsFigures: Bool = true) -> BackendAPI.ContentKit {
        CreateContentPolicy.kit(pictures: pictures, roles: [:], draft: CreateStoryDraft(), hero: "", keepsCutouts: true, drawsFigures: drawsFigures)
    }

    @Test func aWholeViewStandsInOnlyWhenTheCreatorGaveBothOneName() throws {
        let half = try picture(.red, caption: "Mochi", missing: 0.8, figure: .chest), whole = try picture(.blue, caption: " mochi", missing: 0)
        let same = kit([half, whole])
        #expect(same.assets[0].image?.data_url == same.assets[1].image?.data_url)
        #expect(same.assets[0].figure == nil)
        // Two people nobody named may be two people.
        let stranger = try picture(.blue, caption: "", missing: 0)
        let apart = kit([half, stranger])
        #expect(apart.assets[0].image?.data_url != apart.assets[1].image?.data_url)
        #expect(apart.assets[0].figure == "chest" && apart.assets[1].figure == nil)
    }

    @Test func theHintGoesOnlyWithACutOutAndToABackendThatReadsIt() throws {
        var half = try picture(.red, caption: "Sam", missing: 0.8, figure: .waist)
        #expect(kit([half], drawsFigures: false).assets[0].figure == nil)
        #expect(CreateWording.finishing(half, as: .hero)?.contains("draws the rest") == true)
        half.usesCutout = false
        #expect(kit([half]).assets[0].figure == nil)
        #expect(CreateWording.finishing(half, as: .hero) == nil)
        #expect(CreateWording.finishing(try picture(.red, caption: "", missing: 0), as: .hero) == nil)
    }

    @Test func aCutOffPictureIsShownOnAGroundOfItsOwn() throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let bust = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 200), format: format).image {
            UIColor.red.setFill()
            $0.cgContext.fillEllipse(in: CGRect(x: 60, y: 30, width: 180, height: 300))
        }
        let cut = CreateCut.measure(try #require(bust.cgImage))
        #expect(cut.sides == .bottom)
        let tile = try #require(SubjectCutout.tile(of: bust, cut: cut)?.cgImage)
        #expect(tile.width == tile.height)
        // It stands on the lower edge: red there, ground above it.
        func color(_ rect: CGRect) throws -> CreateAssetSignals.RGB {
            try #require(tile.cropping(to: rect).flatMap(CreateAssetReader.averageColor))
        }
        let low = try color(CGRect(x: tile.width / 2 - 10, y: tile.height - 12, width: 20, height: 10))
        let high = try color(CGRect(x: 4, y: 4, width: 20, height: 20))
        #expect(low.red > 0.8 && low.green < 0.2 && high.green > 0.8)
        #expect(SubjectCutout.tile(of: bust, cut: .none) == nil)
    }

    @Test func aVideoOffersItsOtherSharpFrames() {
        #expect(VideoKeyframePicker.spareIndices(scores: [10, 90, 100, 70, 20], best: 2) == [1, 3])
        #expect(VideoKeyframePicker.spareIndices(scores: [], best: 0).isEmpty)
        #expect(VideoKeyframePicker.spareIndices(scores: Array(repeating: 5, count: 12), best: 4).count == 4)
    }
}
