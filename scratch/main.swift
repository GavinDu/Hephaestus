import AppKit
import Vision
import CoreImage
// Scratch only: what the app's reader says about sample pictures.
func cutout(_ image: CGImage) -> CGImage? {
    let request = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(cgImage: image)
    do { try handler.perform([request]) } catch { print("LIFT-ERROR \(error.localizedDescription)"); return nil }
    guard let o = request.results?.first, !o.allInstances.isEmpty,
          let buffer = try? o.generateMaskedImage(ofInstances: o.allInstances, from: handler, croppedToInstancesExtent: true) else { return nil }
    let ci = CIImage(cvPixelBuffer: buffer)
    let part = Double(ci.extent.width * ci.extent.height) / Double(image.width * image.height)
    print("LIFT \(Int(part * 100))% box")
    return CIContext().createCGImage(ci.composited(over: CIImage(color: .white).cropped(to: ci.extent)), from: ci.extent)
}
print("IDENTIFIERS " + ((try? VNClassifyImageRequest().supportedIdentifiers()) ?? []).joined(separator: ","))
for path in CommandLine.arguments.dropFirst() {
    guard let image = NSImage(contentsOfFile: path)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { print("UNREADABLE \(path)"); continue }
    let subject = cutout(image)
    let s = CreateAssetReader.read(image, others: [], subject: subject)
    let whole = CreateAssetReader.read(image)
    let out: [String: Any] = ["file": (path as NSString).lastPathComponent, "labels": s.labels, "maybe": s.maybe, "people": s.hasPeople,
                              "subject": s.hasSubject, "wholeLabels": whole.labels, "color": [s.color?.red ?? 0, s.color?.green ?? 0, s.color?.blue ?? 0]]
    print("READ " + String(data: try! JSONSerialization.data(withJSONObject: out, options: .sortedKeys), encoding: .utf8)!)
}
