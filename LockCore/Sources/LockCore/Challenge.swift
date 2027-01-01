import Foundation

public enum MathLevel: String, Codable, CaseIterable, Sendable { case easy, medium, hard }
public enum MoveKind: String, Codable, CaseIterable, Sendable { case steps, squats, pushups }

/// What someone has to do before a lock opens.
public enum Challenge: Codable, Hashable, Sendable {
    case timer(seconds: Int)
    case math(level: MathLevel, count: Int)
    case learn(topic: String, count: Int)
    case move(kind: MoveKind, count: Int)
    case ads(count: Int)

    /// Used when a challenge can't run (no camera access, no on-device AI), so that
    /// switching something off in Settings is never an easy way in.
    public static let fallback = Challenge.math(level: .hard, count: 10)

    /// How long changing or deleting a lock takes: as long as its timer, or this when it opens some other way.
    public static let defaultEditWait = 10
    public var editWait: Int {
        if case .timer(let seconds) = self { return seconds }
        return Self.defaultEditWait
    }

    public var isValid: Bool {
        switch self {
        case .timer(let s): return s > 0
        case .math(_, let n): return (1...50).contains(n)
        case .learn(let topic, let n):
            return (1...20).contains(n) && !topic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && topic.count <= 80
        case .ads(let n): return (1...10).contains(n)
        case .move(let kind, let n): return kind == .steps ? (10...5000).contains(n) : (1...200).contains(n)
        }
    }

    /// Several locks can cover one app. Timers merge into the longest; everything else is done in turn.
    public static func merged(_ all: [Challenge]) -> [Challenge] {
        var out: [Challenge] = [], longest = 0
        for c in all {
            if case .timer(let s) = c { longest = max(longest, s) } else if !out.contains(c) { out.append(c) }
        }
        return (longest > 0 ? [.timer(seconds: longest)] : []) + out
    }
}

// MARK: Math

public struct Problem: Hashable, Sendable {
    public var text: String
    public var answer: Int
}

public struct MathDrill: Sendable {
    public enum Result: Equatable, Sendable { case right, wrong(answer: Int), tooSoon }
    /// Pause after a mistake, so guessing is slower than working it out.
    public static let penalty: TimeInterval = 8

    public let level: MathLevel
    public let needed: Int
    public private(set) var solved = 0
    public private(set) var problem: Problem
    public private(set) var blockedUntil: Date?
    private var seen: Set<String> = []

    public init(level: MathLevel, needed: Int) {
        self.level = level
        self.needed = needed
        problem = Self.make(level)
        seen = [problem.text]
    }

    public var isDone: Bool { solved >= needed }

    /// A mistake costs a point and always brings a new problem, so an answer can't be found by trying.
    public mutating func submit(_ answer: Int, now: Date) -> Result {
        if let blockedUntil, now < blockedUntil { return .tooSoon }
        let expected = problem.answer
        let right = answer == expected
        solved = right ? solved + 1 : max(0, solved - 1)
        blockedUntil = right ? nil : now + Self.penalty
        repeat { problem = Self.make(level) } while seen.contains(problem.text)
        seen.insert(problem.text)
        return right ? .right : .wrong(answer: expected)
    }

    /// A new problem without a point, for when the screen was covered.
    public mutating func skip() {
        repeat { problem = Self.make(level) } while seen.contains(problem.text)
        seen.insert(problem.text)
    }

    static func make(_ level: MathLevel) -> Problem {
        func r(_ range: ClosedRange<Int>) -> Int { Int.random(in: range) }
        switch level {
        case .easy:
            switch r(0...2) {
            case 0: let a = r(13...99), b = r(3...9); return Problem(text: "\(a) × \(b)", answer: a * b)
            case 1: let a = r(120...899), b = r(120...899); return Problem(text: "\(a) + \(b)", answer: a + b)
            default: let a = r(400...999), b = r(120...389); return Problem(text: "\(a) − \(b)", answer: a - b)
            }
        case .medium:
            switch r(0...4) {
            case 0: let a = r(13...49), b = r(12...29); return Problem(text: "\(a) × \(b)", answer: a * b)
            case 1: let a = r(13...79), b = r(4...9), c = r(25...199); return Problem(text: "\(a) × \(b) + \(c)", answer: a * b + c)
            case 2: let a = r(13...89), b = r(6...19); return Problem(text: "\(a * b) ÷ \(b)", answer: a)
            case 3: let p = r(3...19) * 5, n = r(4...45) * 20; return Problem(text: "\(p)% of \(n)", answer: p * n / 100)
            default:
                let x = r(4...29), a = r(3...9), b = r(5...60)
                return Problem(text: "\(a)x + \(b) = \(a * x + b)\nWhat is x?", answer: x)
            }
        case .hard:
            switch r(0...4) {
            case 0:
                let a = r(23...69), b = r(12...29), c = r(11...19), d = r(6...12)
                return Problem(text: "\(a) × \(b) − \(c) × \(d)", answer: a * b - c * d)
            case 1: let a = r(17...68), b = r(17...68), c = r(12...19); return Problem(text: "(\(a) + \(b)) × \(c)", answer: (a + b) * c)
            case 2:
                let x = r(5...35), c = r(2...6), a = c + r(2...7), b = r(2...min(40, (a - c) * x - 1))
                return Problem(text: "\(a)x − \(b) = \(c)x + \((a - c) * x - b)\nWhat is x?", answer: x)
            case 3:
                let speed = r(9...22) * 4, quarters = r(5...15)
                return Problem(text: "A train goes \(speed) km/h for \(quarters * 15) minutes. How many km does it travel?", answer: speed / 4 * quarters)
            default:
                let old = r(4...40) * 20, p = r(2...12) * 5
                return Problem(text: "A price of $\(old) drops \(p)%. What is the new price in dollars?", answer: old - old * p / 100)
            }
        }
    }
}

// MARK: Learning

/// Checks that don't need an AI, so sweet-talking one can't get past them.
public enum AnswerCheck {
    public enum Problem: Error, Equatable, Sendable { case tooShort, repetitive, copied, repeated }
    public static let minimumWords = 5

    public static func words(_ text: String) -> [String] {
        text.lowercased().replacingOccurrences(of: "’", with: "'")
            .split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
    }

    /// Words still needed before an answer can be checked.
    public static func wordsLeft(_ answer: String) -> Int { max(0, minimumWords - words(answer).count) }

    /// False for a question that's too short, or only a rewording of one already asked.
    public static func isNewQuestion(_ question: String, asked: [String]) -> Bool {
        let w = words(question), unique = Set(w)
        return w.count >= 4 && asked.allSatisfy {
            let old = Set(words($0))
            return Double(unique.intersection(old).count) / Double(unique.union(old).count) <= 0.7
        }
    }

    public static func problem(with answer: String, lesson: String, question: String, earlier: [String]) -> Problem? {
        let w = words(answer), unique = Set(w)
        if w.count < minimumWords { return .tooShort }
        if Double(unique.count) / Double(w.count) < 0.5 || unique.filter({ $0.count > 3 }).count < 3 { return .repetitive }
        // Borrowing a phrase is fine. An answer that is mostly the lesson isn't.
        let borrowed = longestRun(w, words(lesson))
        if (borrowed >= 7 && borrowed * 2 > w.count) || longestRun(w, words(question)) >= 6 { return .copied }
        for old in earlier {
            let o = Set(words(old))
            if Double(unique.intersection(o).count) / Double(unique.union(o).count) > 0.7 { return .repeated }
        }
        return nil
    }

    public enum Outcome: Equatable, Sendable { case right, partly, wrong }

    /// Combines both graders. They have to agree on a pass; when they don't, or the answer is
    /// only half there, it's worth another try rather than a fail.
    public static func outcome(grade: Outcome, quoteIsReal: Bool, auditorObjects: Bool, givesInstructions: Bool) -> Outcome {
        if givesInstructions || grade == .wrong { return .wrong }
        return grade == .right && quoteIsReal && !auditorObjects ? .right : .partly
    }

    /// The judge has to quote the part of the answer that earned the point. A quote that
    /// isn't in the answer means it was made up, and doesn't count.
    public static func quoteIsReal(_ quote: String, in answer: String) -> Bool {
        let q = words(quote), a = words(answer)
        return q.count >= 3 && longestRun(q, a) >= max(3, (q.count * 6 + 9) / 10)
    }

    /// Length of the longest sequence of words that appears in both.
    static func longestRun(_ a: [String], _ b: [String]) -> Int {
        var best = 0, row = [Int](repeating: 0, count: b.count + 1)
        for x in a {
            var diagonal = 0
            for j in b.indices {
                let above = row[j + 1]
                row[j + 1] = x == b[j] ? diagonal + 1 : 0
                best = max(best, row[j + 1])
                diagonal = above
            }
        }
        return best
    }
}

public struct Learned: Codable, Hashable, Sendable {
    public var date: Date
    public var topic: String
    public var title: String
    public var takeaway: String
    public init(date: Date, topic: String, title: String, takeaway: String) {
        self.date = date
        self.topic = topic
        self.title = title
        self.takeaway = takeaway
    }
}

// MARK: Movement

/// Joints seen by the camera, in pixels with y pointing up. One side of the body.
public struct Pose: Sendable {
    public struct Point: Sendable {
        public var x, y: Double
        public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
        func distance(_ o: Point) -> Double { ((x - o.x) * (x - o.x) + (y - o.y) * (y - o.y)).squareRoot() }
    }
    public var shoulder, hip, ankle: Point
    public var elbow, wrist: Point?
    public init(shoulder: Point, hip: Point, ankle: Point, elbow: Point? = nil, wrist: Point? = nil) {
        self.shoulder = shoulder
        self.hip = hip
        self.ankle = ankle
        self.elbow = elbow
        self.wrist = wrist
    }

    enum Position { case up, down, between }

    /// nil when the body isn't in the right posture for this exercise at all.
    func position(for kind: MoveKind) -> Position? {
        switch kind {
        case .steps: return nil
        case .squats:
            let torso = shoulder.distance(hip)
            guard torso > 1, shoulder.y > hip.y, hip.y > ankle.y, shoulder.y - hip.y > torso * 0.5 else { return nil }
            let height = (hip.y - ankle.y) / torso
            return height > 1.4 ? .up : height < 1.1 ? .down : .between
        case .pushups:
            // The body has to be close to level, so bending your arms while standing doesn't count.
            guard let elbow, let wrist, shoulder.y > wrist.y,
                  abs(shoulder.y - ankle.y) < 0.6 * abs(shoulder.x - ankle.x) else { return nil }
            let a = (shoulder.x - elbow.x, shoulder.y - elbow.y), b = (wrist.x - elbow.x, wrist.y - elbow.y)
            let lengths = shoulder.distance(elbow) * wrist.distance(elbow)
            guard lengths > 1 else { return nil }
            let angle = acos(max(-1, min(1, (a.0 * b.0 + a.1 * b.1) / lengths))) * 180 / .pi
            return angle > 150 ? .up : angle < 105 ? .down : .between
        }
    }
}

/// Counts up → down → up, at a speed a person can actually move.
public struct RepCounter: Sendable {
    public let kind: MoveKind
    public private(set) var count = 0
    private var startedUp: Date?
    private var wentDown: Date?
    private var lastSeen: Date?

    public init(kind: MoveKind) { self.kind = kind }

    public mutating func see(_ pose: Pose?, now: Date) {
        if let lastSeen, now.timeIntervalSince(lastSeen) > 1.5 { startedUp = nil; wentDown = nil }
        guard let position = pose?.position(for: kind) else { return }
        lastSeen = now
        switch position {
        case .between: break
        case .down:
            if let up = startedUp, wentDown == nil, now.timeIntervalSince(up) >= 0.25 { wentDown = now }
        case .up:
            if let down = wentDown {
                if now.timeIntervalSince(down) >= 0.3 { count += 1 }
                wentDown = nil
                startedUp = now
            } else if startedUp == nil {
                startedUp = now
            }
        }
    }
}
