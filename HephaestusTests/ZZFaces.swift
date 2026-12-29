import Testing
import UIKit
@testable import Hephaestus
@Test func zzFaces() throws {
    guard let dir = ProcessInfo.processInfo.environment["PHOTO_DIR"] else { return }
    for n in ["person_whole", "person_knee", "person_waist", "person_chest", "person_side"] {
        guard let i = UIImage(contentsOfFile: dir + "/" + n + ".jpg")?.cgImage, let c = UIImage(contentsOfFile: dir + "/" + n + ".cut.png")?.cgImage else { print("ZZ missing", n); continue }
        print("ZZ", n, CreateCut.measure(c), CreateFigure.read(i, edge: 1).map(\.rawValue) ?? "none")
    }
}
