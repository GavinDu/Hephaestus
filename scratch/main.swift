import AppKit
import Vision
import CoreImage
// Scratch only, never merged: which parts Apple's reader lifts out of public
// sample pictures. Only black and white masks are printed.
struct Sample: Decodable { var n: String; var u: String; var c: [Double] }
let samples = try! JSONDecoder().decode([Sample].self, from: Data(contentsOf: URL(fileURLWithPath: "scratch/samples.json")))
let ctx = CIContext()
func png(_ b: CVPixelBuffer) -> String {
    let ci = CIImage(cvPixelBuffer: b)
    let cs = CGColorSpaceCreateDeviceGray()
    return ctx.pngRepresentation(of: ci, format: .L8, colorSpace: cs, options: [:])!.base64EncodedString()
}
for s in samples {
    guard let d = try? Data(contentsOf: URL(string: "https://raw.githubusercontent.com/" + s.u)!),
          let whole = NSBitmapImageRep(data: d)?.cgImage else { print("UNREADABLE \(s.n)"); continue }
    let w = Double(whole.width), h = Double(whole.height)
    let r = CGRect(x: (s.c[0]*w).rounded(), y: (s.c[1]*h).rounded(), width: ((s.c[2]-s.c[0])*w).rounded(), height: ((s.c[3]-s.c[1])*h).rounded())
    let image = whole.cropping(to: r)!
    let handler = VNImageRequestHandler(cgImage: image, orientation: .up)
    let lift = VNGenerateForegroundInstanceMaskRequest(), face = VNDetectFaceRectanglesRequest()
    let human = VNDetectHumanRectanglesRequest(), animal = VNRecognizeAnimalsRequest(), pose = VNDetectHumanBodyPoseRequest()
    human.upperBodyOnly = false
    do { try handler.perform([lift]) } catch { print("LIFT-ERROR \(s.n) \(error)") }
    for q in [face, human, animal, pose] as [VNRequest] { do { try handler.perform([q]) } catch { print("REQ-ERROR \(s.n) \(type(of: q)) \(error.localizedDescription)") } }
    func box(_ b: CGRect) -> [Double] { let v: [Double] = [Double(b.minX), 1.0 - Double(b.maxY), Double(b.maxX), 1.0 - Double(b.minY)]; return v.map { (x: Double) -> Double in (x * 1000.0).rounded() / 1000.0 } }
    var joints: [String: [Double]] = [:]
    if let p = pose.results?.first, let all = try? p.recognizedPoints(.all) { for (k, v) in all where v.confidence > 0.2 { joints[k.rawValue.rawValue] = [Double(v.location.x), 1.0 - Double(v.location.y), Double(v.confidence)] } }
    let info: [String: Any] = ["n": s.n, "size": [image.width, image.height], "faces": (face.results ?? []).map { box($0.boundingBox) },
        "humans": (human.results ?? []).map { box($0.boundingBox) }, "animals": (animal.results ?? []).map { box($0.boundingBox) }, "joints": joints]
    print("INFO " + String(data: try! JSONSerialization.data(withJSONObject: info, options: .sortedKeys), encoding: .utf8)!)
    guard let o = lift.results?.first else { print("NOMASK \(s.n)"); continue }
    for i in o.allInstances {
        guard let m = try? o.generateScaledMaskForImage(forInstances: IndexSet(integer: i), from: handler) else { continue }
        print("MASK \(s.n) \(i) \(png(m))")
    }
}
