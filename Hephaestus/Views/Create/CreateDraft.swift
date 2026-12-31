import UIKit

/// Everything a creator added and changed on Create. What they left alone
/// is recommended from it, so there is always a whole game to make.
struct CreateDraft {
    var pictures: [CreatePicture] = []
    var idea = ""
    var story = CreateStoryDraft()
    /// Only the answers the creator picked themselves.
    private(set) var own = TemplateSelection()
    /// The suggested set they tapped, or the last lucky one; nil is the
    /// recommended game. Their own answers, words and pictures come on top.
    private(set) var preset: CreatePreset?
    /// How often Feel lucky was tapped since the last suggestion, and what
    /// makes one creator's luck differ from another's.
    private(set) var luck = 0
    var seed = UInt64.random(in: .min ... .max)

    /// The questions about who or what is in the game, and the role a
    /// picture has instead.
    static let castRoles: [String: CreateContentRole] = [
        "hero": .hero, "catch": .goodie, "dodge": .hazard, "meet": .friend, "trail": .place,
    ]

    /// How many photos and videos there are, whatever was found in them.
    var photoCount: Int { pictures.count { !$0.isPart } }

    /// Adds everything found in a photo or a video. There is room for `most`
    /// pictures in a game, and a photo goes before one more thing found in
    /// another.
    mutating func add(_ found: [CreatePicture], most: Int) {
        pictures += found
        while pictures.count > most {
            var parts: [UUID: Int] = [:]
            for p in pictures where p.isPart { if let photo = p.signals.spot?.photo { parts[photo, default: 0] += 1 } }
            let crowded = parts.values.max() ?? 0
            guard let last = pictures.lastIndex(where: { p in
                p.isPart && p.role == nil && p.caption.isEmpty && (p.signals.spot.map { parts[$0.photo] == crowded } ?? true)
            }) ?? pictures.lastIndex(where: \.isPart) else { break }
            pictures.remove(at: last)
        }
    }

    /// Takes a picture out, and with a photo everything found in it.
    mutating func remove(_ id: UUID) {
        guard let gone = pictures.first(where: { $0.id == id }) else { return }
        let photo = gone.isPart ? nil : gone.signals.spot?.photo
        pictures.removeAll { $0.id == id || photo != nil && $0.isPart && $0.signals.spot?.photo == photo }
        if !hasOwnThings { forgetSuggestion() }
    }

    private var pieces: [CreateRecommender.Piece] { pictures.map { CreateRecommender.Piece($0) } }

    func recommendation(in catalog: TemplateCatalog) -> CreateRecommendation { game(in: catalog).recommendation }

    /// The plots their pictures make, best first.
    func plots(in catalog: TemplateCatalog) -> [CreatePlot] {
        CreatePlots.find(pieces: pieces, idea: idea, own: own, catalog: catalog, fit: CreateFit(pieces: pieces, idea: idea, catalog: catalog))
    }

    func game(in catalog: TemplateCatalog) -> CreateGame { game(in: catalog, preset: hasOwnThings ? preset : nil) }

    private func game(in catalog: TemplateCatalog, preset: CreatePreset?) -> CreateGame {
        let fit = CreateFit(pieces: pieces, idea: idea, catalog: catalog)
        // The best plot is the recommended game, unless their own idea is
        // about something else. A plot that a change left without its cast
        // makes room for the best one.
        let plots = CreatePlots.find(pieces: pieces, idea: idea, own: own, catalog: catalog, fit: fit)
        let best = plots.first.flatMap { CreatePlots.suits($0, idea: idea) ? $0 : nil }
        let plot = preset?.plot.flatMap { id in plots.first { $0.id == id } } ?? (preset == nil || preset?.plot != nil ? best : nil)
        let given = preset ?? plot.map { CreatePlots.preset(for: $0, in: catalog) }
        var game = CreateGame(
            catalog: catalog, pictures: pictures, hasIdea: !typedIdea.isEmpty,
            recommendation: CreateRecommender.recommend(
                pieces: pieces, idea: idea, own: own, catalog: catalog, preset: given, fit: fit, plot: plot),
            fit: fit, words: preset?.words ?? 0, idea: idea, plot: plot)
        if let why = game.plotReason { game.recommendation.reason = why }
        return game
    }

    // MARK: Suggestions

    /// Something of the creator's to suggest from.
    var hasOwnThings: Bool { !pictures.isEmpty || !typedIdea.isEmpty }

    /// Whole games that fit what they added, the recommended one first. A
    /// backend that doesn't say what goes with what has none.
    func suggestions(in catalog: TemplateCatalog) -> [CreateSuggestion] {
        guard hasOwnThings, catalog.subjects?.isEmpty == false else { return [] }
        let plots = plots(in: catalog)
        // With an idea of their own that no plot is about, theirs goes first.
        let first: [CreatePreset] = plots.first.map { CreatePlots.suits($0, idea: idea) } == true ? [] : [CreatePreset()]
        let ideas = plots.isEmpty ? CreatePresets.ideas(pieces: pieces, idea: idea, own: own, catalog: catalog)
            : Array((first + plots.map { CreatePlots.preset(for: $0, in: catalog) }).prefix(3))
        var out: [CreateSuggestion] = []
        for (i, idea) in ideas.enumerated() {
            var preset = idea
            var game = game(in: catalog, preset: i == 0 ? nil : preset)
            // Two ideas go by the same name only when there is no other.
            for _ in 0..<(game.play?.titles?.count ?? 0)
            where i > 0 && out.contains(where: { $0.game.suggestedTitle == game.suggestedTitle }) {
                preset.words += 1
                game = self.game(in: catalog, preset: preset)
            }
            guard !out.contains(where: { $0.game.selection == game.selection && $0.game.recommendation.roles == game.recommendation.roles && $0.game.plot?.id == game.plot?.id }) else { continue }
            out.append(CreateSuggestion(id: i, preset: i == 0 ? nil : preset, game: game))
        }
        return out
    }

    mutating func choose(_ suggestion: CreateSuggestion) {
        preset = suggestion.preset
        luck = 0
    }

    /// Once nothing of theirs is left, neither is what was suggested from it.
    mutating func forgetSuggestion() {
        preset = nil
        luck = 0
    }

    var isLucky: Bool { luck > 0 && hasOwnThings }

    /// Another whole set of ready-made answers that fits, never the one on
    /// the page. Whatever the creator chose, wrote or added stays.
    @discardableResult
    mutating func feelLucky(in catalog: TemplateCatalog) -> Bool {
        let now = game(in: catalog), ideas = suggestions(in: catalog).map(\.game)
        let shown = ideas.map(\.selection), names = ([now] + ideas).compactMap(\.suggestedTitle)
        let plots = plots(in: catalog)
        var spare: (preset: CreatePreset, luck: Int, isRenamed: Bool)?
        for _ in 0..<8 {
            guard var next = CreatePresets.lucky(taps: luck + 1, seed: seed, pieces: pieces, idea: idea, own: own, catalog: catalog) else { break }
            luck += 1
            if !plots.isEmpty { next.plot = plots[luck % plots.count].id }
            let game = game(in: catalog, preset: next)
            guard game.selection != now.selection else { continue }
            // The suggested games are on the page already, and so are their
            // names.
            if !names.contains(game.suggestedTitle ?? ""), !shown.contains(where: { $0.playID == game.selection.playID && $0.packID == game.selection.packID && $0.styleID == game.selection.styleID && $0.answers["adventure"] == game.selection.answers["adventure"] }) {
                preset = next
                return true
            }
            let isRenamed = game.suggestedTitle != now.suggestedTitle
            if spare == nil || isRenamed && spare?.isRenamed == false { spare = (next, luck, isRenamed) }
        }
        guard let spare else {
            if preset == nil { luck = 0 }
            return false
        }
        // The next tap goes on from there.
        preset = spare.preset
        luck = spare.luck
        return true
    }

    // MARK: Changing the recommendation

    var isChanged: Bool { own != TemplateSelection() || pictures.contains { $0.role != nil } || hasOwnThings && preset != nil }

    func isChanged(_ question: String) -> Bool {
        own.isAnswered(question) ||
            Self.castRoles[question].map { role in pictures.contains { $0.role == role } } ?? false
    }

    mutating func useRecommendation() {
        own = TemplateSelection()
        preset = nil
        luck = 0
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
        if asked.mixes, let role = Self.castRoles[question], [.goodie, .hazard].contains(role) {
            mix(answer, of: asked, as: role, in: catalog)
            return
        }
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

    /// Puts one more ready-made thing in a part, next to the creator's
    /// pictures, or takes it out again. Something always stays. One too many
    /// takes the place of the first ready-made one, or else of the first
    /// picture they put there.
    private mutating func mix(_ answer: String, of asked: TemplateCatalog.Question, as role: CreateContentRole,
                              in catalog: TemplateCatalog) {
        let game = game(in: catalog)
        guard catalog.choices(asked, for: game.play).contains(where: { $0.id == answer }) else { return }
        let pictured = pictures.filter { game.recommendation.roles[$0.id] == role }
        var picks = game.readyMadeIDs(asked.id)
        if let at = picks.firstIndex(of: answer) {
            if picks.count + pictured.count > 1 { picks.remove(at: at) }
        } else {
            picks.append(answer)
            let chosen = pictured.filter { $0.role == role }
            let room = asked.limit - chosen.count
            if room < 1, let out = pictures.firstIndex(where: { $0.id == chosen.first?.id }) { pictures[out].role = .scenery }
            picks = Array(picks.suffix(max(1, room)))
        }
        if picks.isEmpty { own.clear(asked.id) } else { own.set(picks, of: asked, play: game.play, in: catalog) }
    }

    /// Gives a picture a part in the game. A full part makes room by letting
    /// its first ready-made thing go, or else its first picture. Nil lets the
    /// recommendation decide.
    mutating func setRole(_ role: CreateContentRole?, for id: UUID, in catalog: TemplateCatalog?) {
        guard let index = pictures.firstIndex(where: { $0.id == id }) else { return }
        pictures[index].role = role
        guard let role, let catalog else { return }
        let now = game(in: catalog), others = now.recommendation.roles
        var picks: [String] = [], asked: TemplateCatalog.Question?
        for (question, part) in Self.castRoles where part == role && ["hero", "catch", "dodge"].contains(question) {
            picks = CreateRecommender.ownPicks(question, play: now.play, own: own, catalog: catalog)
            if picks.isEmpty { own.clear(question) } else { asked = catalog.question(question) }
        }
        let holding = pictures.filter { $0.id != id && ($0.role == role || others[$0.id] == role) }
        guard holding.count + picks.count >= CreateRecommender.most(role, in: catalog) else { return }
        if let asked {
            if picks.count == 1 { own.clear(asked.id) } else { own.set(Array(picks.dropFirst()), of: asked, play: now.play, in: catalog) }
            return
        }
        guard let first = holding.first,
              let out = pictures.firstIndex(where: { $0.id == first.id }) else { return }
        pictures[out].role = role == .hero ? nil : .scenery
    }

    /// Taps a picture in a question's sheet: in, or out again.
    mutating func toggle(_ id: UUID, for question: String, in catalog: TemplateCatalog) {
        guard let role = Self.castRoles[question] else { return }
        let now = game(in: catalog), has = now.recommendation.roles[id] == role
        if has, role == .hero { return }
        if !has, let asked = catalog.question(question), asked.mixes, !own.isAnswered(question) {
            // What is in the part already stays next to it.
            own.set(now.readyMadeIDs(question), of: asked, play: now.play, in: catalog)
        }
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
        // The name on the page is the one that is sent.
        let typed = CreateContentPolicy.cleaned(story.title)
        let title = CreateContentPolicy.bounded(typed.isEmpty ? game?.suggestedTitle ?? "" : typed, max: CreateContentPolicy.maxTitle)
        var story = story
        story.title = title
        // The plot's own lines go along as suggested, and never as theirs.
        let hasBeats = story.beats.contains { !CreateContentPolicy.cleaned($0.text).isEmpty }
        let plot = hasBeats ? nil : game?.plot
        let isTold = plot != nil && game?.plotBeats != nil
        if isTold { story.beats = game?.plotBeats?.map { CreateStoryBeat(text: $0) } ?? [] }
        if let plot, story.mood == nil { story.mood = plot.mood }
        let usesKit = CreateContentPolicy.usesKit(pictures: pictures, draft: story)
        var content = usesKit ? CreateContentPolicy.kit(
            pictures: pictures, roles: game?.recommendation.roles ?? [:], draft: story,
            hero: game?.members(.hero).first?.name ?? (typedIdea.isEmpty ? "a little hero" : typedIdea),
            keepsCutouts: catalog?.allowed.cutouts ?? false,
            drawsFigures: catalog?.allowed.figures ?? false) : nil
        if isTold {
            content?.story_from = "suggested"
            for i in content?.assets.indices ?? 0..<0 where content?.assets[i].role == CreateContentRole.friend.rawValue && content?.assets[i].caption == nil {
                content?.assets[i].caption = "friend"
            }
        }
        if game?.plot != nil, let last = game?.plot?.other, let at = pictures.firstIndex(where: { $0.id == last }),
           content?.assets[at].role == CreateContentRole.friend.rawValue {
            content?.assets[at].at = "end"
        }
        return Request(
            content: content, intent: typedIdea, style: game?.style?.id,
            template: game?.template(title: usesKit || title.isEmpty ? nil : title))
    }
}

/// One whole game to choose, shown as it would be made.
struct CreateSuggestion: Identifiable {
    let id: Int
    /// Nil for the recommended one.
    let preset: CreatePreset?
    let game: CreateGame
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
    var recommendation: CreateRecommendation
    let fit: CreateFit
    /// Which of the names for its way to play it uses.
    var words = 0
    var idea = ""
    /// The story that links their pictures.
    var plot: CreatePlot?

    var selection: TemplateSelection { recommendation.selection }
    var play: TemplateCatalog.Play? { selection.readyMadePlay(in: catalog) }
    var pack: TemplateCatalog.Pack? { selection.readyMadePack(in: catalog) }
    var style: TemplateCatalog.Style? { selection.style(for: play, in: catalog) }

    private func own(_ role: CreateContentRole) -> [CreateCastMember] {
        pictures.enumerated().compactMap { index, picture in
            guard recommendation.roles[picture.id] == role else { return nil }
            let name = picture.name(as: role)
            var shown = picture
            if role != .place, let whole = CreateStandIn.cutout(for: picture, among: pictures) { shown.cutout = whole }
            return .picture(id: picture.id, image: shown.shownImage(as: role), isCutout: shown.isShownCutOut(as: role),
                            name: name ?? "picture \(index + 1)",
                            isNamed: name == nil || !CreateContentPolicy.cleaned(picture.caption).isEmpty)
        }
    }

    private func readyMade(_ question: String) -> [CreateCastMember] {
        guard let asked = catalog.question(question), asked.choices != nil else {
            // An older backend asks nothing about its cast.
            let usual = selection.cast(question, play: play, pack: pack, in: catalog).map(CreateCastMember.art)
            return pictures.isEmpty ? usual : Array(usual.prefix(1))
        }
        let offered = catalog.choices(asked, for: play)
        return readyMadeIDs(question).compactMap { id in
            guard let choice = offered.first(where: { $0.id == id }), let art = choice.art else { return nil }
            return CreateCastMember.art(TemplateCatalog.Item(name: choice.name, art: art))
        }
    }

    /// Whether the creator's idea alone says who has a part: its words
    /// name nobody ready-made, so the generator draws them.
    func isFromIdea(_ question: String) -> Bool {
        guard hasIdea, pictures.isEmpty, let asked = catalog.question(question) else { return false }
        return !catalog.choices(asked, for: play).isEmpty && selection.picked(asked, play: play, in: catalog).isEmpty
    }

    /// The ready-made answers that are in the game. Next to the creator's
    /// pictures, a part none of them has gets what goes with them, or else
    /// one thing of the world's own.
    func readyMadeIDs(_ question: String) -> [String] {
        guard let asked = catalog.question(question), !isFromIdea(question) else { return [] }
        let picked = selection.picked(asked, play: play, in: catalog)
        if let role = CreateDraft.castRoles[question], ["hero", "catch", "dodge"].contains(question) {
            if !own(role).isEmpty { return asked.mixes ? picked : [] }
            if !pictures.isEmpty, picked.isEmpty || !asked.mixes {
                return Array(selection.shown(asked, play: play, pack: pack, in: catalog).prefix(1))
            }
        }
        return selection.shown(asked, play: play, pack: pack, in: catalog)
    }

    /// Everyone in a part, the creator's pictures first.
    func members(_ role: CreateContentRole) -> [CreateCastMember] {
        let mine = own(role)
        switch role {
        case .place, .scenery: return mine
        case .friend: return mine + readyMade("meet")
        case .hero, .goodie, .hazard:
            let question = role == .hero ? "hero" : role == .goodie ? "catch" : "dodge"
            guard mine.isEmpty || catalog.question(question)?.mixes == true else { return mine }
            return isFromIdea(question) ? [] : mine + readyMade(question)
        }
    }

    /// The name the game gets by itself, when the app knows it.
    var usualTitle: String? {
        guard pictures.isEmpty, !hasIdea, !selection.isRecast(play: play, pack: pack, in: catalog) else { return nil }
        return play.flatMap { pack?.titles[$0.id] }
    }

    // MARK: In words

    /// Who plays, in a sentence and in a title. Somebody in a picture that
    /// the creator didn't name stays "our hero".
    private var heroWords: (spoken: String, title: String?) {
        guard let hero = members(.hero).first else { return ("our hero", nil) }
        switch hero {
        case .art(let item): return ("the \(item.name)", CreateWording.titled(item.name))
        case .picture(let id, _, _, _, _):
            guard let picture = pictures.first(where: { $0.id == id }) else { return ("our hero", nil) }
            let own = CreateWording.name(in: picture.caption)
            if !own.isEmpty { return (own.first?.isUppercase == true ? own : "the \(own)", CreateWording.titled(own)) }
            guard let plain = picture.plainName(as: .hero) else { return ("our hero", nil) }
            return ("the \(plain)", CreateWording.titled(plain))
        }
    }

    /// What is collected or avoided: "the ball", "fish and yarn balls". And
    /// what the first of them is called: one, and more than one.
    private func things(_ role: CreateContentRole) -> (spoken: String, one: String, many: String)? {
        let all = members(role)
        guard !all.isEmpty else { return nil }
        let choices = catalog.question(role == .goodie ? "catch" : "dodge")?.choices ?? []
        let unnamed = role == .goodie ? (one: "treasure", many: "treasures") : (one: "trouble", many: "trouble")
        let named: [(spoken: String, one: String, many: String)] = all.map { member in
            switch member {
            case .art(let item):
                let many = choices.first { $0.art == item.art }?.many ?? CreateWording.several(item.name)
                return (many, item.name, many)
            case .picture(let id, _, _, _, _):
                let picture = pictures.first { $0.id == id }
                let own = CreateWording.name(in: picture?.caption ?? "")
                // Bouncy is one of a kind, and a ball falls more than once.
                if own.first?.isUppercase == true { return (own, own, own) }
                let plain = own.isEmpty ? picture?.plainName(as: role) ?? "" : own
                if plain.isEmpty { return ("your picture", unnamed.one, unnamed.many) }
                // Fruit that is after fruit wants more of it.
                let isLikeHero = heroWords.spoken == "the \(plain)"
                return (isLikeHero ? "more \(CreateWording.several(plain))" : "the \(plain)", plain, CreateWording.several(plain))
            }
        }
        var spoken: [String] = []
        for thing in named where !spoken.contains(thing.spoken) { spoken.append(thing.spoken) }
        if spoken.count > 2 { spoken = Array(spoken.prefix(2)) + ["more"] }
        return (CreateRecommender.list(spoken), named[0].one, named[0].many)
    }

    /// What the picture in a part shows: the hero itself, or where the first
    /// place is.
    private func shown(as role: CreateContentRole) -> TemplateCatalog.Subject? {
        guard case .picture(let id, _, _, _, _)? = own(role).first else { return nil }
        if role == .hero, let picture = pictures.first(where: { $0.id == id }), CreateRecommender.Piece(picture).isPerson {
            // Whatever they hold or wear, a person is who plays.
            return catalog.subjects?.first { $0.id == "person" }
        }
        return fit.found.first { $0.piece == id && ($0.subject.place != nil) == (role == .place) }?.subject
    }

    /// The place in their photo, in a title ("Tower").
    private var spot: String? {
        guard case .picture(let id, _, _, _, _)? = own(.place).first,
              let name = pictures.first(where: { $0.id == id })?.name(as: .place) else { return nil }
        return CreateWording.titled(CreateWording.name(in: name))
    }

    /// "in the garden", or where their photo was taken when that is plain.
    private var placeWords: String {
        let photos = members(.place).compactMap { UUID(uuidString: $0.id) }
        guard let first = photos.first else { return pack?.place ?? "" }
        return fit.found.first { $0.piece == first && $0.subject.place != nil }?.subject.place ?? ""
    }

    private var slots: [String: String?] {
        let hero = heroWords
        // What only their idea names is drawn from it, and not known here.
        let goodies = things(.goodie) ?? (isFromIdea("catch") ? ("treasures", "treasure", "treasures") : nil)
        let hazards = things(.hazard) ?? (isFromIdea("dodge") ? ("trouble", "trouble", "trouble") : nil)
        return ["hero": hero.spoken, "catch": goodies?.spoken, "dodge": hazards?.spoken, "place": placeWords,
                "Hero": hero.title, "Thing": goodies.map { CreateWording.titled($0.one) },
                "Catch": goodies.map { CreateWording.titled($0.many) }, "Dodge": hazards.map { CreateWording.titled($0.many) },
                "Place": placeWords.isEmpty ? nil : CreateWording.titled(placeWords), "Spot": spot]
    }

    /// What happens in it, in a sentence with their own cast.
    var pitch: String? { plot.flatMap { CreateWording.fill($0.premise, with: plotSlots) } ?? play?.pitch.flatMap { CreateWording.fill($0, with: slots) } }

    /// What it would be called, once there is something of theirs in it.
    var suggestedTitle: String? {
        if let plotTitle { return plotTitle }
        guard !pictures.isEmpty || hasIdea, let titles = play?.titles, !titles.isEmpty else { return nil }
        let slots = slots
        // A name with something of theirs in it goes before one without.
        let theirs = ownSlots
        let turned = (0..<titles.count).map { titles[($0 + words) % titles.count] }
        let first = turned.filter { title in theirs.contains { title.contains("{\($0)}") } }
        return (first + turned.filter { !first.contains($0) }).lazy
            .compactMap { CreateWording.fill($0, with: slots) }
            .first { $0.unicodeScalars.count <= CreateContentPolicy.maxTitle }
    }

    /// The slots of a title that something in their pictures fills.
    private var ownSlots: [String] {
        guard !pictures.isEmpty else { return [] }
        var out: [String] = []
        if !own(.hero).isEmpty, heroWords.title != nil { out.append("Hero") }
        if own(.goodie).contains(where: isCalled) { out += ["Thing", "Catch"] }
        if own(.hazard).contains(where: isCalled) { out.append("Dodge") }
        if spot != nil { out.append("Spot") }
        if out.isEmpty, !own(.place).isEmpty, !placeWords.isEmpty { out.append("Place") }
        return out
    }

    private func isCalled(_ member: CreateCastMember) -> Bool {
        guard case .picture(let id, _, _, _, _) = member, let picture = pictures.first(where: { $0.id == id }) else { return false }
        return picture.name(as: recommendation.roles[id]) != nil
    }

    /// What the world says when they write no story. An adventure's places
    /// have words of their own.
    var told: [String] {
        if let plotBeats { return plotBeats }
        guard !pictures.isEmpty, let play, !catalog.asks("trail", for: play) else { return [] }
        let who = heroWords.spoken
        // Who the hero is goes before where it is, and that before the world.
        let by = [shown(as: .hero)?.told, shown(as: .place)?.told, pack?.told].compactMap { $0 }
        let isDodging = members(.goodie).isEmpty
        let lines = [by.lazy.compactMap { isDodging ? $0.dodge : $0.open }.first, by.lazy.compactMap(\.mid).first,
                     by.lazy.compactMap(\.near).first]
        return lines.compactMap { $0 }.compactMap {
            CreateWording.fill(CreateWording.addressed($0, to: who),
                               with: ["hero": who, "goodies": things(.goodie)?.many, "hazards": things(.hazard)?.many])
        }
    }

    /// Who and what an example about their own story is about.
    var example: (hero: String, likes: String, avoids: String)? {
        guard !pictures.isEmpty else { return nil }
        let hero = heroWords.spoken
        return (hero.prefix(1).uppercased() + hero.dropFirst(), things(.goodie)?.spoken ?? "surprises", things(.hazard)?.spoken ?? "the dark")
    }

    /// An answer's line, around their own hero where it has one.
    func summary(of choice: TemplateCatalog.Choice) -> String? {
        guard !pictures.isEmpty, let own = choice.own else { return choice.summary }
        return CreateWording.fill(own, with: slots) ?? choice.summary
    }

    /// What another way to play would make of them.
    func pitch(playing other: TemplateCatalog.Play) -> String {
        guard !pictures.isEmpty || hasIdea, let line = other.pitch else { return other.summary }
        var selection = selection
        selection.pickPlay(other.id, in: catalog)
        // What an answer goes without is filled from the world.
        let game = CreateGame(catalog: catalog, pictures: pictures, hasIdea: hasIdea,
                              recommendation: CreateRecommender.recommend(
                                pieces: pictures.map { CreateRecommender.Piece($0) }, idea: idea, own: selection.only(["play", "pack"]),
                                catalog: catalog, preset: nil, fit: fit),
                              fit: fit)
        return CreateWording.fill(line, with: game.slots) ?? other.summary
    }

    // MARK: The plot

    /// What a picture is called in a sentence. Somebody the creator didn't
    /// name is a friend, and nothing else is said about them.
    private func spoken(_ id: UUID) -> (spoken: String, title: String?) {
        guard let picture = pictures.first(where: { $0.id == id }) else { return ("our friend", nil) }
        let own = CreateWording.name(in: picture.caption)
        if !own.isEmpty { return (own.first?.isUppercase == true ? own : "the \(own)", CreateWording.titled(own)) }
        let role = recommendation.roles[id]
        if let plain = picture.plainName(as: role), "the \(plain)" == heroWords.spoken { return ("the other \(plain)", CreateWording.titled("the other \(plain)")) }
        guard let plain = picture.plainName(as: role) else {
            return (CreateRecommender.Piece(picture).isPerson ? "our friend" : "a new friend", nil)
        }
        return ("the \(plain)", CreateWording.titled(plain))
    }

    private var plotSlots: [String: String?] {
        var out = slots
        out["many"] = out["Catch"].flatMap { $0 }.map { _ in things(.goodie)?.many ?? "treasures" }
        let other = plot?.other.map(spoken)
        out["other"] = other?.spoken
        out["Other"] = other.map { other in other.title.map { _ in CreateWording.titled(other.spoken) } }
        let places = members(.place).compactMap { UUID(uuidString: $0.id) }.map(spoken)
        for (n, number) in ["", "2"].enumerated() {
            let place = places.indices.contains(n) ? places[n] : nil
            let isNamed = place?.title != nil
            out["spot" + number] = place.map { isNamed ? $0.spoken : "that place" }
            out["TheSpot" + number] = isNamed ? place.map { CreateWording.titled($0.spoken) } : .some(nil)
        }
        return out
    }

    var plotTitle: String? {
        guard let plot else { return nil }
        let slots = plotSlots
        return plot.titles.lazy.compactMap { CreateWording.fill($0, with: slots) }
            .first { $0.unicodeScalars.count <= CreateContentPolicy.maxTitle }
    }

    /// What happens in it, line by line. Nil unless every line has all it
    /// needs.
    var plotBeats: [String]? {
        guard let plot else { return nil }
        let slots = plotSlots, who = heroWords.spoken
        let lines = plot.beats.compactMap { CreateWording.fill(CreateWording.addressed($0, to: who), with: slots) }
        guard lines.count == plot.beats.count, lines.allSatisfy({ $0.unicodeScalars.count <= CreateContentPolicy.maxBeat }) else { return nil }
        return lines
    }

    /// What in their pictures it comes from.
    var plotReason: String? {
        guard let link = plot?.links.first(where: { $0.kind != .same }) else { return nil }
        return "Because " + words(for: link)
    }

    /// How their things belong together, the closest first: what a plot can
    /// be made of.
    var linkLines: [String] {
        guard catalog.allowed.plots == true else { return [] }
        let links = CreateLinks.find(pictures.map { CreateRecommender.Piece($0) }, fit: fit, catalog: catalog)
            .sorted { $0.weight > $1.weight }
        var out: [String] = []
        for link in links {
            let line = CreateWording.sentences(words(for: link))
            if !out.contains(line) { out.append(line) }
        }
        return Array(out.prefix(3))
    }

    private func words(for link: CreateLink) -> String {
        func name(_ id: UUID) -> String { recommendation.roles[id] == .hero ? heroWords.spoken : spoken(id).spoken }
        let a = name(link.from), b = name(link.to)
        let source = pictures.contains { $0.id == link.from && $0.isVideo } ? "video" : "photo"
        return switch link.kind {
        case .holds: "\(a) has \(b) in your \(source)."
        case .rides: "\(a) is on \(b) in your \(source)."
        case .chases: "\(a) goes after \(b) in your \(source)."
        case .beside: "\(a) and \(b) are side by side in your \(source)."
        case .together: "\(a) and \(b) are in the same \(source)."
        case .likes: "\(b) is just the thing for \(a)."
        case .same: "\(a) is in two of your pictures."
        }
    }

    /// What a picture is called on the page: "Mochi", "Dog", "Our hero".
    func shortName(_ id: UUID) -> String {
        let name = recommendation.roles[id] == .hero ? heroWords : spoken(id)
        let short = name.title ?? CreateWording.sentences(name.spoken)
        return short.hasPrefix("the ") ? CreateWording.sentences(String(name.spoken.dropFirst(4))) : short
    }

    // MARK: Which answers fit

    /// The answers to a question, the ones that go with what the creator
    /// added first and the rest apart. All of them are in `fitting` when
    /// nothing speaks for any.
    func sorted(_ question: String, _ ids: [String], keeping shown: [String] = []) -> (fitting: [String], others: [String]) {
        guard !fit.found.isEmpty else { return (ids, []) }
        let words = CreateWords.set(in: idea), pieces = pictures.map { CreateRecommender.Piece($0) }
        func score(_ id: String) -> Double {
            let own = fit.score(question, id)
            switch question {
            case "play": return own + (CreateRecommender.playMatch(id, pieces: pieces, idea: words, catalog: catalog)?.score ?? 0)
            case "pack": return own + (CreateRecommender.worldMatch(id, pieces: pieces, idea: words, catalog: catalog)?.score ?? 0)
            default: return own
            }
        }
        let scored = CreateFit.bestFirst(ids, score: score)
        switch question {
        case "play":
            // Every way to play goes with anything, unless something they
            // added would have nothing to do in it.
            func isRoomy(_ id: String) -> Bool {
                catalog.play(id).map { CreatePresets.keepsEverything($0, pieces: pieces, idea: idea, fit: fit, catalog: catalog) } ?? false
            }
            let main = catalog.mainPlays.map(\.id), best = scored.map(\.id)
            let all = best.filter(main.contains) + best.filter { !main.contains($0) }
            return (all.filter { isRoomy($0) || shown.contains($0) }, all.filter { !isRoomy($0) && !shown.contains($0) })
        case "style": return (scored.map(\.id), [])
        default:
            let fitting = scored.filter { $0.score > 0 || shown.contains($0.id) }.map(\.id)
            return fitting.isEmpty ? (ids, []) : (fitting, scored.map(\.id).filter { !fitting.contains($0) })
        }
    }

    /// The answers as they are sent. A part that pictures have has only what
    /// the creator picked next to them.
    func template(title: String?) -> BackendAPI.TemplatePick? {
        guard let play, let pack else { return nil }
        var pick = BackendAPI.TemplatePick(play: play.id, pack: pack.id, title: title) { id in
            guard let question = catalog.question(id) else { return [] }
            if ["hero", "catch", "dodge"].contains(id), let role = CreateDraft.castRoles[id], !own(role).isEmpty, !question.mixes { return [] }
            return selection.picked(question, play: play, in: catalog)
        }
        pick.heroKind = shown(as: .hero)?.id
        pick.placeKind = shown(as: .place)?.id
        return pick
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
