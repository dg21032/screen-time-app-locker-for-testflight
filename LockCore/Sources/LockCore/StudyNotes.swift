import Foundation

/// Someone's own notes, cut into parts small enough for the on-device AI to read one at a time.
/// Its name works as a topic everywhere: in locks, lessons, levels and reviews.
public struct StudyNotes: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public private(set) var name: String
    public private(set) var parts: [String]
    /// Lessons passed on each part.
    public private(set) var passed: [Int]
    public var addedAt: Date

    public static let partLength = 1600
    /// About 120 pages of text.
    public static let maxParts = 200
    public static let minWords = 25

    init(id: UUID = UUID(), name: String, parts: [String], addedAt: Date) {
        self.id = id
        self.name = name
        self.parts = parts
        self.addedAt = addedAt
        passed = Array(repeating: 0, count: parts.count)
    }

    /// The part to ask about next: in order, then again from the start.
    public var next: Int { passed.indices.min { passed[$0] < passed[$1] } ?? 0 }
    public var covered: Int { passed.filter { $0 > 0 }.count }

    /// Joins broken lines back into paragraphs and packs those into parts.
    public static func split(_ text: String) -> [String] {
        var paragraphs: [String] = [], current = ""
        func finish() { if !current.isEmpty { paragraphs.append(current); current = "" } }
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: .newlines) {
            let line = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if line.isEmpty { finish(); continue }
            // Page numbers and stray marks, but never a short line like "x = 2".
            if line.count < 8, line.allSatisfy({ $0.isNumber || " -–—.|/•*▪".contains($0) }) { continue }
            if let first = line.first, "•-*–▪".contains(first) { finish() }
            if current.hasSuffix("-"), current.dropLast().last?.isLetter == true, line.first?.isLowercase == true {
                current = current.dropLast() + line
            } else {
                current += (current.isEmpty ? "" : " ") + line
            }
        }
        finish()

        var parts: [String] = [], part = ""
        for piece in paragraphs.flatMap(pieces) {
            if !part.isEmpty, part.count + piece.count + 1 > partLength { parts.append(part); part = "" }
            part += (part.isEmpty ? "" : "\n") + piece
        }
        // A short leftover isn't enough for a question of its own.
        if part.count < 300, let last = parts.popLast() { part = last + "\n" + part }
        if !part.isEmpty { parts.append(part) }
        return Array(parts.prefix(maxParts))
    }

    /// Cuts a paragraph that's too long for one part, at a sentence or at least a word.
    private static func pieces(_ paragraph: String) -> [String] {
        var rest = Substring(paragraph), result: [String] = []
        while rest.count > partLength {
            let head = rest.prefix(partLength)
            var cut = head.endIndex
            if let end = head.lastIndex(where: { ".!?".contains($0) }), head.distance(from: head.startIndex, to: end) > partLength / 2 {
                cut = head.index(after: end)
            } else if let space = head.lastIndex(of: " "), space > head.startIndex { cut = space }
            result.append(String(rest[..<cut]))
            rest = rest[cut...].drop { $0 == " " }
        }
        if !rest.isEmpty { result.append(String(rest)) }
        return result
    }

    mutating func pass(_ part: Int) { if passed.indices.contains(part) { passed[part] += 1 } }
}

public enum NotesError: Error, Equatable, LocalizedError {
    case noText, full
    public var errorDescription: String? {
        switch self {
        case .noText: "There isn't enough readable text in that. Try a clearer photo or another file."
        case .full: "You have 50 sets of notes already. Delete one first."
        }
    }
}

public struct NotesLibrary: Codable, Sendable {
    public private(set) var all: [StudyNotes] = []
    /// When the latest ones were added, deleted ones too. nil in libraries saved by version 1.0.
    private var added: [Date]?
    public init() {}

    public func uploads(on day: Date, calendar: Calendar) -> Int { (added ?? []).filter { calendar.isDate($0, inSameDayAs: day) }.count }

    public func named(_ name: String) -> StudyNotes? { all.first { $0.name == name } }

    /// Newest first. The name gets a number if it's taken, because names stand for topics.
    @discardableResult
    public mutating func add(name: String, text: String, now: Date) throws -> StudyNotes {
        guard all.count < 50 else { throw NotesError.full }
        let parts = StudyNotes.split(text)
        guard parts.reduce(0, { $0 + AnswerCheck.words($1).count }) >= StudyNotes.minWords else { throw NotesError.noText }
        let typed = String(name.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(60))
        let base = typed.isEmpty ? "My notes" : typed
        var unique = base, n = 2
        while isTaken(unique) { unique = "\(base) \(n)"; n += 1 }
        let material = StudyNotes(name: unique, parts: parts, addedAt: now)
        all.insert(material, at: 0)
        added = (added ?? []).filter { now.timeIntervalSince($0) < 2 * 86400 } + [now]
        return material
    }

    private func isTaken(_ name: String) -> Bool {
        named(name) != nil || Catalog.course(ofTopic: name) != nil || Catalog.course(named: name) != nil || Catalog.category(named: name) != nil
            || name == Catalog.current || name == Catalog.reviews || name == Catalog.anything
    }

    public mutating func pass(_ name: String, part: Int) {
        if let i = all.firstIndex(where: { $0.name == name }) { all[i].pass(part) }
    }
    public mutating func delete(_ id: UUID) { all.removeAll { $0.id == id } }
}
