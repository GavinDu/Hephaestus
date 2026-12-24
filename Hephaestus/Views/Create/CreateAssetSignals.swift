import CoreGraphics
import Foundation
import Vision

/// What a picture shows, read on the device. It only helps recommend a
/// game: none of it is uploaded, and a creator can change every guess.
nonisolated struct CreateAssetSignals: Equatable, Sendable {
    /// What Vision sees, most certain first ("dog", "beach").
    var labels: [String] = []
    /// Somebody's face is in it. Who it is, is never looked at.
    var hasPeople = false
    /// Whether one thing stands out enough to be cut out.
    var hasSubject = false
    /// The average color, 0 to 1. Nil when it couldn't be read.
    var color: RGB?

    struct RGB: Equatable, Sendable {
        var red: Double
        var green: Double
        var blue: Double

        var brightness: Double { 0.2126 * red + 0.7152 * green + 0.0722 * blue }
        var spread: Double { max(red, green, blue) - min(red, green, blue) }
    }

    /// Separate words, so "night_sky" is a night and a sky.
    var words: Set<String> { CreateWords.set(in: labels.joined(separator: " ")) }

    var showsPerson: Bool { hasPeople || showsChild || !words.isDisjoint(with: CreateWords.people) }
    var showsChild: Bool { !words.isDisjoint(with: CreateWords.children) }
    var showsAnimal: Bool { !words.isDisjoint(with: CreateWords.animals) }

    /// A plain name for the one thing it shows ("cat"), when Vision's word
    /// for it is one a creator would use. Nobody in a picture gets one.
    var plainName: String? {
        guard hasSubject, !showsPerson else { return nil }
        for label in labels {
            for word in CreateWords.list(in: label) where CreateWords.things.contains(CreateWords.singular(word)) {
                return CreateWords.singular(word)
            }
        }
        return nil
    }

    /// A picture of somewhere rather than of someone or something.
    var isPlace: Bool {
        !hasSubject && !showsPerson && words.isDisjoint(with: CreateWords.drawn)
            && !words.isDisjoint(with: CreateWords.scenery)
    }
}

/// Words as the rules compare them: lower case, one by one, with a plural
/// also counted as its singular.
nonisolated enum CreateWords {
    static let people: Set<String> = ["people", "person", "adult", "crowd", "portrait", "selfie", "man", "woman",
                                      "mom", "dad", "grandma", "grandpa", "sister", "brother", "me"]
    static let children: Set<String> = ["child", "baby", "toddler", "infant", "kid", "son", "daughter"]
    static let animals: Set<String> = [
        "animal", "dog", "puppy", "cat", "kitten", "bird", "horse", "pony", "rabbit", "bunny", "hamster", "fish",
        "turtle", "lizard", "frog", "bear", "penguin", "duck", "chicken", "cow", "pig", "sheep", "goat", "deer",
        "squirrel", "mouse", "parrot", "canine", "feline", "mammal", "reptile", "insect", "butterfly",
    ]
    /// What a creator would call something, unlike "mammal" or "material".
    static let things: Set<String> = animals.subtracting(["animal", "canine", "feline", "mammal", "reptile", "insect"]).union([
        "ball", "balloon", "boat", "ship", "car", "truck", "train", "bus", "tractor", "bicycle", "airplane", "rocket",
        "robot", "doll", "dinosaur", "dragon", "teddy", "kite", "hat", "shoe", "book", "guitar", "drum", "crown", "star",
        "heart", "shell", "flower", "tree", "leaf", "mushroom", "apple", "banana", "strawberry", "orange", "carrot",
        "pumpkin", "cake", "cupcake", "cookie", "donut", "pizza", "candy", "snowman", "crab", "octopus", "dolphin",
        "whale", "shark", "bee", "spider",
    ])
    static let scenery: Set<String> = [
        "outdoor", "sky", "landscape", "beach", "shore", "mountain", "hill", "forest", "lake", "ocean", "sea",
        "river", "waterfall", "city", "cityscape", "street", "road", "building", "house", "castle", "bridge",
        "grass", "park", "field", "garden", "snow", "desert", "sunset", "sunrise", "room", "interior", "kitchen",
        "playground", "underwater", "land", "coast",
    ]
    static let drawn: Set<String> = ["illustration", "drawing", "sketch", "painting", "document", "paper", "text"]

    /// What Vision calls something, in the words the questions use.
    private static let alsoMeans: [String: [String]] = [
        "canine": ["dog"], "feline": ["cat"], "shore": ["beach"], "coast": ["beach"], "sand": ["beach"],
        "seascape": ["ocean"], "grass": ["garden"], "foliage": ["garden"], "blossom": ["flower"],
        "dessert": ["cake"], "baked": ["cookie"], "food": ["snack"], "blizzard": ["snow"], "ski": ["snow"],
        "star": ["space"], "telescope": ["space"], "stars": ["space"],
    ]

    static func list(in text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    static func set(in text: String) -> Set<String> {
        var out = Set<String>()
        for word in list(in: text) {
            for w in [word, singular(word)] {
                out.insert(w)
                out.formUnion(alsoMeans[w] ?? [])
            }
        }
        return out
    }

    static func singular(_ word: String) -> String {
        guard word.count > 3, word.hasSuffix("s"), !word.hasSuffix("ss") else { return word }
        if word.hasSuffix("ies"), word.count > 4 { return word.dropLast(3) + "y" }
        return String(word.dropLast())
    }

    /// Whether every word of a phrase is there ("hot pepper").
    static func has(_ phrase: String, in words: Set<String>) -> Bool {
        let parts = list(in: phrase)
        return !parts.isEmpty && parts.allSatisfy { words.contains($0) || words.contains(singular($0)) }
    }
}

/// Reads the signals with Vision. A device or simulator that can't leaves
/// them empty, and the recommendation goes by how many pictures there are.
nonisolated enum CreateAssetReader {
    static func read(_ image: CGImage, others: [CGImage] = [], hasSubject: Bool) -> CreateAssetSignals {
        var signals = CreateAssetSignals(hasSubject: hasSubject, color: averageColor(image))
        for frame in [image] + others {
            let seen = look(at: frame)
            signals.labels += seen.labels.filter { !signals.labels.contains($0) }
            signals.hasPeople = signals.hasPeople || seen.people
        }
        return signals
    }

    private static func look(at image: CGImage) -> (labels: [String], people: Bool) {
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up)
        let classify = VNClassifyImageRequest()
        let animals = VNRecognizeAnimalsRequest()
        let faces = VNDetectFaceRectanglesRequest()
        // One at a time: a request this device can't run must not stop the
        // others.
        for request in [animals, classify, faces] as [VNRequest] { try? handler.perform([request]) }
        var labels = (animals.results ?? []).flatMap { $0.labels }.map { $0.identifier.lowercased() }
        labels += (classify.results ?? [])
            .filter { $0.hasMinimumPrecision(0.8, forRecall: 0.01) }
            .sorted { $0.confidence > $1.confidence }
            .prefix(12)
            .map { $0.identifier.lowercased() }
        return (labels, !(faces.results ?? []).isEmpty)
    }

    /// The picture drawn onto a few pixels, and their average.
    static func averageColor(_ image: CGImage) -> CreateAssetSignals.RGB? {
        let side = 8
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        func average(_ channel: Int) -> Double {
            stride(from: channel, to: pixels.count, by: 4).reduce(0) { $0 + Double(pixels[$1]) }
                / Double(side * side) / 255
        }
        return .init(red: average(0), green: average(1), blue: average(2))
    }
}
