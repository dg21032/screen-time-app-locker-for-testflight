import Foundation

/// What Pro adds. Each one can be the reason the Pro page opens.
public enum ProFeature: String, CaseIterable, Identifiable, Sendable {
    case locks, topics, uploads, achievements, notebook, asking, moves, looks
    public var id: String { rawValue }
}

/// What someone can do with or without Pro. Only new choices are limited: whatever is already set up keeps working
/// after Pro ends, and getting out of a lock is always free.
public struct Plan: Equatable, Sendable {
    public static let freeLocks = 1, freeUploads = 2, freeNotebook = 3, freeQuestions = 1
    public let isPro: Bool
    public init(isPro: Bool) { self.isPro = isPro }

    public func canAddLock(having count: Int) -> Bool { isPro || count < Self.freeLocks }
    /// Two uploads a day, plus one for each ad watched.
    public func canUpload(today: Int, extra: Int) -> Bool { isPro || today < Self.freeUploads || extra > 0 }
    /// `unchanged` is true if the lock covers nothing it didn't cover before.
    public func canLock(apps: Int, categories: Int, sites: Int, unchanged: Bool) -> Bool {
        isPro || unchanged || (apps <= 1 && categories == 0 && sites == 0)
    }

    public func allows(topic: String, ownNotes: [String]) -> Bool { isPro || topic == Catalog.anything || ownNotes.contains(topic) }
    public func allows(_ move: MoveKind) -> Bool { isPro || move == .steps }
    public func allows(_ look: Look) -> Bool { isPro || look == .light || look == .dark }

    /// What a lock would need Pro for, or nil if it can be saved. `before` is how it already opens.
    public func missing(for challenge: Challenge, before: Challenge?, ownNotes: [String]) -> ProFeature? {
        switch challenge {
        case .learn(let topic, _):
            if case .learn(topic, _)? = before { return nil }
            return allows(topic: topic, ownNotes: ownNotes) ? nil : .topics
        case .move(let kind, _):
            if case .move(kind, _)? = before { return nil }
            return allows(kind) ? nil : .moves
        case .timer, .math, .ads: return nil
        }
    }

    /// Lessons in the notebook, newest first.
    public func notebook(_ learn: LearnState) -> [LearnEntry] {
        let kept = learn.entries.reversed().filter { !$0.hidden }
        return isPro ? kept : Array(kept.prefix(Self.freeNotebook))
    }

    /// The next lesson. Random ones stay at Beginner without Pro.
    public func next(in scope: String, _ learn: LearnState) -> LearnState.Assignment {
        var next = learn.next(in: scope)
        if !isPro, scope == Catalog.anything { next.level = .beginner }
        return next
    }

    public func canAsk(asked: Int) -> Bool { isPro || asked < Self.freeQuestions }

    /// People who installed Holdfast before Pro existed have it for good. Apple reports the build they first installed.
    /// Raise this if version 1.0 ever needs another build.
    public static let firstProBuild = 19
    public static func hadItBefore(firstBuild: String) -> Bool { Int(firstBuild).map { $0 < firstProBuild } ?? false }
}
