#if DEBUG
import UIKit

/// Drawings for the `--ui-test-create-sample-pictures` launch argument, so
/// a UI test can start with photos and a video already added. Each one is
/// set in a scene and also cut out of it, with the labels Vision would give
/// it, because the simulator can do neither.
enum CreateSamplePictures {
    private struct Shot: Decodable { var photo: String; var cutout: String?; var labels: [String]; var maybe: [String]; var color: [Double]?; var people: Bool?; var figure: String? }

    static func make() -> [CreatePicture] {
        if let path = ProcessInfo.processInfo.environment["HEPHAESTUS_PHOTO_SET"] {
            let at = URL(fileURLWithPath: path), dir = at.deletingLastPathComponent()
            let shots = (try? JSONDecoder().decode([Shot].self, from: Data(contentsOf: at))) ?? []
            return shots.compactMap { shot in
                guard let raw = try? Data(contentsOf: dir.appendingPathComponent(shot.photo)), let still = CreateSourceImage.load(raw),
                      let source = PreparedSource.make(from: still), var picture = CreatePicture(source, isVideo: false) else { return nil }
                let image = shot.cutout.flatMap { UIImage(contentsOfFile: dir.appendingPathComponent($0).path) }
                var signals = CreateAssetSignals(labels: shot.labels, maybe: shot.maybe, hasPeople: shot.people ?? false, hasSubject: image != nil,
                                                 color: shot.color.map { .init(red: $0[0], green: $0[1], blue: $0[2]) })
                var cutout = image.map { SubjectCutout(image: $0, subjectFraction: 0.3) }
                if let image, let cg = image.cgImage {
                    let cut = CreateCut.measure(cg)
                    signals.cut = cut
                    if cut.goesOnBelow { signals.figure = shot.figure.flatMap { CreateFigure(rawValue: $0) } }
                    cutout?.tile = SubjectCutout.tile(of: image, cut: cut)
                }
                picture.cutout = cutout
                picture.signals = signals
                return picture
            }
        }
        let lawn = UIColor(red: 0.55, green: 0.76, blue: 0.47, alpha: 1)
        let table = UIColor(red: 0.86, green: 0.78, blue: 0.68, alpha: 1)
        let sand = UIColor(red: 0.95, green: 0.86, blue: 0.64, alpha: 1)
        return [
            picture(["cat", "animal"], on: lawn, face(.init(red: 0.93, green: 0.52, blue: 0.20, alpha: 1), pointedEars: true)),
            picture(["dog", "animal"], on: lawn, face(.init(red: 0.58, green: 0.38, blue: 0.24, alpha: 1), pointedEars: false)),
            picture(["ball", "toy"], on: table, { ball($0) }),
            picture(["strawberry", "fruit", "food"], on: table, { strawberry($0) }),
            picture(["crab"], on: sand, { crab($0) }),
            beach(),
            picture(["boat", "toy"], on: table, { boat($0) }, isVideo: true),
        ].compactMap { $0 }
    }

    private typealias Drawing = (CGContext) -> Void

    private static let side: CGFloat = 480

    private static func render(opaque: Bool, _ draw: Drawing) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = opaque
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { draw($0.cgContext) }
    }

    private static func picture(_ labels: [String], on ground: UIColor, _ draw: @escaping Drawing,
                                isVideo: Bool = false) -> CreatePicture? {
        let photo = render(opaque: true) { context in
            fill(context, UIColor(red: 0.80, green: 0.88, blue: 0.93, alpha: 1), CGRect(x: 0, y: 0, width: side, height: side))
            fill(context, ground, CGRect(x: 0, y: 270, width: side, height: 210))
            draw(context)
        }
        guard let jpeg = photo.jpegData(compressionQuality: 0.85) else { return nil }
        return CreatePicture(
            data: jpeg, preview: photo, isVideo: isVideo,
            cutout: SubjectCutout(image: render(opaque: false, draw), subjectFraction: 0.3),
            signals: CreateAssetSignals(labels: labels, hasSubject: true))
    }

    private static func beach() -> CreatePicture? {
        let photo = render(opaque: true) { context in
            fill(context, UIColor(red: 0.55, green: 0.80, blue: 0.95, alpha: 1), CGRect(x: 0, y: 0, width: side, height: 230))
            fill(context, UIColor(red: 0.13, green: 0.52, blue: 0.70, alpha: 1), CGRect(x: 0, y: 230, width: side, height: 110))
            fill(context, UIColor(red: 0.95, green: 0.86, blue: 0.64, alpha: 1), CGRect(x: 0, y: 340, width: side, height: 140))
            circle(context, UIColor(red: 1.0, green: 0.90, blue: 0.45, alpha: 1), x: 370, y: 90, radius: 46)
        }
        guard let jpeg = photo.jpegData(compressionQuality: 0.85) else { return nil }
        return CreatePicture(
            data: jpeg, preview: photo,
            signals: CreateAssetSignals(labels: ["beach", "ocean", "outdoor", "sky"],
                                        color: .init(red: 0.62, green: 0.75, blue: 0.76)))
    }

    // MARK: Shapes

    private static func fill(_ context: CGContext, _ color: UIColor, _ rect: CGRect) {
        context.setFillColor(color.cgColor)
        context.fill(rect)
    }

    private static func circle(_ context: CGContext, _ color: UIColor, x: CGFloat, y: CGFloat, radius: CGFloat) {
        context.setFillColor(color.cgColor)
        context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
    }

    private static func polygon(_ context: CGContext, _ color: UIColor, _ points: [CGPoint]) {
        context.setFillColor(color.cgColor)
        context.addLines(between: points)
        context.closePath()
        context.fillPath()
    }

    private static func face(_ color: UIColor, pointedEars: Bool) -> Drawing {
        { context in
            if pointedEars {
                polygon(context, color, [CGPoint(x: 130, y: 200), CGPoint(x: 140, y: 80), CGPoint(x: 230, y: 150)])
                polygon(context, color, [CGPoint(x: 350, y: 200), CGPoint(x: 340, y: 80), CGPoint(x: 250, y: 150)])
            }
            context.setFillColor(color.cgColor)
            context.fillEllipse(in: CGRect(x: 110, y: 130, width: 260, height: 240))
            if !pointedEars {
                context.setFillColor(UIColor(red: 0.38, green: 0.24, blue: 0.15, alpha: 1).cgColor)
                context.fillEllipse(in: CGRect(x: 82, y: 140, width: 70, height: 150))
                context.fillEllipse(in: CGRect(x: 328, y: 140, width: 70, height: 150))
            }
            circle(context, .black, x: 195, y: 228, radius: 17)
            circle(context, .black, x: 285, y: 228, radius: 17)
            circle(context, UIColor(red: 0.25, green: 0.15, blue: 0.15, alpha: 1), x: 240, y: 280, radius: 15)
        }
    }

    private static func ball(_ context: CGContext) {
        circle(context, UIColor(red: 0.20, green: 0.45, blue: 0.86, alpha: 1), x: 240, y: 250, radius: 130)
        fill(context, .white, CGRect(x: 118, y: 228, width: 244, height: 44))
    }

    private static func strawberry(_ context: CGContext) {
        polygon(context, UIColor(red: 0.88, green: 0.16, blue: 0.22, alpha: 1),
                [CGPoint(x: 120, y: 180), CGPoint(x: 180, y: 140), CGPoint(x: 300, y: 140), CGPoint(x: 360, y: 180),
                 CGPoint(x: 330, y: 290), CGPoint(x: 240, y: 390), CGPoint(x: 150, y: 290)])
        polygon(context, UIColor(red: 0.24, green: 0.62, blue: 0.28, alpha: 1),
                [CGPoint(x: 150, y: 150), CGPoint(x: 240, y: 90), CGPoint(x: 330, y: 150), CGPoint(x: 240, y: 190)])
    }

    private static func crab(_ context: CGContext) {
        let red = UIColor(red: 0.90, green: 0.32, blue: 0.22, alpha: 1)
        circle(context, red, x: 110, y: 170, radius: 48)
        circle(context, red, x: 370, y: 170, radius: 48)
        context.setFillColor(red.cgColor)
        context.fillEllipse(in: CGRect(x: 110, y: 190, width: 260, height: 170))
        for x in [195, 285] as [CGFloat] {
            circle(context, .white, x: x, y: 195, radius: 26)
            circle(context, .black, x: x, y: 197, radius: 12)
        }
    }

    private static func boat(_ context: CGContext) {
        polygon(context, UIColor(red: 0.98, green: 0.80, blue: 0.25, alpha: 1),
                [CGPoint(x: 250, y: 70), CGPoint(x: 250, y: 260), CGPoint(x: 370, y: 260)])
        fill(context, UIColor(red: 0.35, green: 0.25, blue: 0.20, alpha: 1), CGRect(x: 234, y: 70, width: 14, height: 220))
        polygon(context, UIColor(red: 0.80, green: 0.22, blue: 0.30, alpha: 1),
                [CGPoint(x: 90, y: 280), CGPoint(x: 390, y: 280), CGPoint(x: 340, y: 370), CGPoint(x: 140, y: 370)])
    }
}
#endif
