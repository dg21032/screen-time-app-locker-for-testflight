import Foundation

public struct Quote: Hashable, Sendable {
    public var text, author: String
    /// Where they said it. nil means an AI wrote the line in their spirit, and it has to say so.
    public var source: String?
    public init(text: String, author: String, source: String?) {
        self.text = text
        self.author = author
        self.source = source
    }
    public var credit: String { source.map { "\(author), \($0)" } ?? "Written by AI in the spirit of \(author)" }
}

public enum Quotes {
    /// Only lines that can be traced to a text, letter or speech. Popular misquotes are left out.
    public static let real: [Quote] = [
        ("It is not that we have a short space of time, but that we waste much of it.", "Seneca", "On the Shortness of Life"),
        ("We suffer more often in imagination than in reality.", "Seneca", "Letters 13"),
        ("It is not because things are difficult that we do not dare; it is because we do not dare that they are difficult.", "Seneca", "Letters 104"),
        ("No longer talk at all about the kind of man that a good man ought to be, but be such.", "Marcus Aurelius", "Meditations 10"),
        ("In the morning when you rise unwillingly, let this thought be present: I am rising to the work of a human being.", "Marcus Aurelius", "Meditations 5"),
        ("First say to yourself what you would be; and then do what you have to do.", "Epictetus", "Discourses 3"),
        ("Men are disturbed not by things, but by the views which they take of things.", "Epictetus", "Enchiridion 5"),
        ("I came, I saw, I conquered.", "Julius Caesar", "in Suetonius"),
        ("The die is cast.", "Julius Caesar", "crossing the Rubicon, in Suetonius"),
        ("Fortune favors the bold.", "Virgil", "Aeneid 10"),
        ("They can because they think they can.", "Virgil", "Aeneid 5"),
        ("Come and take them.", "Leonidas", "asked to give up his weapons, in Plutarch"),
        ("Character is destiny.", "Heraclitus", "Fragment 119"),
        ("A journey of a thousand miles begins with a single step.", "Lao Tzu", "Tao Te Ching 64"),
        ("He who overcomes others is strong; he who overcomes himself is mighty.", "Lao Tzu", "Tao Te Ching 33"),
        ("If you know the enemy and know yourself, you need not fear the result of a hundred battles.", "Sun Tzu", "The Art of War 3"),
        ("The commander of the forces of a large state may be carried off, but the will of even a common man cannot be taken from him.", "Confucius", "Analects 9"),
        ("Today is victory over yourself of yesterday.", "Miyamoto Musashi", "The Book of Five Rings"),
        ("“It is not possible,” you write to me. That is not French.", "Napoleon Bonaparte", "letter to General Lemarois, 1813"),
        ("I have the heart and stomach of a king.", "Elizabeth I", "speech at Tilbury, 1588"),
        ("The harder the conflict, the more glorious the triumph.", "Thomas Paine", "The American Crisis, 1776"),
        ("In overthrowing me you have cut down only the trunk of the tree of liberty. It will spring up again from the roots, for they are many and deep.", "Toussaint Louverture", "on his capture, 1802"),
        ("If there is no struggle, there is no progress.", "Frederick Douglass", "speech, 1857"),
        ("Far better it is to dare mighty things, to win glorious triumphs, even though checkered by failure.", "Theodore Roosevelt", "The Strenuous Life, 1899"),
        ("I would rather be a rebel than a slave.", "Emmeline Pankhurst", "speech, 1913"),
        ("What does not kill me makes me stronger.", "Friedrich Nietzsche", "Twilight of the Idols"),
        ("Never give in, never, never, never, never.", "Winston Churchill", "speech at Harrow School, 1941"),
    ].map { Quote(text: $0.0, author: $0.1, source: $0.2) }

    /// Who the AI writes in the spirit of, and what they're known for.
    public static let figures: [(name: String, theme: String)] = [
        ("Napoleon Bonaparte", "bold speed, ambition and hard work"), ("Julius Caesar", "decisive action and nerve"),
        ("Alexander the Great", "leading from the front and refusing limits"), ("Marcus Aurelius", "self-command and duty"),
        ("Seneca", "not wasting time"), ("Epictetus", "freedom through mastering yourself"), ("Leonidas", "courage against the odds"),
        ("Hannibal", "finding a way through the impossible"), ("Cleopatra", "poise and cunning under pressure"),
        ("Sun Tzu", "patience, preparation and strategy"), ("Miyamoto Musashi", "daily training and focus"),
        ("Joan of Arc", "conviction without fear"), ("Toussaint Louverture", "winning freedom by discipline"),
        ("Simón Bolívar", "perseverance for liberty"), ("Harriet Tubman", "quiet, relentless courage"),
        ("Socrates", "examining your own life"), ("Diogenes", "needing very little"), ("Theodore Roosevelt", "the strenuous life"),
    ]

    /// Tidies a line written by the AI. nil if it isn't one short sentence or two.
    public static func aiLine(_ raw: String, spiritOf name: String) -> Quote? {
        let text = raw.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.init(charactersIn: "\"“”*")))
        guard (4...30).contains(AnswerCheck.words(text).count), !text.contains("\n"), !text.contains(name) else { return nil }
        return Quote(text: text, author: name, source: nil)
    }
}
