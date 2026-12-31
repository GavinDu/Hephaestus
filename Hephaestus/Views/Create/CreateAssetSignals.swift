import CoreGraphics
import Foundation
import Vision

/// What a picture shows, read on the device. It only helps recommend a
/// game: none of it is uploaded, and a creator can change every guess.
nonisolated struct CreateAssetSignals: Equatable, Sendable {
    /// What Vision sees, most certain first ("dog", "beach").
    var labels: [String] = []
    /// What it may show as well. Good enough to suggest with when nothing
    /// is certain, and named only by a plain kind ("fruit", not "pear").
    var maybe: [String] = []
    /// Somebody's face is in it. Who it is, is never looked at.
    var hasPeople = false
    /// Whether one thing stands out enough to be cut out.
    var hasSubject = false
    /// Where the photo's edge cut that thing off.
    var cut = CreateCut.none
    /// How much of a person shows, when the photo cut them off below.
    var figure: CreateFigure?
    /// The average color, 0 to 1. Nil when it couldn't be read.
    var color: RGB?
    /// Where it was in its photo or video. Never sent.
    var spot: CreateSpot?

    struct RGB: Equatable, Sendable {
        var red: Double
        var green: Double
        var blue: Double

        var brightness: Double { 0.2126 * red + 0.7152 * green + 0.0722 * blue }
        var spread: Double { max(red, green, blue) - min(red, green, blue) }
    }

    /// Separate words, so "night_sky" is a night and a sky. An "adult_cat"
    /// is a cat, and nobody.
    var words: Set<String> {
        labels.reduce(into: []) { all, label in
            let words = CreateWords.set(in: label)
            all.formUnion(words.isDisjoint(with: CreateWords.animals) ? words : words.subtracting(CreateWords.people).subtracting(CreateWords.children))
        }
    }

    var showsPerson: Bool { hasPeople || showsChild || !words.isDisjoint(with: CreateWords.people) }
    var showsChild: Bool { !words.isDisjoint(with: CreateWords.children) }
    var showsAnimal: Bool { !words.isDisjoint(with: CreateWords.animals) }

    /// A plain name for the one thing it shows ("cat"), when Vision's word
    /// for it is one a creator would use. Nobody in a picture gets one.
    var plainName: String? {
        // A cake can fill the whole picture, and is still a cake.
        guard hasSubject || words.isDisjoint(with: CreateWords.scenery), !showsPerson else { return nil }
        var broad: String?
        for label in labels {
            let whole = CreateWords.list(in: label).joined(separator: " ")
            if CreateWords.phrases.contains(whole) { return whole }
            let word = CreateWords.usual[whole] ?? CreateWords.list(in: label).map(CreateWords.singular)
                .first { CreateWords.things.contains($0) }
            guard let word else { continue }
            // A drawing of a cat is a cat, and an apple is more than fruit.
            if !CreateWords.broad.contains(word) { return word }
            broad = broad ?? word
        }
        return broad
    }

    /// The plain name, or when nothing is certain the kind of thing that
    /// was most likely seen. The page shows it, and a creator can change it.
    var likelyName: String? {
        if let plainName { return plainName }
        guard hasSubject, labels.isEmpty, !showsPerson else { return nil }
        let seen = CreateWords.set(in: maybe.joined(separator: " "))
        guard seen.isDisjoint(with: CreateWords.drawn.union(CreateWords.people).union(CreateWords.children)) else { return nil }
        return CreateWords.kinds.first { seen.contains($0.seen) }?.name
    }

    /// A picture of somewhere rather than of someone or something.
    var isPlace: Bool {
        guard !showsPerson, words.isDisjoint(with: CreateWords.drawn) else { return false }
        if !hasSubject, labels.isEmpty {
            // Nothing stands out and nothing is certain: a view of water.
            let seen = CreateWords.set(in: maybe.joined(separator: " "))
            return seen.isDisjoint(with: CreateWords.drawn) && !seen.isDisjoint(with: CreateWords.scenery)
        }
        return (!hasSubject || showsOnlyScenery) && !words.isDisjoint(with: CreateWords.scenery)
    }

    /// What people call the place it shows ("tower"), the most telling word
    /// first. What was seen for certain goes before what may be there.
    var placeName: String? {
        guard isPlace else { return nil }
        for list in [labels, maybe] {
            let seen = Set(list.flatMap(CreateWords.list(in:)).map(CreateWords.singular))
            if let place = CreateWords.places.first(where: { seen.contains($0.seen) }) { return place.name }
        }
        return nil
    }

    /// A house or a tower can be cut out of its photo, and is still a place:
    /// nothing else was seen.
    private var showsOnlyScenery: Bool {
        let seen = Set((labels + maybe).flatMap(CreateWords.list(in:)).map(CreateWords.singular))
        return !labels.isEmpty && !seen.isDisjoint(with: CreateWords.landmarks) && labels.allSatisfy { label in
            CreateWords.list(in: label).allSatisfy {
                let word = CreateWords.singular($0)
                return CreateWords.scenery.contains(word) || CreateWords.sceneryToo.contains(word)
            }
        }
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
        "hound", "terrier", "donkey", "zebra", "llama", "elephant", "lion", "tiger", "giraffe", "monkey", "gorilla", "fox",
        "raccoon", "hedgehog", "kangaroo", "koala", "panda", "wolf", "owl", "swan", "goose", "flamingo", "snail", "ladybug",
        "dolphin", "whale", "shark", "octopus", "seal", "snake", "gecko", "tortoise", "toad", "ferret", "gerbil",        "chinchilla", "hare", "parakeet", "budgie", "rooster", "pigeon", "gull", "peacock", "hummingbird", "dove",
        "ostrich", "toucan", "puffin", "foal", "calf", "lamb", "ram", "beagle", "bulldog", "corgi", "poodle", "pug",
        "dragonfly", "caterpillar", "beetle", "moth", "ant", "lobster", "jellyfish", "starfish",
        "seahorse", "stingray", "goldfish", "clownfish", "iguana", "chameleon", "crocodile", "alligator", "cheetah",
        "leopard", "camel", "moose", "elk", "bison", "sloth", "skunk", "dinosaur", "dragon",
    ]
    /// What a creator would call something, unlike "mammal" or "material".
    static let things = objects.union(animals).subtracting(tooPlain)
    private static let tooPlain: Set<String> = ["animal", "canine", "feline", "mammal", "reptile", "insect", "hound"]
    private static let objects: Set<String> = [
        "ball", "balloon", "boat", "ship", "car", "truck", "train", "bus", "tractor", "bicycle", "airplane", "rocket",
        "robot", "doll", "dinosaur", "dragon", "teddy", "kite", "hat", "shoe", "book", "guitar", "drum", "crown", "star",
        "heart", "shell", "flower", "tree", "leaf", "mushroom", "apple", "banana", "strawberry", "orange", "carrot",
        "pumpkin", "cake", "cupcake", "cookie", "donut", "pizza", "candy", "snowman", "crab", "octopus", "dolphin",
        "whale", "shark", "bee", "spider", "elephant", "lion", "tiger", "giraffe", "monkey", "zebra", "fox", "hedgehog",
        "koala", "panda", "owl", "swan", "snail", "ladybug", "donkey", "llama", "burger", "hamburger", "sandwich", "taco",
        "sushi", "popcorn", "pancake", "waffle", "pineapple", "watermelon", "lemon", "cherry", "grape", "peach", "pear",
        "tomato", "broccoli", "corn", "cactus", "sunflower", "rose", "tulip", "helicopter", "sailboat", "motorcycle",
        "scooter", "skateboard", "piano", "violin", "trumpet", "umbrella", "sandcastle", "lighthouse", "windmill",        "mug", "cup", "teapot", "bottle", "fruit", "bread", "bagel", "muffin", "pie", "cheese", "salad", "egg", "soup",
        "chocolate", "lollipop", "berry", "blueberry", "raspberry", "mango", "kiwi", "melon", "avocado", "potato", "onion",
        "cucumber", "eggplant", "coffee", "juice", "smoothie", "milkshake", "plant", "daisy", "orchid", "poppy", "lily",
        "daffodil", "dandelion", "bouquet", "wreath", "toy", "puppet", "figurine", "clock", "camera", "lamp", "candle",
        "bell", "chair", "bag", "backpack", "boot", "sock", "glove", "scarf", "ring", "necklace", "medal", "trophy", "coin",
        "seashell", "canoe", "kayak", "submarine", "van", "taxi", "jeep", "bulldozer", "drone", "tricycle", "ukulele",
        "saxophone", "flute", "microphone", "basketball", "football", "frisbee", "tent", "present", "painting", "drawing",
    ]
    /// Said only when nothing closer is seen.
    static let broad: Set<String> = ["fruit", "berry", "plant", "toy", "drawing", "painting", "bag"]
    /// What to call a thing that is only likely there, most telling first.
    /// A pear may be an apple, and both are fruit.
    static let kinds: [(seen: String, name: String)] = [
        ("butterfly", "butterfly"), ("ladybug", "ladybug"), ("insect", "bug"), ("bird", "bird"), ("fish", "fish"),
        ("dog", "dog"), ("cat", "cat"), ("rabbit", "rabbit"), ("horse", "horse"), ("dinosaur", "dinosaur"),
        ("fruit", "fruit"), ("vegetable", "vegetable"), ("cake", "cake"), ("cookie", "cookie"), ("pizza", "pizza"),
        ("flower", "flower"), ("bicycle", "bicycle"), ("motorcycle", "motorcycle"), ("automobile", "car"), ("car", "car"),
        ("airplane", "airplane"), ("boat", "boat"), ("train", "train"), ("ball", "ball"), ("teddy", "teddy bear"),
        ("toy", "toy"), ("robot", "robot"), ("guitar", "guitar"), ("shoe", "shoe"), ("hat", "hat"), ("cup", "cup"),
        ("mug", "mug"), ("book", "book"),
    ]
    /// What people call a place, most telling first.
    static let places: [(seen: String, name: String)] = [
        ("castle", "castle"), ("lighthouse", "lighthouse"), ("windmill", "windmill"), ("bridge", "bridge"),
        ("waterfall", "waterfall"), ("volcano", "volcano"), ("tower", "tower"), ("skyscraper", "skyscraper"),
        ("belltower", "tower"), ("ruin", "ruins"), ("playground", "playground"), ("beach", "beach"), ("shore", "beach"),
        ("island", "island"), ("harbour", "harbor"), ("harbor", "harbor"), ("pier", "pier"), ("mountain", "mountain"),
        ("canyon", "canyon"), ("cliff", "cliff"), ("glacier", "glacier"), ("desert", "desert"), ("building", "building"),
        ("house", "house"), ("domicile", "house"), ("apartment", "building"), ("street", "street"), ("city", "city"),
        ("cityscape", "city"), ("lake", "lake"), ("river", "river"), ("creek", "creek"), ("ocean", "sea"), ("sea", "sea"),
        ("forest", "forest"), ("garden", "garden"), ("park", "park"), ("hill", "hill"), ("field", "field"), ("snow", "snow"),
        ("kitchen", "kitchen"), ("road", "road"), ("valley", "valley"), ("water", "water"),
    ]
    /// The same, in two words.
    static let phrases: Set<String> = [
        "ice cream", "teddy bear", "polar bear", "birthday cake", "hot dog", "sea lion", "christmas tree", "guinea pig",
    ]
    /// What people call something that Vision has a stiffer word for.
    static let usual: [String: String] = [
        "automobile": "car", "suv": "car", "convertible": "car", "sportscar": "car", "aircraft": "airplane",
        "jack o lantern": "pumpkin", "doughnut": "donut", "soccer": "ball", "firetruck": "fire truck", "feline": "cat",
        "illustrations": "drawing", "illustration": "drawing", "sketch": "drawing",
        "hotdog": "hot dog", "gift": "present", "bike": "bicycle",
    ]
    static let scenery: Set<String> = [
        "outdoor", "sky", "landscape", "beach", "shore", "mountain", "hill", "forest", "lake", "ocean", "sea",
        "river", "waterfall", "city", "cityscape", "street", "road", "building", "house", "castle", "bridge",
        "grass", "park", "field", "garden", "snow", "desert", "sunset", "sunrise", "room", "interior", "kitchen",
        "playground", "underwater", "land", "coast", "cliff", "canyon", "island", "creek", "tower", "ruin", "apartment",
        "domicile", "skyscraper", "shrub", "valley", "volcano", "glacier", "harbour", "pier",
    ]
    /// Places that can be cut out of a photo.
    static let landmarks: Set<String> = ["building", "house", "tower", "castle", "bridge", "mountain", "hill", "skyscraper",
                                         "apartment", "domicile", "ruin", "cliff", "volcano", "island", "cityscape"]
    /// What Vision also says of a place, and of many other things.
    static let sceneryToo: Set<String> = ["structure", "blue", "cloudy", "cloud", "water", "body", "waterway", "liquid", "rock",
                                          "plant", "vegetation", "foliage", "tree", "daytime", "night", "sun", "belltower",
                                          "dome", "arch", "roof", "window", "door", "portal", "conveyance", "single", "other"]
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
        guard word.count > 3, word.hasSuffix("s"), !word.hasSuffix("ss"), !word.hasSuffix("us") else { return word }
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
    /// What the whole photo or video is about: its main thing first, then
    /// where that is. `others` are more frames of a video, and `parts` the
    /// other things found, which speak for themselves.
    static func read(_ image: CGImage, others: [CGImage] = [], main: CreateObject?, parts: [CreateObject] = []) -> CreateAssetSignals {
        var signals = main?.signals ?? CreateAssetSignals()
        signals.color = averageColor(image)
        // What the cut-out alone is likely to be goes before what else the
        // photo shows.
        if signals.labels.isEmpty, let name = signals.likelyName { signals.labels = [name] }
        let isAlive = main.map { $0.isPerson || $0.signals.showsAnimal } ?? false
        var claimed = Set<String>()
        for part in parts { claimed.formUnion(CreateWords.set(in: (part.signals.labels + part.signals.maybe).joined(separator: " "))) }
        /// A bicycle that nobody could cut out is still in the photo. What
        /// has a cut-out of its own speaks for itself, and an animal in
        /// front is not two kinds of animal.
        func isNews(_ label: String) -> Bool {
            let words = Set(CreateWords.list(in: label).map(CreateWords.singular))
            return words.isDisjoint(with: claimed) && !(isAlive && !words.isDisjoint(with: CreateWords.animals))
        }
        for frame in [image] + others {
            let seen = look(at: frame)
            signals.labels += seen.sure.filter { isNews($0) && !signals.labels.contains($0) }
            signals.maybe += seen.maybe.filter { isNews($0) && !signals.maybe.contains($0) }
            if main == nil { signals.hasPeople = signals.hasPeople || seen.people }
        }
        signals.maybe.removeAll { signals.labels.contains($0) }
        return signals
    }

    private static func look(at image: CGImage) -> (sure: [String], maybe: [String], people: Bool) {
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up)
        let classify = VNClassifyImageRequest()
        let animals = VNRecognizeAnimalsRequest()
        let faces = VNDetectFaceRectanglesRequest()
        // One at a time: a request this device can't run must not stop the
        // others.
        for request in [animals, classify, faces] as [VNRequest] { try? handler.perform([request]) }
        let pets = (animals.results ?? []).flatMap { $0.labels }.map { $0.identifier.lowercased() }
        let seen = (classify.results ?? []).sorted { $0.confidence > $1.confidence }
        let sure = seen.filter { $0.hasMinimumPrecision(0.8, forRecall: 0.01) }.prefix(12).map { $0.identifier.lowercased() }
        let maybe = seen.filter { $0.confidence > 0.1 }.prefix(12).map { $0.identifier.lowercased() }
        return (pets + sure, maybe, !(faces.results ?? []).isEmpty)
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
