import UIKit

/// Everything a creator added and changed on Create. What they left alone
/// is recommended from it, so there is always a whole game to make.
struct CreateDraft {
    var pictures: [CreatePicture] = []
    var idea = ""
    var story = CreateStoryDraft()
    /// Only the answers the creator picked themselves.
    private(set) var own = TemplateSelection()

    /// The questions about who or what is in the game, and the role a
    /// picture has instead.
    static let castRoles: [String: CreateContentRole] = [
        "hero": .hero, "catch": .goodie, "dodge": .hazard, "meet": .friend, "trail": .place,
    ]

    func recommendation(in catalog: TemplateCatalog) -> CreateRecommendation {
        CreateRecommender.recommend(pieces: pictures.map { CreateRecommender.Piece($0) }, idea: idea,
                                    own: own, catalog: catalog)
    }

    func game(in catalog: TemplateCatalog) -> CreateGame {
        CreateGame(catalog: catalog, pictures: pictures, hasIdea: !typedIdea.isEmpty,
                   recommendation: recommendation(in: catalog))
    }

    // MARK: Changing the recommendation

    var isChanged: Bool { own != TemplateSelection() || pictures.contains { $0.role != nil } }

    func isChanged(_ question: String) -> Bool {
        own.isAnswered(question) ||
            Self.castRoles[question].map { role in pictures.contains { $0.role == role } } ?? false
    }

    mutating func useRecommendation() {
        own = TemplateSelection()
        for i in pictures.indices { pictures[i].role = nil }
    }

    /// Picks a ready-made answer.
    mutating func pick(_ answer: String, of question: String, in catalog: TemplateCatalog) {
        let now = recommendation(in: catalog)
        let play = now.selection.readyMadePlay(in: catalog)
        switch question {
        case "play": return own.pickPlay(answer, in: catalog)
        case "pack": return own.pickPack(answer, in: catalog)
        case "style": return own.pickStyle(answer, for: play, in: catalog)
        default: break
        }
        guard let asked = catalog.question(question) else { return }
        if ["hero", "catch", "dodge"].contains(question), !pictures.isEmpty, let role = Self.castRoles[question] {
            // It takes the part from the creator's pictures, which find
            // another. Next to pictures, one ready-made thing fills a part.
            for i in pictures.indices where pictures[i].role == role { pictures[i].role = nil }
            own.set([answer], of: asked, play: play, in: catalog)
            return
        }
        if ["meet", "trail"].contains(question),
           now.selection.picked(asked, play: play, in: catalog) == [answer] {
            own.clear(question)
            return
        }
        var picks = now.selection
        picks.pick(answer, of: asked, play: play, pack: picks.readyMadePack(in: catalog), in: catalog)
        own.set(picks.picked(asked, play: play, in: catalog), of: asked, play: play, in: catalog)
    }

    /// Gives a picture a part in the game. A full part makes room by letting
    /// its first picture go. Nil lets the recommendation decide.
    mutating func setRole(_ role: CreateContentRole?, for id: UUID, in catalog: TemplateCatalog?) {
        guard let index = pictures.firstIndex(where: { $0.id == id }) else { return }
        pictures[index].role = role
        guard let role, let catalog else { return }
        let others = recommendation(in: catalog).roles
        for (question, part) in Self.castRoles where part == role && ["hero", "catch", "dodge"].contains(question) {
            own.clear(question)
        }
        let holding = pictures.filter { $0.id != id && ($0.role == role || others[$0.id] == role) }
        guard holding.count >= CreateRecommender.most(role, in: catalog), let first = holding.first,
              let out = pictures.firstIndex(where: { $0.id == first.id }) else { return }
        pictures[out].role = role == .hero ? nil : .scenery
    }

    /// Taps a picture in a question's sheet: in, or out again.
    mutating func toggle(_ id: UUID, for question: String, in catalog: TemplateCatalog) {
        guard let role = Self.castRoles[question] else { return }
        let has = recommendation(in: catalog).roles[id] == role
        if has, role == .hero { return }
        setRole(has ? .scenery : role, for: id, in: catalog)
    }

    // MARK: Making it

    var typedIdea: String { CreateMakePolicy.trimmedIdea(idea) }

    /// With the questions there is always a game to make. Without them
    /// there has to be something of the creator's.
    func canMake(hasCatalog: Bool) -> Bool {
        hasCatalog || !typedIdea.isEmpty || CreateContentPolicy.usesKit(pictures: pictures, draft: story)
    }

    /// Everything the request says, exactly as the page shows it.
    struct Request {
        var content: BackendAPI.ContentKit?
        var intent: String
        var style: String?
        var template: BackendAPI.TemplatePick?
    }

    func request(in catalog: TemplateCatalog?) -> Request? {
        guard canMake(hasCatalog: catalog != nil) else { return nil }
        let game = catalog.map { self.game(in: $0) }
        let usesKit = CreateContentPolicy.usesKit(pictures: pictures, draft: story)
        let content = usesKit ? CreateContentPolicy.kit(
            pictures: pictures, roles: game?.recommendation.roles ?? [:], draft: story,
            hero: game?.members(.hero).first?.name ?? (typedIdea.isEmpty ? "a little hero" : typedIdea),
            keepsCutouts: catalog?.allowed.cutouts ?? false) : nil
        let title = CreateContentPolicy.bounded(CreateContentPolicy.cleaned(story.title), max: CreateContentPolicy.maxTitle)
        return Request(
            content: content, intent: typedIdea, style: game?.style?.id,
            template: game?.template(title: usesKit || title.isEmpty ? nil : title))
    }
}

/// Who or what plays a part: one of the creator's pictures, or ready-made.
enum CreateCastMember: Identifiable, Equatable {
    /// `isNamed` says the creator named it.
    case picture(id: UUID, image: UIImage, isCutout: Bool, name: String, isNamed: Bool)
    case art(TemplateCatalog.Item)

    var id: String {
        switch self {
        case .picture(let id, _, _, _, _): id.uuidString
        case .art(let item): item.art
        }
    }

    var name: String {
        switch self {
        case .picture(_, _, _, let name, _): name
        case .art(let item): item.name
        }
    }

    /// "Mochi", but "the cat".
    var spokenName: String {
        if case .picture(_, _, _, let name, true) = self { name } else { "the \(name)" }
    }
}

/// The game as it would be made now.
struct CreateGame {
    let catalog: TemplateCatalog
    let pictures: [CreatePicture]
    let hasIdea: Bool
    let recommendation: CreateRecommendation

    var selection: TemplateSelection { recommendation.selection }
    var play: TemplateCatalog.Play? { selection.readyMadePlay(in: catalog) }
    var pack: TemplateCatalog.Pack? { selection.readyMadePack(in: catalog) }
    var style: TemplateCatalog.Style? { selection.style(for: play, in: catalog) }

    private func own(_ role: CreateContentRole) -> [CreateCastMember] {
        pictures.enumerated().compactMap { index, picture in
            guard recommendation.roles[picture.id] == role else { return nil }
            let name = picture.name(as: role)
            return .picture(id: picture.id, image: picture.shownImage(as: role),
                            isCutout: picture.shownCutout(as: role) != nil,
                            name: name ?? "picture \(index + 1)",
                            isNamed: name == nil || !CreateContentPolicy.cleaned(picture.caption).isEmpty)
        }
    }

    private func readyMade(_ question: String) -> [CreateCastMember] {
        selection.cast(question, play: play, pack: pack, in: catalog).map(CreateCastMember.art)
    }

    /// Whether the creator's idea alone says who has a part: its words
    /// name nobody ready-made, so the generator draws them.
    func isFromIdea(_ question: String) -> Bool {
        guard hasIdea, pictures.isEmpty, let asked = catalog.question(question) else { return false }
        return !catalog.choices(asked, for: play).isEmpty && selection.picked(asked, play: play, in: catalog).isEmpty
    }

    /// Everyone in a part. Next to the creator's pictures, a part none of
    /// them has is filled by one ready-made thing.
    func members(_ role: CreateContentRole) -> [CreateCastMember] {
        let mine = own(role)
        switch role {
        case .place, .scenery: return mine
        case .friend: return mine + readyMade("meet")
        case .hero, .goodie, .hazard:
            guard mine.isEmpty else { return mine }
            let question = role == .hero ? "hero" : role == .goodie ? "catch" : "dodge"
            guard !isFromIdea(question) else { return [] }
            let usual = readyMade(question)
            return pictures.isEmpty ? usual : Array(usual.prefix(1))
        }
    }

    /// The name the game gets by itself, when the app knows it.
    var usualTitle: String? {
        guard pictures.isEmpty, !hasIdea, !selection.isRecast(play: play, pack: pack, in: catalog) else { return nil }
        return play.flatMap { pack?.titles[$0.id] }
    }

    /// The answers as they are sent. A part that pictures have is left out.
    func template(title: String?) -> BackendAPI.TemplatePick? {
        guard let play, let pack else { return nil }
        return BackendAPI.TemplatePick(play: play.id, pack: pack.id, title: title) { id in
            guard let question = catalog.question(id) else { return [] }
            if ["hero", "catch", "dodge"].contains(id), let role = CreateDraft.castRoles[id], !own(role).isEmpty { return [] }
            return selection.picked(question, play: play, in: catalog)
        }
    }

    /// The whole game in words, for VoiceOver.
    func spoken(title: String) -> String {
        func the(_ role: CreateContentRole) -> String { members(role).map(\.spokenName).joined(separator: " and ") }
        var parts = ["Your game: \(title)."]
        if let play { parts.append("\(play.name).") }
        if !members(.hero).isEmpty { parts.append("You are \(the(.hero)).") }
        if !members(.goodie).isEmpty { parts.append("You collect \(the(.goodie)).") }
        if !members(.hazard).isEmpty { parts.append("In the way: \(the(.hazard)).") }
        if !members(.friend).isEmpty { parts.append("Friends: \(the(.friend)).") }
        if !members(.place).isEmpty { parts.append("It happens in \(the(.place)).") }
        else if let pack { parts.append("It happens in \(pack.name).") }
        if let style { parts.append("Look: \(style.name).") }
        return parts.joined(separator: " ")
    }
}
