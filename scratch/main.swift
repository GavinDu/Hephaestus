import AVFoundation
import Foundation
import UIKit

// Scratch, never merged: the app's own reading and rules on sample photos,
// with the real Vision of a Mac. Usage: read catalog.json outdir set=a.jpg,b.mp4 ...
let args = CommandLine.arguments
let catalog = try! JSONDecoder().decode(TemplateCatalog.self, from: Data(contentsOf: URL(fileURLWithPath: args[1])))
let out = URL(fileURLWithPath: args[2])

@MainActor func read(_ file: URL) async -> [CreatePicture] {
    let began = Date()
    var pictures: [CreatePicture] = []
    if file.pathExtension == "mp4" {
        guard let frames = try? await VideoKeyframePicker.pickFrames(from: file) else { return [] }
        #if PLOTS
        if let p = PreparedSource.make(from: frames.best, others: frames.others, spares: frames.spares, taken: frames.taken) { pictures = CreatePicture.all(in: p, isVideo: true) }
        #else
        if let p = PreparedSource.make(from: frames.best, others: frames.others, spares: frames.spares), let q = CreatePicture(p, isVideo: true) { pictures = [q] }
        #endif
    } else if let data = try? Data(contentsOf: file), let image = CreateSourceImage.load(data) {
        #if PLOTS
        if let p = PreparedSource.make(from: image, taken: CreateSourceImage.taken(data)) { pictures = CreatePicture.all(in: p, isVideo: false) }
        #else
        if let p = PreparedSource.make(from: image), let q = CreatePicture(p, isVideo: false) { pictures = [q] }
        #endif
    }
    print("  \(file.lastPathComponent): \(pictures.count) in \(String(format: "%.1f", Date().timeIntervalSince(began))) s")
    return pictures
}

@MainActor func say(_ game: CreateGame, _ n: String) {
    print("  [\(n)] \(game.suggestedTitle ?? "-") | \(game.play?.name ?? "-") | \(game.pitch ?? "-")")
    print("      why: \(game.recommendation.reason)")
    for line in game.told { print("      \"\(line)\"") }
    print("      parts: " + CreateContentRole.allCases.compactMap { r in
        let m = game.members(r).map(\.spokenName); return m.isEmpty ? nil : "\(r.rawValue)=\(m.joined(separator: "+"))" }.joined(separator: " "))
}

/// A clip of cut-outs that move over a photo while the camera pans: what a
/// phone would film, with a known answer.
@MainActor func film(_ ground: String, _ movers: [(file: String, from: CGPoint, to: CGPoint, height: CGFloat)], to file: URL) async {
    let size = CGSize(width: 1280, height: 720), fps: Int32 = 15, count = 60
    try? FileManager.default.removeItem(at: file)
    let writer = try! AVAssetWriter(outputURL: file, fileType: .mp4)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB, kCVPixelBufferWidthKey as String: size.width, kCVPixelBufferHeightKey as String: size.height])
    writer.add(input); writer.startWriting(); writer.startSession(atSourceTime: .zero)
    let back = UIImage(contentsOfFile: ground)!, cast = movers.map { UIImage(contentsOfFile: $0.file)! }
    let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
    for n in 0..<count {
        let t = CGFloat(n) / CGFloat(count - 1)
        let frame = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            let pan = 200 * t
            back.draw(in: CGRect(x: -pan, y: -130, width: 1500, height: 1000))
            for (m, image) in zip(movers, cast) {
                let w = m.height * image.size.width / image.size.height
                let x = m.from.x + (m.to.x - m.from.x) * t - pan, y = m.from.y + (m.to.y - m.from.y) * t + 8 * sin(t * 40)
                image.draw(in: CGRect(x: x, y: y, width: w, height: m.height))
            }
        }
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
        CVPixelBufferLockBaseAddress(buffer!, [])
        let c = CGContext(data: CVPixelBufferGetBaseAddress(buffer!), width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer!), space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)!
        c.draw(frame.cgImage!, in: CGRect(origin: .zero, size: size))
        CVPixelBufferUnlockBaseAddress(buffer!, [])
        while !input.isReadyForMoreMediaData { try? await Task.sleep(nanoseconds: 5_000_000) }
        adaptor.append(buffer!, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: fps))
    }
    input.markAsFinished()
    await writer.finishWriting()
}

for arg in args.dropFirst(3) {
    if arg == "film" {
        let sets = out.path
        await film("kite.jpg", [(sets + "/porch-0c.png", CGPoint(x: 60, y: 330), CGPoint(x: 700, y: 330), 330), (sets + "/farm-0c.png", CGPoint(x: 560, y: 260), CGPoint(x: 1000, y: 260), 400)], to: URL(fileURLWithPath: "chase.mp4"))
        continue
    }
    let (name, files) = (arg.split(separator: "=")[0], arg.split(separator: "=")[1].split(separator: ","))
    print("== \(name)")
    var draft = CreateDraft()
    draft.seed = 7
    for f in files {
        let found = await read(URL(fileURLWithPath: String(f)))
        #if PLOTS
        draft.add(found, most: catalog.allowed.pictures)
        #else
        draft.pictures += found
        #endif
    }
    let game = draft.game(in: catalog)
    for (i, p) in draft.pictures.enumerated() {
        var line = "  \(i + 1). \(p.name(as: game.recommendation.roles[p.id]) ?? (CreateRecommender.Piece(p).isPerson ? "(somebody)" : "(no name)")) role=\(game.recommendation.roles[p.id]?.rawValue ?? "-") cut=\(p.cutout != nil) missing=\(String(format: "%.1f", p.signals.cut.missing)) labels=\(p.signals.labels.prefix(6)) maybe=\(p.signals.maybe.prefix(5))"
        #if PLOTS
        if let s = p.signals.spot { line += String(format: " at %.2f,%.2f %.2fx%.2f", s.box.minX, s.box.minY, s.box.width, s.box.height) + (p.isPart ? " part" : "") + (s.heading.map { String(format: " goes %.2f,%.2f", $0.dx, $0.dy) } ?? "") }
        #endif
        print(line)
        let image = p.cutout?.image ?? p.preview, side: CGFloat = 220
        let scale = min(side / image.size.width, side / image.size.height)
        let small = UIGraphicsImageRenderer(size: CGSize(width: image.size.width * scale, height: image.size.height * scale)).image { c in
            UIColor(red: 0.8, green: 0.93, blue: 0.92, alpha: 1).setFill(); c.fill(CGRect(x: 0, y: 0, width: 999, height: 999))
            image.draw(in: CGRect(x: 0, y: 0, width: image.size.width * scale, height: image.size.height * scale))
        }
        print("REVIEW-IMG \(name).\(i + 1) \(small.jpegData(compressionQuality: 0.75)!.base64EncodedString())")
    }
    #if PLOTS
    for line in game.linkLines { print("  link: \(line)") }
    print("  plots: " + draft.plots(in: catalog).map { "\($0.id) \(String(format: "%.1f", $0.score))" }.joined(separator: ", "))
    #endif
    for (i, s) in draft.suggestions(in: catalog).enumerated() { say(s.game, "\(i + 1)") }
    try! SavedPicture.save(draft.pictures, to: out.appendingPathComponent("\(name).json"))
}
