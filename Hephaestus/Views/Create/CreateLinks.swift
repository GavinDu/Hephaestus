import CoreGraphics
import Foundation

/// How two things a creator added belong together.
struct CreateLink: Equatable {
    enum Kind: String, CaseIterable {
        /// Somebody has it with them.
        case holds
        /// Somebody sits or stands on it.
        case rides
        /// One runs after the other, in a video.
        case chases
        /// Right next to each other.
        case beside
        /// In the same photo.
        case together
        /// One goes after the other in any story: a cat and a fish.
        case likes
        /// The same toy or pet in two photos.
        case same
    }

    var kind: Kind
    var from: UUID
    var to: UUID

    /// How much a plot may lean on it.
    var weight: Double {
        switch kind {
        case .chases: 2.2
        case .rides: 2.0
        case .holds: 1.8
        case .beside: 1.2
        case .likes: 1.0
        case .together: 0.8
        case .same: 0
        }
    }

    func joins(_ a: UUID, _ b: UUID) -> Bool { from == a && to == b || from == b && to == a }
}

/// Finds the links by rule: where things are in a photo, which way they go
/// in a video, how alike they look, and what goes with what. No model is
/// asked, and the same photos always give the same links.
enum CreateLinks {
    typealias Piece = CreateRecommender.Piece

    static func find(_ pieces: [Piece], fit: CreateFit, catalog: TemplateCatalog) -> [CreateLink] {
        var out: [CreateLink] = []
        for (i, a) in pieces.enumerated() {
            for b in pieces.dropFirst(i + 1) {
                if isSame(a, b, fit: fit) {
                    out.append(CreateLink(kind: .same, from: a.id, to: b.id))
                    continue
                }
                if let link = inPhoto(a, b, fit: fit) { out.append(link) }
                if likes(a, b, fit: fit, catalog: catalog) { out.append(CreateLink(kind: .likes, from: a.id, to: b.id)) }
                else if likes(b, a, fit: fit, catalog: catalog) { out.append(CreateLink(kind: .likes, from: b.id, to: a.id)) }
            }
        }
        return out
    }

    // MARK: Within a photo

    /// What two things of one photo or video have to do with each other.
    static func inPhoto(_ a: Piece, _ b: Piece, fit: CreateFit) -> CreateLink? {
        guard let one = a.signals.spot, let two = b.signals.spot, one.photo == two.photo, !a.isPlace, !b.isPlace else { return nil }
        func link(_ kind: CreateLink.Kind, _ x: Piece, _ y: Piece) -> CreateLink { CreateLink(kind: kind, from: x.id, to: y.id) }

        // A ball that rolls behind a dog isn't after it.
        if let after = chaser(one, two), isAlive(after ? a : b) { return after ? link(.chases, a, b) : link(.chases, b, a) }
        for (x, y, on, under) in [(a, b, one.box, two.box), (b, a, two.box, one.box)] where isAlive(x) {
            if canCarry(x, y, fit: fit), sitsOn(on, under) { return link(.rides, x, y) }
            if !isAlive(y), holds(on, under) { return link(.holds, x, y) }
        }
        return link(isBeside(one.box, two.box) ? .beside : .together, a, b)
    }

    /// Whether the first goes after the second; nil when neither does.
    static func chaser(_ a: CreateSpot, _ b: CreateSpot) -> Bool? {
        guard let x = a.heading, let y = b.heading, x.dx * y.dx + x.dy * y.dy > 0 else { return nil }
        let gap = CGVector(dx: b.box.midX - a.box.midX, dy: b.box.midY - a.box.midY)
        let ahead = gap.dx * (x.dx + y.dx) + gap.dy * (x.dy + y.dy)
        return ahead == 0 ? nil : ahead > 0
    }

    /// Something small, mostly within somebody's outline.
    static func holds(_ body: CGRect, _ thing: CGRect) -> Bool {
        CreateObjectPolicy.share(of: thing, in: body) > 0.5 && max(thing.width, thing.height) < 0.7 * max(body.width, body.height)
    }

    /// Above it, and reaching into it from the top.
    static func sitsOn(_ rider: CGRect, _ ride: CGRect) -> Bool {
        let across = min(rider.maxX, ride.maxX) - max(rider.minX, ride.minX)
        return across > 0.5 * rider.width && rider.midY < ride.midY - 0.1 * ride.height
            && rider.maxY > ride.minY + 0.15 * ride.height && rider.maxY < ride.maxY + 0.1 * ride.height
    }

    static func isBeside(_ a: CGRect, _ b: CGRect) -> Bool {
        let dx = max(0, max(a.minX, b.minX) - min(a.maxX, b.maxX)), dy = max(0, max(a.minY, b.minY) - min(a.maxY, b.maxY))
        let size = min(max(a.width, a.height), max(b.width, b.height))
        return hypot(dx, dy) < 0.5 * size
    }

    // MARK: Between photos

    /// One toy or pet in two photos: called the same and looking alike.
    /// Whether two photos show the same person is never looked at.
    static func isSame(_ a: Piece, _ b: Piece, fit: CreateFit) -> Bool {
        guard !a.isPerson, !b.isPerson, !a.isPlace, !b.isPlace, a.caption.isEmpty, b.caption.isEmpty,
              let one = a.signals.spot, let two = b.signals.spot, one.photo != two.photo,
              let kind = fit.main(a.id)?.subject.id, kind == fit.main(b.id)?.subject.id,
              let away = CreateSpot.distance(one.likeness, two.likeness) else { return false }
        return away < 0.5
    }

    /// Whether `b` is something `a` would go after. The server says what each
    /// kind of thing likes, and the app adds a few that need no art of ours.
    static func likes(_ a: Piece, _ b: Piece, fit: CreateFit, catalog: TemplateCatalog) -> Bool {
        guard isAlive(a), !b.isPlace, !b.isPerson, let who = subject(a, fit), let what = fit.main(b.id)?.subject, who.id != what.id else { return false }
        if fond[who.id]?.contains(what.id) == true { return true }
        guard what.alive != true, let choices = catalog.question("catch")?.choices else { return false }
        return (who.goes["catch"] ?? []).prefix(2).contains { answer in
            guard let words = choices.first(where: { $0.id == answer })?.words else { return false }
            return !Set(words).isDisjoint(with: what.words)
        }
    }

    private static let fond: [String: Set<String>] = [
        "person": ["ball", "bike", "toy", "music", "book", "sweets", "boat", "aircraft"],
        "dog": ["ball", "toy", "meal"], "cat": ["fish", "toy", "bird"], "horse": ["fruit", "vegetables", "flower"],
        "rabbit": ["vegetables", "flower", "fruit"], "small pet": ["vegetables", "fruit", "sweets"],
        "farm animal": ["fruit", "vegetables", "flower"], "bear": ["sweets", "fruit", "fish"], "bug": ["flower", "fruit"],
        "penguin": ["fish"], "bird": ["fruit", "bug"], "wild animal": ["fruit"], "sea animal": ["fish"],
    ]

    // MARK: Kinds

    static func isAlive(_ p: Piece) -> Bool { p.isPerson || p.isAnimal }

    /// Somebody is a person, whatever they hold.
    static func subject(_ p: Piece, _ fit: CreateFit) -> TemplateCatalog.Subject? {
        p.isPerson ? fit.found.first { $0.piece == p.id && $0.subject.id == "person" }?.subject ?? fit.person : fit.main(p.id)?.subject
    }

    static let vehicles: Set<String> = ["bike", "boat", "car", "train", "aircraft", "rocket"]

    /// Whether the second can take the first along.
    static func canCarry(_ rider: Piece, _ ride: Piece, fit: CreateFit) -> Bool {
        guard let kind = fit.main(ride.id)?.subject.id, !ride.isPerson else { return false }
        return vehicles.contains(kind) || kind == "horse" && rider.isPerson
    }
}
