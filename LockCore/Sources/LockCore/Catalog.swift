import Foundation

public struct Course: Hashable, Sendable {
    public let name, category: String
    public let topics: [String]
}

public struct Category: Hashable, Sendable {
    public let name, icon: String
    public let courses: [Course]
}

/// Category > course > topic. Names are unique, because a lock stores only a name.
public enum Catalog {
    /// Scopes a lock can use besides a name in the catalog or any topic someone types.
    public static let current = "your current course"
    public static let reviews = "your reviews"
    public static let anything = "a random topic"

    public static let all: [Category] = text.split(separator: "\n\n").map { block in
        let lines = block.split(separator: "\n").map(String.init)
        let head = lines[0].components(separatedBy: " | ")
        return Category(name: head[0], icon: head[1], courses: lines.dropFirst().map {
            let parts = $0.components(separatedBy: ": ")
            return Course(name: parts[0], category: head[0], topics: parts[1].components(separatedBy: "; "))
        })
    }
    public static let courses = all.flatMap(\.courses)
    private static let courseByTopic = Dictionary(uniqueKeysWithValues: courses.flatMap { c in c.topics.map { ($0, c) } })
    private static let courseByName = Dictionary(uniqueKeysWithValues: courses.map { ($0.name, $0) })

    public static func course(named name: String) -> Course? { courseByName[name] }
    public static func course(ofTopic topic: String) -> Course? { courseByTopic[topic] }
    public static func category(named name: String) -> Category? { all.first { $0.name == name } }

    public static func search(_ query: String) -> [(topic: String, course: Course)] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        return courses.flatMap { c in
            c.topics.filter { t in [t, c.name, c.category].contains { $0.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil } }
                .map { ($0, c) }
        }
    }

    private static let text = """
    Science | atom
    Physics basics: Gravity; Energy and work; Heat and temperature; Waves; Friction
    Chemistry: Atoms and elements; Chemical bonds; Acids and bases; States of matter; Combustion
    Light and sound: Color and light; Lenses and mirrors; Echoes; Musical pitch; Lasers
    The quantum world: Photons; Radioactivity; Electron shells; Wave-particle duality; Semiconductors
    How science works: The scientific method; Controlled experiments; Peer review; Correlation and causation; Measurement error

    Space | sparkles
    The Solar System: The Sun; The Moon; Mars; Jupiter and Saturn; Comets and asteroids
    Stars and galaxies: How stars are born; Supernovas; Black holes; The Milky Way; Neutron stars
    Exploring space: The Apollo missions; Space stations; Mars rovers; Rockets; Space telescopes
    The universe: The Big Bang; The expanding universe; Dark matter; Light years; Exoplanets

    Body and health | heart.fill
    How your body works: The heart; The lungs; Digestion; The skeleton; Muscles
    The brain and nerves: Neurons; Memory; Reflexes; The senses; Pain
    Staying healthy: Sleep; Exercise; Vaccines; Hydration; Posture
    Defense and repair: The immune system; Healing wounds; Fevers; Allergies; Antibiotics
    Nutrition: Protein; Carbohydrates; Dietary fats; Vitamins; Fiber

    Nature | leaf.fill
    Animals: Migration; Camouflage; Bird flight; Whales; Social insects
    Plants: Photosynthesis; Seeds; Pollination; Trees; Carnivorous plants
    Evolution and genetics: Natural selection; DNA; Fossils; Heredity; Extinction
    Planet Earth: Plate tectonics; Volcanoes; Earthquakes; The water cycle; Rocks and minerals
    Weather and climate: Clouds; Thunderstorms; Hurricanes; The seasons; The greenhouse effect
    Oceans: Tides; Coral reefs; The deep sea; Ocean currents; Plankton

    History | building.columns.fill
    The ancient world: Mesopotamia; Ancient Egypt; Ancient Greece; The Roman Republic; Han China
    The Middle Ages: The Silk Road; The Black Death; The Islamic Golden Age; Castles; The Mongol Empire
    The early modern world: The Renaissance; The printing press; The Age of Sail; The Inca Empire; The Ottoman Empire
    Revolutions: The American Revolution; The French Revolution; The Haitian Revolution; The Industrial Revolution; The Russian Revolution
    The twentieth century: World War I; The Great Depression; World War II; The Cold War; Decolonization
    Rights and change: The abolition of slavery; Women's suffrage; The civil rights movement; The end of apartheid; Labor unions

    Money | dollarsign.circle.fill
    Personal finance: Budgeting; Emergency funds; Credit scores; Compound interest; Paying off debt
    Investing: Stocks; Bonds; Index funds; Diversification; Risk and return
    Economics: Supply and demand; Inflation; Interest rates; Opportunity cost; Trade
    Business: Profit and revenue; Cash flow; Pricing; Marketing; Competition

    Mind | brain.head.profile
    Thinking and bias: Confirmation bias; Anchoring; The sunk cost fallacy; Loss aversion; Survivorship bias
    Habits and motivation: The habit loop; Procrastination; Willpower; Goal setting; Rewards and dopamine
    Emotions: Stress; Fear; Anger; Happiness; Empathy
    People together: Conformity; Persuasion; First impressions; Cooperation; The bystander effect
    Learning itself: Spaced repetition; Active recall; Focus and attention; Deliberate practice; Growth mindset

    Technology | cpu
    Computers: Binary numbers; Processors; Computer memory; Operating systems; Computer networks
    The internet: How web pages load; Wi-Fi; Encryption; Search engines; Passwords and security
    Programming ideas: Variables; Loops; Algorithms; Sorting; Debugging
    Artificial intelligence: Machine learning; Neural networks; Training data; Language models; Computer vision
    Everyday machines: Refrigerators; Car engines; Batteries; Microwave ovens; Elevators
    Building big: Bridges; Skyscrapers; Tunnels; Dams; Airplane wings

    Math and logic | function
    Numbers: Prime numbers; Fractions; Negative numbers; Zero; Infinity
    Chance and data: Probability; Averages; Sampling; Normal distribution; Misleading graphs
    Shapes: Triangles; Circles and pi; Symmetry; The Pythagorean theorem; Tessellations
    Logic: Deduction and induction; Logical fallacies; Paradoxes; If-then statements; Proof by contradiction

    Arts | paintpalette.fill
    Visual art: Perspective; Color theory; Impressionism; Cubism; Composition
    Music: Rhythm; Melody and harmony; Scales; The orchestra; The blues
    Film and photography: Camera exposure; Film editing; Lighting; Shot types; Sound design
    Architecture: Arches and domes; Gothic cathedrals; Modernism; Islamic architecture; Japanese houses
    Design: Typography; White space; Visual hierarchy; Usability; Logos

    Words and ideas | text.book.closed.fill
    Language: Word origins; Grammar; Accents and dialects; Writing systems; How children learn to speak
    Literature: Metaphor; Plot structure; Point of view; Tragedy; Poetry
    Philosophy: Stoicism; Utilitarianism; Free will; Socrates; Existentialism
    Writing well: Clear sentences; Strong openings; Storytelling; Editing your work; Making an argument
    Myths and religions: Greek myths; Norse myths; Buddhism; Origin stories; Pilgrimage

    Food | fork.knife
    Cooking science: Browning meat; Salt; Emulsions; Boiling and simmering; Resting meat
    Baking: Yeast; Gluten; Baking powder and soda; Sugar in baking; Sourdough
    Preserving and safety: Fermentation; Refrigeration; Canning; Smoking food; Food poisoning
    Food around the world: Coffee; Tea; Chocolate; Spices; Rice

    Society | globe.americas.fill
    Government: Democracy; Separation of powers; Constitutions; Voting systems; Federalism
    Law: Contracts; Trial by jury; Presumption of innocence; Copyright; Precedent
    Geography: Rivers; Deserts; Mountains; Maps and projections; Time zones
    Cities: Public transport; Zoning; Water supply; Traffic; Parks
    Media literacy: Spotting misinformation; Reliable sources; Clickbait; Advertising; Statistics in the news

    Life skills | hands.clap.fill
    Communication: Active listening; Giving feedback; Saying no; Public speaking; Resolving conflict
    Getting things done: Prioritizing; Time blocking; Planning projects; Making decisions; Running meetings
    First aid: Burns; Choking; Cuts and bleeding; Sprains; Heat exhaustion
    Around the home: Electrical safety; Plumbing basics; Removing stains; Home insulation; Tools
    """
}
