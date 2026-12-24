import Foundation
@testable import Hephaestus

/// What the backend answers to GET /v1/templates, with fewer characters and
/// worlds: everything Create recommends a game from.
@MainActor
enum CreateCatalogFixture {
    static func catalog(leanings: [TemplateCatalog.Leaning]? = nil) throws -> TemplateCatalog {
        var catalog = try JSONDecoder().decode(TemplateCatalog.self, from: Data(json.utf8))
        catalog.leanings = leanings
        return catalog
    }

    private static let json = """
    {"limits": {"pictures": 10, "pieces": 12, "goodies": 4, "hazards": 2, "friends": 3, "places": 4, "cutouts": true},
    "plays": [
      {"id": "dodge", "name": "Catch and dodge", "summary": "Catch the good things and dodge the bad ones.", "genre": "falling", "styles": ["drawn", "sticker", "pixel"]},
      {"id": "catch", "name": "Catch", "summary": "Slide to catch what falls. You can't lose.", "genre": "falling", "styles": ["drawn", "sticker", "pixel"]},
      {"id": "survive", "name": "Dodge", "summary": "Dodge everything until time runs out.", "genre": "falling", "styles": ["drawn", "sticker", "pixel"]},
      {"id": "pop", "name": "Tap", "summary": "Tap things before they drift away. You can't lose.", "genre": "tap", "styles": ["drawn", "sticker", "neon"]},
      {"id": "whack", "name": "Tap with care", "summary": "Tap the good things, never the bad ones.", "genre": "tap", "styles": ["drawn", "sticker", "neon"]},
      {"id": "quest", "name": "Adventure", "summary": "Explore places, help friends and find the way.", "genre": "adventure", "styles": ["drawn", "sticker", "neon", "pixel"]},
      {"id": "wander", "name": "Gentle adventure", "summary": "Explore at your own pace. You can't lose.", "genre": "adventure", "styles": ["drawn", "sticker", "neon", "pixel"]}
    ],
    "packs": [
      {"id": "space", "name": "Space", "hero": {"name": "rocket", "art": "/v1/templates/art/{style}/space/rocket.png"}, "goodies": [{"name": "star", "art": "/v1/templates/art/{style}/space/star.png"}, {"name": "planet", "art": "/v1/templates/art/{style}/space/planet.png"}], "hazards": [{"name": "asteroid", "art": "/v1/templates/art/{style}/space/asteroid.png"}], "sky": "#1f2a63", "titles": {"catch": "Star Catcher Rocket", "dodge": "Rocket Through the Rocks", "pop": "Tap the Night Sky", "quest": "Rocket's Long Way Home", "survive": "Asteroid Rush", "wander": "Planet Picnic", "whack": "Stars, Not Asteroids"}, "backdrop": "/v1/templates/art/{style}/space/backdrop.png"},
      {"id": "ocean", "name": "Ocean", "hero": {"name": "turtle", "art": "/v1/templates/art/{style}/ocean/turtle.png"}, "goodies": [{"name": "shell", "art": "/v1/templates/art/{style}/ocean/shell.png"}, {"name": "starfish", "art": "/v1/templates/art/{style}/ocean/starfish.png"}], "hazards": [{"name": "jellyfish", "art": "/v1/templates/art/{style}/ocean/jellyfish.png"}], "sky": "#0f5e8c", "titles": {"catch": "The Shell Collector", "dodge": "Turtle's Treasure Swim", "pop": "Tide Pool Taps", "quest": "The Shell Castle", "survive": "Jellyfish Current", "wander": "A Swim to Remember", "whack": "Mind the Jellyfish"}, "backdrop": "/v1/templates/art/{style}/ocean/backdrop.png"},
      {"id": "garden", "name": "Garden", "hero": {"name": "bunny", "art": "/v1/templates/art/{style}/garden/bunny.png"}, "goodies": [{"name": "carrot", "art": "/v1/templates/art/{style}/garden/carrot.png"}, {"name": "strawberry", "art": "/v1/templates/art/{style}/garden/strawberry.png"}], "hazards": [{"name": "rain cloud", "art": "/v1/templates/art/{style}/garden/cloud.png"}], "sky": "#5fae7f", "titles": {"catch": "Bunny's Big Harvest", "dodge": "Harvest Before the Rain", "pop": "Garden Pick and Tap", "quest": "Over the Hill and Far", "survive": "Stay Dry, Bunny", "wander": "The Lost Basket", "whack": "Pick the Ripe Ones"}, "backdrop": "/v1/templates/art/{style}/garden/backdrop.png"}
    ],
    "styles": [
      {"id": "drawn", "name": "As drawn", "summary": "keeps the creator's own art exactly as it is", "sky": ""},
      {"id": "sticker", "name": "Sticker", "summary": "flat bright colors with a thick white sticker border", "sky": "#fff4d6"},
      {"id": "pixel", "name": "Pixel art", "summary": "chunky retro pixels in a few of the drawing's own colors", "sky": "#1d2b53"},
      {"id": "neon", "name": "Neon", "summary": "glowing outlines on a dark night", "sky": "#0d0221"}
    ],
    "questions": [
      {"id": "play", "prompt": "How do you play?", "options": ["dodge", "catch", "survive", "pop", "whack", "quest", "wander"], "default": "dodge", "step": "play", "max": 1, "choices": [
        {"id": "dodge", "name": "Catch and dodge", "summary": "Catch the good things and dodge the bad ones."},
        {"id": "catch", "name": "Catch", "summary": "Slide to catch what falls. You can't lose."},
        {"id": "survive", "name": "Dodge", "summary": "Dodge everything until time runs out."},
        {"id": "pop", "name": "Tap", "summary": "Tap things before they drift away. You can't lose."},
        {"id": "whack", "name": "Tap with care", "summary": "Tap the good things, never the bad ones."},
        {"id": "quest", "name": "Adventure", "summary": "Explore places, help friends and find the way."},
        {"id": "wander", "name": "Gentle adventure", "summary": "Explore at your own pace. You can't lose."}
      ]},
      {"id": "pack", "prompt": "Where does it happen?", "options": ["space", "ocean", "garden"], "default": "space", "step": "world", "max": 1, "choices": [
        {"id": "space", "name": "Space", "art": "/v1/templates/art/{style}/space/rocket.png", "words": ["alien", "aliens", "asteroid", "asteroids", "astronaut", "astronauts", "comet", "comets", "galaxy", "meteor", "meteors", "moon", "planet", "planets", "robot", "robots", "rocket", "rockets", "space", "spaceship", "ufo"]},
        {"id": "ocean", "name": "Ocean", "art": "/v1/templates/art/{style}/ocean/turtle.png", "words": ["beach", "crab", "crabs", "dolphin", "dolphins", "fish", "fishes", "jellyfish", "mermaid", "mermaids", "ocean", "octopus", "pirate", "pirates", "sea", "shark", "sharks", "shell", "shells", "submarine", "swim", "swimming", "swims", "turtle", "underwater", "whale", "whales"]},
        {"id": "garden", "name": "Garden", "art": "/v1/templates/art/{style}/garden/bunny.png", "words": ["apple", "apples", "backyard", "bee", "bees", "bug", "bugs", "bunny", "butterflies", "butterfly", "carrot", "carrots", "dog", "farm", "flies", "flower", "flowers", "forest", "frog", "frogs", "garden", "ladybug", "park", "picnic", "puppy", "rabbit", "strawberries", "strawberry", "tree", "trees"]}
      ]},
      {"id": "hero", "prompt": "Who is the hero?", "options": ["space/rocket", "ocean/turtle", "garden/bunny", "more/cat", "more/dog", "more/robot"], "default": "", "step": "cast", "max": 1, "choices": [
        {"id": "space/rocket", "name": "rocket", "art": "/v1/templates/art/{style}/space/rocket.png", "words": ["rocket", "spaceship", "ship", "astronaut"]},
        {"id": "ocean/turtle", "name": "turtle", "art": "/v1/templates/art/{style}/ocean/turtle.png", "words": ["turtle"]},
        {"id": "garden/bunny", "name": "bunny", "art": "/v1/templates/art/{style}/garden/bunny.png", "words": ["bunny", "rabbit", "hare"]},
        {"id": "more/cat", "name": "cat", "art": "/v1/templates/art/{style}/more/cat.png", "words": ["cat", "kitty", "kitten"]},
        {"id": "more/dog", "name": "puppy", "art": "/v1/templates/art/{style}/more/dog.png", "words": ["puppy", "dog", "doggy", "pup"]},
        {"id": "more/robot", "name": "robot", "art": "/v1/templates/art/{style}/more/robot.png", "words": ["robot", "android", "bot"]}
      ]},
      {"id": "catch", "prompt": "What do you collect?", "options": ["space/star", "space/planet", "ocean/shell", "ocean/starfish", "garden/carrot", "garden/strawberry", "more/gem", "more/fish"], "default": "", "step": "cast", "plays": ["dodge", "catch", "pop", "whack", "quest", "wander"], "max": 2, "choices": [
        {"id": "space/star", "name": "star", "art": "/v1/templates/art/{style}/space/star.png", "words": ["star"]},
        {"id": "space/planet", "name": "planet", "art": "/v1/templates/art/{style}/space/planet.png", "words": ["planet"]},
        {"id": "ocean/shell", "name": "shell", "art": "/v1/templates/art/{style}/ocean/shell.png", "words": ["shell", "seashell"]},
        {"id": "ocean/starfish", "name": "starfish", "art": "/v1/templates/art/{style}/ocean/starfish.png", "words": ["starfish"]},
        {"id": "garden/carrot", "name": "carrot", "art": "/v1/templates/art/{style}/garden/carrot.png", "words": ["carrot"]},
        {"id": "garden/strawberry", "name": "strawberry", "art": "/v1/templates/art/{style}/garden/strawberry.png", "words": ["strawberry"]},
        {"id": "more/gem", "name": "gem", "art": "/v1/templates/art/{style}/more/gem.png", "words": ["gem", "diamond", "jewel", "crystal", "treasure", "shard"]},
        {"id": "more/fish", "name": "fish", "art": "/v1/templates/art/{style}/more/fish.png", "words": ["fish", "tuna", "salmon", "goldfish"]}
      ]},
      {"id": "dodge", "prompt": "What gets in the way?", "options": ["space/asteroid", "ocean/jellyfish", "garden/cloud", "more/crab"], "default": "", "step": "cast", "plays": ["dodge", "survive", "whack", "quest"], "max": 1, "choices": [
        {"id": "space/asteroid", "name": "asteroid", "art": "/v1/templates/art/{style}/space/asteroid.png", "words": ["asteroid", "meteor", "comet", "rock"]},
        {"id": "ocean/jellyfish", "name": "jellyfish", "art": "/v1/templates/art/{style}/ocean/jellyfish.png", "words": ["jellyfish"]},
        {"id": "garden/cloud", "name": "rain cloud", "art": "/v1/templates/art/{style}/garden/cloud.png", "words": ["rain cloud", "cloud", "rain"]},
        {"id": "more/crab", "name": "crab", "art": "/v1/templates/art/{style}/more/crab.png", "words": ["crab", "lobster"]}
      ]},
      {"id": "trail", "prompt": "Where does the adventure go?", "options": ["reef", "castle", "moon", "meadow"], "default": "", "step": "cast", "plays": ["quest", "wander"], "max": 5, "choices": [
        {"id": "reef", "name": "Coral reef", "art": "/v1/templates/art/{style}/place/reef.png"},
        {"id": "castle", "name": "Shell castle", "art": "/v1/templates/art/{style}/place/castle.png"},
        {"id": "moon", "name": "The moon", "art": "/v1/templates/art/{style}/place/moon.png"},
        {"id": "meadow", "name": "Sunny meadow", "art": "/v1/templates/art/{style}/place/meadow.png"}
      ]},
      {"id": "meet", "prompt": "Who do you meet?", "options": ["space/rocket", "more/cat", "more/dog", "more/robot"], "default": "", "step": "cast", "plays": ["quest", "wander"], "max": 3, "choices": [
        {"id": "space/rocket", "name": "rocket", "art": "/v1/templates/art/{style}/space/rocket.png", "words": ["rocket", "spaceship", "ship", "astronaut"]},
        {"id": "more/cat", "name": "cat", "art": "/v1/templates/art/{style}/more/cat.png", "words": ["cat", "kitty", "kitten"]},
        {"id": "more/dog", "name": "puppy", "art": "/v1/templates/art/{style}/more/dog.png", "words": ["puppy", "dog", "doggy", "pup"]},
        {"id": "more/robot", "name": "robot", "art": "/v1/templates/art/{style}/more/robot.png", "words": ["robot", "android", "bot"]}
      ]},
      {"id": "level", "prompt": "How hard is it?", "options": ["easy", "normal", "tricky"], "default": "normal", "step": "feel", "max": 1, "choices": [
        {"id": "easy", "name": "Easy", "summary": "Slow, with extra lives."},
        {"id": "normal", "name": "Just right", "summary": "A steady pace and three lives."},
        {"id": "tricky", "name": "Tricky", "summary": "Fast, with two lives."}
      ]},
      {"id": "length", "prompt": "How long is a round?", "options": ["quick", "regular", "long"], "default": "regular", "step": "feel", "max": 1, "choices": [
        {"id": "quick", "name": "Quick", "summary": "Over in a flash."},
        {"id": "regular", "name": "Regular", "summary": "About a minute."},
        {"id": "long", "name": "Long", "summary": "Keep going for a while."}
      ]},
      {"id": "surprise", "prompt": "Any surprises?", "options": ["golden", "heart", "none"], "default": "golden", "step": "feel", "max": 1, "choices": [
        {"id": "golden", "name": "Golden star", "summary": "A golden star swoops in, worth 5 points.", "plays": ["dodge", "catch", "pop", "whack", "quest", "wander"]},
        {"id": "heart", "name": "Extra heart", "summary": "A heart drops in and gives a life back.", "plays": ["dodge", "survive", "whack", "quest"]},
        {"id": "none", "name": "No surprise", "summary": "Just the game."}
      ]},
      {"id": "progress", "prompt": "What shows you're winning?", "options": ["rainbow", "path"], "default": "rainbow", "step": "feel", "plays": ["dodge", "catch"], "max": 1, "choices": [
        {"id": "rainbow", "name": "A rainbow", "summary": "Color it in, band by band.", "plays": ["dodge", "catch", "pop", "whack"]},
        {"id": "path", "name": "A run home", "summary": "The hero runs to the door.", "plays": ["dodge", "catch"]}
      ]},
      {"id": "style", "prompt": "How does it look?", "options": ["drawn", "sticker", "pixel", "neon"], "default": "drawn", "step": "look", "max": 1, "choices": [
        {"id": "drawn", "name": "As drawn", "summary": "keeps the creator's own art exactly as it is", "plays": ["dodge", "catch", "survive", "pop", "whack", "quest", "wander"]},
        {"id": "sticker", "name": "Sticker", "summary": "flat bright colors with a thick white sticker border", "plays": ["dodge", "catch", "survive", "pop", "whack", "quest", "wander"]},
        {"id": "pixel", "name": "Pixel art", "summary": "chunky retro pixels in a few of the drawing's own colors", "plays": ["dodge", "catch", "survive", "quest", "wander"]},
        {"id": "neon", "name": "Neon", "summary": "glowing outlines on a dark night", "plays": ["pop", "whack", "quest", "wander"]}
      ]}
    ]
    }
    """
}
