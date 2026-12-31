import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
import UIKit
import Vision

/// Where something was in its photo or video, and what ties it to the rest.
/// It stays on the device: only the cut-outs and names on the page are sent.
nonisolated struct CreateSpot: Equatable, Sendable {
    /// The same for everything found in one photo or video.
    var photo = UUID()
    /// Where it is, from the top left, with the photo's longer side as 1.
    var box: CGRect
    /// When it was taken, if the photo says so.
    var taken: Date?
    /// Which way it went in a video, on the same scale. Nil when it stood
    /// still.
    var heading: CGVector?
    /// How it looks, as numbers: two pictures of one toy are close. Never
    /// read from a person.
    var likeness: [Float] = []

    /// 0 for the same look, about 1 for things that have nothing in common.
    static func distance(_ a: [Float], _ b: [Float]) -> Double? {
        guard !a.isEmpty, a.count == b.count else { return nil }
        return zip(a, b).reduce(0.0) { sum, pair in
            let d = Double(pair.0) - Double(pair.1)
            return sum + d * d
        }.squareRoot()
    }
}

/// One thing found in a photo or a video, cut out of it.
nonisolated struct CreateObject: Sendable {
    /// See-through around it.
    var image: CGImage
    /// The photo around it, for when a creator wants no cut-out.
    var around: CGImage?
    /// Where it is, 0 to 1, from the top left.
    var box: CGRect
    /// How much of the photo it fills.
    var fraction: Double
    var cut = CreateCut.none
    var signals = CreateAssetSignals()
    var isPerson = false
    var heading: CGVector?
    var likeness: [Float] = []
}

/// The rules for what counts as something of its own in a photo. Plain
/// geometry, so they can be checked without a camera or a model.
nonisolated enum CreateObjectPolicy {
    /// So many things of one photo or video, the main one included.
    static let most = 5
    /// Anything smaller is a speck, and would be a blur in the game.
    static let leastFraction = 0.006
    static let leastPixels = 110.0

    static func area(_ r: CGRect) -> Double { r.isNull || r.isInfinite ? 0 : Double(r.width * r.height) }

    /// How much of `inner` lies in `outer`.
    static func share(of inner: CGRect, in outer: CGRect) -> Double {
        let all = area(inner)
        return all > 0 ? area(inner.intersection(outer)) / all : 0
    }

    /// 1 for the same box, 0 for boxes apart.
    static func likeness(_ a: CGRect, _ b: CGRect) -> Double {
        let shared = area(a.intersection(b)), all = area(a) + area(b) - shared
        return all > 0 ? shared / all : 0
    }

    /// Whether two boxes are about one thing.
    static func isSame(_ a: CGRect, _ b: CGRect) -> Bool {
        likeness(a, b) > 0.55 || max(share(of: a, in: b), share(of: b, in: a)) > 0.85 && likeness(a, b) > 0.3
    }

    /// Boxes in which something was seen that no cut-out holds yet, largest
    /// first.
    static func missed(_ seen: [CGRect], found: [CGRect]) -> [CGRect] {
        var out: [CGRect] = []
        for box in seen.sorted(by: { area($0) > area($1) }) where area(box) >= leastFraction {
            guard !found.contains(where: { share(of: box, in: $0) > 0.6 || isSame(box, $0) }),
                  !out.contains(where: { isSame(box, $0) || share(of: box, in: $0) > 0.6 }) else { continue }
            out.append(box)
        }
        return out
    }

    /// How much a photo is about something: large, and near the middle.
    static func weight(_ box: CGRect, fraction: Double, isAlive: Bool) -> Double {
        let away = hypot(Double(box.midX) - 0.5, Double(box.midY) - 0.5)
        return fraction * (1 - min(0.6, away)) * (isAlive ? 1.6 : 1)
    }

    /// Somebody far behind the others just happened to walk by.
    static func isPasserby(height: Double, tallest: Double) -> Bool { height < tallest * 0.45 }

    /// The part of a photo to look at again for what is in `box`.
    static func closeUp(_ box: CGRect, margin: CGFloat = 0.25) -> CGRect {
        box.insetBy(dx: -box.width * margin, dy: -box.height * margin)
            .intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    /// The largest strip along an edge with nothing in it, to see how the
    /// camera moved. Nil when there is hardly one.
    static func ground(around things: [CGRect]) -> CGRect? {
        let all = things.reduce(CGRect.null) { $0.union($1) }
        guard !all.isNull else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        return [CGRect(x: 0, y: 0, width: 1, height: all.minY), CGRect(x: 0, y: all.maxY, width: 1, height: 1 - all.maxY),
                CGRect(x: 0, y: 0, width: all.minX, height: 1), CGRect(x: all.maxX, y: 0, width: 1 - all.maxX, height: 1)]
            .filter { min($0.width, $0.height) >= 0.15 }.max { area($0) < area($1) }
    }

    /// How far something went between two frames, once the camera's own way
    /// is taken off. Nil when it stood still.
    static func heading(from early: CGRect, to late: CGRect, camera: CGVector) -> CGVector? {
        let went = CGVector(dx: late.midX - early.midX - camera.dx, dy: late.midY - early.midY - camera.dy)
        return hypot(went.dx, went.dy) > 0.08 ? went : nil
    }
}

/// Finds everything that stands out in a photo and cuts each thing out on
/// its own, with Vision, on the device. No language model is asked.
nonisolated enum CreateObjectFinder {
    /// What a look at a picture says.
    struct Look {
        /// Certain enough to say.
        var sure: [String] = []
        var maybe: [String] = []
        /// How certain each label is.
        var confidence: [String: Double] = [:]
    }

    /// Everything in `image`, the main thing first. `full` is the same photo
    /// with more pixels, for what is small in it.
    static func find(in image: CGImage, full: CGImage, most: Int = CreateObjectPolicy.most) -> [CreateObject] {
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up)
        let masks = VNGenerateForegroundInstanceMaskRequest(), animals = VNRecognizeAnimalsRequest()
        let people = VNDetectHumanRectanglesRequest(), faces = VNDetectFaceRectanglesRequest()
        let standsOut = VNGenerateObjectnessBasedSaliencyImageRequest()
        people.upperBodyOnly = false
        // One at a time: a request this device can't run must not stop the
        // others.
        for request in [masks, animals, people, faces, standsOut] as [VNRequest] { try? handler.perform([request]) }
        let pets = (animals.results ?? []).compactMap { seen in
            seen.labels.first.map { (label: $0.identifier.lowercased(), box: fromTop(seen.boundingBox)) }
        }
        let bodies = (people.results ?? []).filter { $0.confidence > 0.5 }.map { fromTop($0.boundingBox) }
        let heads = (faces.results ?? []).map { fromTop($0.boundingBox) }

        var found: [CreateObject] = []
        if let seen = masks.results?.first {
            for instance in seen.allInstances {
                guard let mask = try? seen.generateScaledMaskForImage(forInstances: [instance], from: handler),
                      let object = cut(image, mask: mask) else { continue }
                found.append(object)
            }
        }
        // Too many at once is a crowd or a pattern: only what is large.
        found = Array(found.sorted { $0.fraction > $1.fraction }.prefix(most + 3))

        // What Vision saw and didn't cut out is looked at close up.
        let boxes = (standsOut.results?.first?.salientObjects ?? []).map { fromTop($0.boundingBox) }
        for box in CreateObjectPolicy.missed(pets.map(\.box) + bodies + boxes, found: found.map(\.box)).prefix(3) {
            guard let object = closeUp(box, in: full), !found.contains(where: { CreateObjectPolicy.isSame($0.box, object.box) }) else { continue }
            found.append(object)
        }

        let size = CGSize(width: full.width, height: full.height)
        found = found.filter { object in
            object.fraction >= CreateObjectPolicy.leastFraction &&
                max(object.box.width * size.width, object.box.height * size.height) >= CreateObjectPolicy.leastPixels
        }
        for i in found.indices {
            let box = found[i].box
            // A cat looking into the camera has a face too.
            let animals = pets.map(\.box).filter { CreateObjectPolicy.share(of: $0, in: box) > 0.6 }
            func isAnimals(_ seen: CGRect) -> Bool { animals.contains { CreateObjectPolicy.share(of: seen, in: $0) > 0.6 } }
            found[i].isPerson = bodies.contains { CreateObjectPolicy.share(of: $0, in: box) > 0.6 && CreateObjectPolicy.likeness($0, box) > 0.25 && !isAnimals($0) }
                || heads.contains { CreateObjectPolicy.share(of: $0, in: box) > 0.7 && $0.height > box.height * 0.08 && !isAnimals($0) }
        }
        let tallest = found.filter(\.isPerson).map { Double($0.box.height) }.max() ?? 0
        found.removeAll { $0.isPerson && CreateObjectPolicy.isPasserby(height: Double($0.box.height), tallest: tallest) }
        for i in found.indices {
            // Small ones are cut out again with all the pixels there are.
            let longest = max(found[i].box.width * CGFloat(image.width), found[i].box.height * CGFloat(image.height))
            if full.width > image.width, longest < SubjectCutout.maxEdge * 0.8, let sharper = closeUp(found[i].box, in: full),
               CreateObjectPolicy.likeness(sharper.box, found[i].box) > 0.7 {
                (found[i].image, found[i].cut) = (sharper.image, sharper.cut)
            }
            read(&found[i], in: full, pets: pets)
        }
        func weight(_ object: CreateObject) -> Double {
            CreateObjectPolicy.weight(object.box, fraction: object.fraction, isAlive: object.isPerson || object.signals.showsAnimal)
        }
        found.sort { weight($0) > weight($1) }
        // The main thing stays, whatever it is. The others need a name.
        found = found.enumerated().filter { at, object in
            // Legs alone, with the head outside the photo, are nobody to play with.
            at == 0 || (object.isPerson ? !object.cut.sides.contains(.top) : object.signals.likelyName != nil)
        }.map(\.element)
        return Array(found.prefix(most))
    }

    /// Says what one thing is: from its cut-out, and from the photo right
    /// around it, which knows that a white shape in the grass is a horse.
    private static func read(_ object: inout CreateObject, in full: CGImage, pets: [(label: String, box: CGRect)]) {
        let around = crop(full, to: CreateObjectPolicy.closeUp(object.box, margin: 0.06))
        object.around = around.flatMap { CreateSourceImage.redraw(UIImage(cgImage: $0), maxEdge: SubjectCutout.maxEdge, onWhite: true).cgImage }
        let alone = CreateSourceImage.redraw(UIImage(cgImage: object.image), maxEdge: SubjectCutout.maxEdge, onWhite: true).cgImage
        let views = (object.isPerson ? [alone] : [alone, object.around]).compactMap { $0 }
        let look = merge(views.map(look(at:)))
        let pet = pets.first { CreateObjectPolicy.share(of: $0.box, in: object.box) > 0.6 && CreateObjectPolicy.likeness($0.box, object.box) > 0.3 }?.label
        object.signals = signals(look, isPerson: object.isPerson, pet: pet)
        object.signals.cut = object.cut
        object.signals.color = CreateAssetReader.averageColor(object.image)
        if !object.isPerson, let alone { object.likeness = likeness(of: alone) }
    }

    /// The signals of one thing. A pet is a pet when the labels don't say
    /// that it is another animal: Vision's pets are only cats and dogs, and
    /// a horse alone looks like a dog to it.
    static func signals(_ look: Look, isPerson: Bool, pet: String?) -> CreateAssetSignals {
        var out = CreateAssetSignals(labels: look.sure, maybe: look.maybe, hasPeople: isPerson, hasSubject: true)
        if isPerson {
            // Nothing is said about somebody but what they have with them.
            func isTheirs(_ label: String) -> Bool {
                let words = Set(CreateWords.list(in: label).map(CreateWords.singular))
                return !words.isDisjoint(with: CreateWords.things) && words.isDisjoint(with: CreateWords.animals)
            }
            out.labels = ["people"] + look.sure.filter(isTheirs)
            out.maybe = []
        } else if let pet, isPet(pet, look) {
            out.labels = [pet] + out.labels.filter { $0 != pet }
        }
        return out
    }

    private static func isPet(_ pet: String, _ look: Look) -> Bool {
        let own = pet == "cat" ? ["cat", "feline"] : ["dog", "canine"]
        if own.contains(where: { (look.confidence[$0] ?? 0) > 0.1 }) { return true }
        let others = look.confidence.filter { label, sure in
            sure > 0.3 && !CreateWords.list(in: label).allSatisfy { ["animal", "mammal"].contains($0) || !CreateWords.animals.contains($0) }
        }
        return others.isEmpty
    }

    /// Two views of one thing: what either is certain of, and what both
    /// think is likely.
    static func merge(_ looks: [Look]) -> Look {
        var out = Look()
        for look in looks { out.confidence.merge(look.confidence) { max($0, $1) } }
        let sure = Set(looks.flatMap(\.sure))
        let order = out.confidence.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map(\.key)
        func isSure(_ label: String) -> Bool {
            sure.contains(label) || (out.confidence[label] ?? 0) >= 0.55
                || looks.count > 1 && looks.allSatisfy { ($0.confidence[label] ?? 0) >= 0.25 }
        }
        out.sure = Array(order.filter(isSure).prefix(12))
        out.maybe = Array(order.filter { !isSure($0) && (out.confidence[$0] ?? 0) > 0.1 }.prefix(8))
        return out
    }

    static func look(at image: CGImage) -> Look {
        let request = VNClassifyImageRequest()
        try? VNImageRequestHandler(cgImage: image, orientation: .up).perform([request])
        var out = Look()
        for seen in request.results ?? [] where seen.confidence > 0.05 {
            let label = seen.identifier.lowercased()
            out.confidence[label] = Double(seen.confidence)
            if seen.hasMinimumPrecision(0.8, forRecall: 0.01) { out.sure.append(label) }
        }
        return out
    }

    private static func likeness(of image: CGImage) -> [Float] {
        let request = VNGenerateImageFeaturePrintRequest()
        try? VNImageRequestHandler(cgImage: image, orientation: .up).perform([request])
        guard let print = request.results?.first as? VNFeaturePrintObservation, print.elementType == .float else { return [] }
        return print.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    // MARK: Video

    /// What the other frames of a video add: things that come into it later,
    /// and which way everything went between an early frame and a late one.
    static func follow(_ main: [CreateObject], early: CGImage?, late: CGImage?, most: Int = CreateObjectPolicy.most) -> [CreateObject] {
        var out = main
        let before = early.map { find(in: $0, full: $0) } ?? [], after = late.map { find(in: $0, full: $0) } ?? []
        for object in before + after where out.count < most {
            // Whether somebody in another frame is the same one is not
            // looked at, so people come from the main frame alone.
            guard !object.isPerson, object.cut.missing == 0, object.signals.likelyName != nil, match(object, in: out) == nil else { continue }
            out.append(object)
        }
        guard let early, let late, let camera = shift(from: early, to: late, around: (before + after).map(\.box)) else { return out }
        for i in out.indices {
            guard let a = match(out[i], in: before), let b = match(out[i], in: after) else { continue }
            out[i].heading = CreateObjectPolicy.heading(from: a.box, to: b.box, camera: camera)
            if ProcessInfo.processInfo.environment["PLOTS_DEBUG"] != nil { print("    \(out[i].signals.likelyName ?? "-") from \(a.box) to \(b.box), camera \(camera)") }
        }
        return out
    }

    /// The same thing in another frame: called the same, and looking alike.
    static func match(_ object: CreateObject, in others: [CreateObject]) -> CreateObject? {
        if object.isPerson {
            let people = others.filter(\.isPerson)
            return people.count == 1 ? people[0] : nil
        }
        return others.filter { !$0.isPerson }.compactMap { other -> (CreateObject, Double)? in
            guard let away = CreateSpot.distance(object.likeness, other.likeness) else { return nil }
            let isCalledSame = object.signals.likelyName != nil && object.signals.likelyName == other.signals.likelyName
            return away < (isCalledSame ? 0.95 : 0.55) ? (other, away) : nil
        }.min { $0.1 < $1.1 }?.0
    }

    /// How far the whole view moved, as a part of the frame: read next to
    /// the things in it, since something large that moves would pass for the
    /// camera. Nil when they leave too little room to tell.
    private static func shift(from early: CGImage, to late: CGImage, around things: [CGRect]) -> CGVector? {
        guard let ground = CreateObjectPolicy.ground(around: things),
              let a = crop(early, to: ground), let b = crop(late, to: ground) else { return nil }
        let request = VNTranslationalImageRegistrationRequest(targetedCGImage: a)
        try? VNImageRequestHandler(cgImage: b, orientation: .up).perform([request])
        guard let moved = request.results?.first?.alignmentTransform else { return nil }
        // It moves the early frame onto the late one, counted from the bottom.
        return CGVector(dx: moved.tx / CGFloat(max(1, early.width)), dy: -moved.ty / CGFloat(max(1, early.height)))
    }

    // MARK: Cutting

    /// Looks again at one part of a photo and cuts out what is there.
    private static func closeUp(_ box: CGRect, in full: CGImage) -> CreateObject? {
        let area = CreateObjectPolicy.closeUp(box)
        guard let part = crop(full, to: area), part.width > 32, part.height > 32 else { return nil }
        let request = VNGenerateForegroundInstanceMaskRequest(), handler = VNImageRequestHandler(cgImage: part, orientation: .up)
        try? handler.perform([request])
        guard let seen = request.results?.first else { return nil }
        var best: (object: CreateObject, fits: Double)?
        for instance in seen.allInstances {
            guard let mask = try? seen.generateScaledMaskForImage(forInstances: [instance], from: handler),
                  var object = cut(part, mask: mask) else { continue }
            let inPart = object.box
            object.box = CGRect(x: area.minX + inPart.minX * area.width, y: area.minY + inPart.minY * area.height,
                                width: inPart.width * area.width, height: inPart.height * area.height)
            object.fraction *= Double(area.width * area.height)
            // Cut by this view rather than by the photo: half of something.
            let isHalf = area.minX > 0 && inPart.minX < 0.01 || area.minY > 0 && inPart.minY < 0.01
                || area.maxX < 0.999 && inPart.maxX > 0.99 || area.maxY < 0.999 && inPart.maxY > 0.99
            let fits = CreateObjectPolicy.likeness(object.box, box)
            if !isHalf, fits > 0.35, fits > best?.fits ?? 0 { best = (object, fits) }
        }
        return best?.object
    }

    private static func crop(_ image: CGImage, to box: CGRect) -> CGImage? {
        image.cropping(to: CGRect(x: box.minX * CGFloat(image.width), y: box.minY * CGFloat(image.height),
                                  width: box.width * CGFloat(image.width), height: box.height * CGFloat(image.height)).integral)
    }

    private static func cut(_ image: CGImage, mask: CVPixelBuffer) -> CreateObject? {
        guard let stats = SubjectLifter.measure(mask), stats.fraction > 0.0005,
              let (out, _) = SubjectLifter.cut(image, mask: mask, stats: stats) else { return nil }
        let width = CGFloat(image.width), height = CGFloat(image.height)
        return CreateObject(
            image: out, box: CGRect(x: stats.box.minX / width, y: stats.box.minY / height,
                                    width: stats.box.width / width, height: stats.box.height / height),
            fraction: stats.fraction, cut: CreateCut.measure(out))
    }

    /// Vision counts from the bottom.
    private static func fromTop(_ box: CGRect) -> CGRect {
        CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height)
    }
}
