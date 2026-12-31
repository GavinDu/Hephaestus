import CoreImage
import Foundation
import ImageIO
import UIKit
import Vision

func load(_ path: String) -> CGImage? {
    guard let s = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1280] as CFDictionary)
}
func f(_ r: CGRect) -> String { String(format: "[%.2f %.2f %.2f %.2f]", r.minX, 1 - r.maxY, r.width, r.height) }
func timed<T>(_ name: String, _ body: () -> T) -> T { let a = Date(); let t = body(); print("  \(name) \(Int(Date().timeIntervalSince(a) * 1000)) ms"); return t }
let context = CIContext()
func stats(_ b: CVPixelBuffer) -> (Double, CGRect) {
    CVPixelBufferLockBaseAddress(b, .readOnly); defer { CVPixelBufferUnlockBaseAddress(b, .readOnly) }
    let w = CVPixelBufferGetWidth(b), h = CVPixelBufferGetHeight(b), row = CVPixelBufferGetBytesPerRow(b), base = CVPixelBufferGetBaseAddress(b)!
    let isFloat = CVPixelBufferGetPixelFormatType(b) == kCVPixelFormatType_OneComponent32Float
    var n = 0, x0 = w, x1 = -1, y0 = h, y1 = -1
    for y in 0..<h { for x in 0..<w {
        let on = isFloat ? base.advanced(by: y * row).assumingMemoryBound(to: Float32.self)[x] > 0.5 : base.advanced(by: y * row).assumingMemoryBound(to: UInt8.self)[x] > 127
        if on { n += 1; x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } } }
    guard n > 0 else { return (0, .zero) }
    return (Double(n) / Double(w * h), CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1))
}
func cut(_ image: CGImage, _ mask: CVPixelBuffer, _ box: CGRect, white: Bool) -> CGImage? {
    let source = CIImage(cgImage: image), e = source.extent
    let out = source.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: CIImage(color: white ? .white : .clear).cropped(to: e), kCIInputMaskImageKey: CIImage(cvPixelBuffer: mask)])
    let b = box.insetBy(dx: -box.width * 0.06, dy: -box.height * 0.06).intersection(e).integral
    return context.createCGImage(out, from: CGRect(x: b.minX, y: e.height - b.maxY, width: b.width, height: b.height))
}
func classify(_ image: CGImage) -> String {
    let c = VNClassifyImageRequest(), a = VNRecognizeAnimalsRequest()
    let h = VNImageRequestHandler(cgImage: image, orientation: .up)
    do { try h.perform([c]) } catch { return "classify failed \(error)" }
    try? h.perform([a])
    let seen = (c.results ?? []).sorted { $0.confidence > $1.confidence }
    let sure = seen.filter { $0.hasMinimumPrecision(0.8, forRecall: 0.01) }.prefix(8).map(\.identifier)
    let maybe = seen.filter { $0.confidence > 0.1 }.prefix(8).map { "\($0.identifier) \(String(format: "%.2f", $0.confidence))" }
    return "pets=\((a.results ?? []).flatMap(\.labels).map(\.identifier)) sure=\(sure) maybe=\(maybe)"
}
func printOf(_ image: CGImage) -> VNFeaturePrintObservation? {
    let r = VNGenerateImageFeaturePrintRequest()
    do { try VNImageRequestHandler(cgImage: image, orientation: .up).perform([r]) } catch { print("print failed \(error)") }
    return r.results?.first as? VNFeaturePrintObservation
}
var prints: [(String, VNFeaturePrintObservation)] = []
for path in CommandLine.arguments.dropFirst() {
    let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
    guard let image = load(path) else { print("no \(path)"); continue }
    print("== \(name) \(image.width)x\(image.height)")
    print("  whole \(classify(image))")
    let h = VNImageRequestHandler(cgImage: image, orientation: .up)
    let fg = VNGenerateForegroundInstanceMaskRequest(), people = VNGeneratePersonInstanceMaskRequest(), animals = VNRecognizeAnimalsRequest()
    let humans = VNDetectHumanRectanglesRequest(); humans.upperBodyOnly = false
    let faces = VNDetectFaceRectanglesRequest(), body = VNDetectHumanBodyPoseRequest(), obj = VNGenerateObjectnessBasedSaliencyImageRequest(), text = VNRecognizeTextRequest()
    for r in [fg, people, animals, humans, faces, body, obj, text] as [VNRequest] {
        timed(String(describing: type(of: r))) { do { try h.perform([r]) } catch { print("  FAILED \(error.localizedDescription)") } }
    }
    for a in animals.results ?? [] { print("  animal \(a.labels.map(\.identifier)) \(f(a.boundingBox))") }
    for a in humans.results ?? [] { print("  human \(f(a.boundingBox)) \(a.confidence)") }
    for a in faces.results ?? [] { print("  face \(f(a.boundingBox))") }
    for a in body.results ?? [] { let p = (try? a.recognizedPoints(.all)) ?? [:]; print("  pose wrists \([VNHumanBodyPoseObservation.JointName.leftWrist, .rightWrist].map { j in p[j].map { String(format: "%.2f,%.2f %.1f", $0.x, 1 - $0.y, $0.confidence) } ?? "-" })") }
    for a in obj.results?.first?.salientObjects ?? [] { print("  salient \(f(a.boundingBox)) \(a.confidence)") }
    print("  text \((text.results ?? []).compactMap { $0.topCandidates(1).first?.string })")
    for (kind, o) in [("fg", fg.results?.first), ("person", people.results?.first)] {
        guard let o else { continue }
        for i in o.allInstances {
            guard let m = try? o.generateScaledMaskForImage(forInstances: [i], from: h) else { print("  no mask"); continue }
            let (part, box) = stats(m)
            guard part > 0.0005 else { continue }
            let W = CGFloat(image.width), H = CGFloat(image.height)
            print("  \(kind) \(i) part \(String(format: "%.3f", part)) box \(f(CGRect(x: box.minX / W, y: 1 - box.maxY / H, width: box.width / W, height: box.height / H)))")
            guard part > 0.004, let c = cut(image, m, box, white: true) else { continue }
            print("    \(classify(c))")
            if let p = printOf(c) { prints.append(("\(name).\(kind)\(i)", p)) }
            let small = UIGraphicsImageRenderer(size: CGSize(width: 160, height: 160 * c.height / c.width)).image { _ in UIImage(cgImage: c).draw(in: CGRect(x: 0, y: 0, width: 160, height: 160 * c.height / c.width)) }
            print("IMG \(name).\(kind)\(i) \(small.jpegData(compressionQuality: 0.7)!.base64EncodedString())")
        }
    }
}
for i in prints.indices { for j in prints.indices where j > i { var d: Float = 0; try? prints[i].1.computeDistance(&d, to: prints[j].1); print("DIST \(prints[i].0) \(prints[j].0) \(String(format: "%.3f", d))") } }
