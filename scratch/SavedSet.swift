#if DEBUG
import UIKit

/// Scratch, never merged: pictures as Vision read them on a Mac, kept in a
/// folder so that the simulator can show them.
struct SavedPicture: Codable {
    var photo: String, preview: String, cutout: String?
    var fraction = 0.0
    var labels: [String], maybe: [String], people: Bool, subject: Bool, isVideo: Bool
    var color: [Double]?, sides = 0, missing = 0.0, goesOn = false, figure: String?
    var part = false, source: String?, box: [Double]?, heading: [Double]?, likeness: [Float] = []

    @MainActor static func save(_ pictures: [CreatePicture], to file: URL) throws {
        let dir = file.deletingLastPathComponent(), stem = file.deletingPathExtension().lastPathComponent
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let out = try pictures.enumerated().map { i, p in
            var s = SavedPicture(photo: "\(stem)-\(i).jpg", preview: "\(stem)-\(i)p.jpg", cutout: p.cutout == nil ? nil : "\(stem)-\(i)c.png",
                                 labels: p.signals.labels, maybe: p.signals.maybe, people: p.signals.hasPeople, subject: p.signals.hasSubject, isVideo: p.isVideo)
            try p.data.write(to: dir.appendingPathComponent(s.photo))
            try p.preview.jpegData(compressionQuality: 0.9)?.write(to: dir.appendingPathComponent(s.preview))
            if let c = p.cutout, let name = s.cutout { try c.image.pngData()?.write(to: dir.appendingPathComponent(name)); s.fraction = c.subjectFraction }
            s.color = p.signals.color.map { [$0.red, $0.green, $0.blue] }
            (s.sides, s.missing, s.goesOn, s.figure) = (p.signals.cut.sides.rawValue, p.signals.cut.missing, p.signals.cut.goesOnBelow, p.signals.figure?.rawValue)
            #if PLOTS
            s.part = p.isPart
            if let spot = p.signals.spot {
                (s.source, s.likeness) = (spot.photo.uuidString, spot.likeness)
                s.box = [spot.box.minX, spot.box.minY, spot.box.width, spot.box.height].map(Double.init)
                s.heading = spot.heading.map { [Double($0.dx), Double($0.dy)] }
            }
            #endif
            return s
        }
        try JSONEncoder().encode(out).write(to: file)
    }

    @MainActor static func load(_ file: URL) -> [CreatePicture] {
        let dir = file.deletingLastPathComponent()
        let all = (try? JSONDecoder().decode([SavedPicture].self, from: Data(contentsOf: file))) ?? []
        return all.compactMap { s in
            guard let data = try? Data(contentsOf: dir.appendingPathComponent(s.photo)), let preview = UIImage(contentsOfFile: dir.appendingPathComponent(s.preview).path) else { return nil }
            var p = CreatePicture(data: data, preview: preview, isVideo: s.isVideo)
            var signals = CreateAssetSignals(labels: s.labels, maybe: s.maybe, hasPeople: s.people, hasSubject: s.subject)
            signals.color = s.color.map { .init(red: $0[0], green: $0[1], blue: $0[2]) }
            signals.cut = CreateCut(sides: .init(rawValue: s.sides), missing: s.missing, goesOnBelow: s.goesOn)
            signals.figure = s.figure.flatMap(CreateFigure.init(rawValue:))
            if let name = s.cutout, let image = UIImage(contentsOfFile: dir.appendingPathComponent(name).path) {
                p.cutout = SubjectCutout(image: image, subjectFraction: s.fraction, tile: SubjectCutout.tile(of: image, cut: signals.cut))
            }
            #if PLOTS
            p.isPart = s.part
            if let b = s.box, let id = s.source.flatMap(UUID.init(uuidString:)) {
                signals.spot = CreateSpot(photo: id, box: CGRect(x: b[0], y: b[1], width: b[2], height: b[3]),
                                          heading: s.heading.map { CGVector(dx: $0[0], dy: $0[1]) }, likeness: s.likeness)
            }
            #endif
            p.signals = signals
            return p
        }
    }
}
#endif
