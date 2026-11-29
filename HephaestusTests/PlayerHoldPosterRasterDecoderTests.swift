import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Hephaestus

@MainActor
struct PlayerHoldPosterRasterDecoderTests {
    private typealias Decoder = PlayerHoldPosterRasterDecoder

    private func fixture(_ type: UTType, width: Int, height: Int) throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(red: 0.1, green: 0.5, blue: 0.8, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(
            data as CFMutableData, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        try #require(CGImageDestinationFinalize(destination))
        return data as Data
    }

    @Test func generatedPNGAndJPEGProduceBoundedDisplayThumbnail() throws {
        for type in [UTType.png, UTType.jpeg] {
            let data = try fixture(type, width: 256, height: 128)
            let image = try #require(Decoder.decode(data, maximumDimension: 64))
            #expect(image.width == 64)
            #expect(image.height == 32)
            #expect(Decoder.outputAllowed(width: image.width, height: image.height,
                                         bytesPerRow: image.bytesPerRow, bitsPerPixel: image.bitsPerPixel,
                                         maximumDimension: 64))
        }
    }

    @Test func invalidSourceAndOversizedEncodedOrOriginalDimensionsFailClosed() throws {
        #expect(Decoder.decode(Data(), maximumDimension: 64) == nil)
        #expect(Decoder.decode(Data(repeating: 0, count: 128), maximumDimension: 64) == nil)
        #expect(Decoder.decode(Data(repeating: 0, count: PlayerHoldPosterResponseBudget.maximumBytes + 1),
                               maximumDimension: 64) == nil)
        let gif = try fixture(.gif, width: 16, height: 16)
        #expect(Decoder.decode(gif, maximumDimension: 64) == nil)
        let oversized = try fixture(.png, width: 4097, height: 1)
        #expect(oversized.count <= PlayerHoldPosterResponseBudget.maximumBytes)
        #expect(Decoder.decode(oversized, maximumDimension: 64) == nil)
        let png = try fixture(.png, width: 32, height: 32)
        #expect(Decoder.decode(Data(png.prefix(12)), maximumDimension: 64) == nil)
        #expect(Decoder.decode(png, maximumDimension: 0) == nil)
        #expect(Decoder.decode(png, maximumDimension: 2049) == nil)
    }

    @Test func oneHundredSixtyHostileRasterBoundsAndStrideCases() {
        for i in 0..<160 {
            #expect(!Decoder.outputAllowed(width: 2049 + i, height: 1, bytesPerRow: Int.max,
                                          bitsPerPixel: 32, maximumDimension: 2048))
            #expect(!Decoder.outputAllowed(width: 1, height: 2049 + i, bytesPerRow: 4,
                                          bitsPerPixel: 32, maximumDimension: 2048))
            #expect(!Decoder.outputAllowed(width: 1, height: 1, bytesPerRow: Int.max - i,
                                          bitsPerPixel: 32, maximumDimension: 2048))
            #expect(!Decoder.outputAllowed(width: 64, height: 64, bytesPerRow: 255 - i,
                                          bitsPerPixel: 32, maximumDimension: 64))
            #expect(!Decoder.outputAllowed(width: 64, height: 64, bytesPerRow: 512,
                                          bitsPerPixel: 65 + i, maximumDimension: 64))
        }
        #expect(Decoder.outputAllowed(width: 2048, height: 2048, bytesPerRow: 16384,
                                      bitsPerPixel: 64, maximumDimension: 2048))
        #expect(!Decoder.outputAllowed(width: 2048, height: 2048, bytesPerRow: 16385,
                                       bitsPerPixel: 64, maximumDimension: 2048))
    }

    @Test func cancelledTaskCannotReturnRaster() async throws {
        let data = try fixture(.png, width: 32, height: 32)
        let task = Task { @MainActor in
            Decoder.decode(data, maximumDimension: 32)
        }
        task.cancel()
        let result = await task.value
        #expect(result == nil)
    }
}
