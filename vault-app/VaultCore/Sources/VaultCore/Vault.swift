import Foundation

public struct Service: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var wait: Int // seconds
    public init(id: UUID = UUID(), name: String, wait: Int) { self.id = id; self.name = name; self.wait = wait }
}

public enum Challenge: String, Codable, CaseIterable, Sendable { case math, typing, none }

public struct Request: Codable, Equatable, Sendable {
    /// nil means "change the vault" rather than unlocking an app.
    public var service: String?
    public var ready: Date
    public var expires: Date { ready + Vault.useWithin }
}

public enum VaultError: Error, Equatable { case notReady, invalidSettings }

/// Keeps the Screen Time passcode and decides when it may be used.
public struct Vault: Codable, Equatable, Sendable {
    /// A finished wait has to be used within this time, so waits can't be banked.
    public static let useWithin: TimeInterval = 10 * 60
    public static let maxWait = 7 * 86400

    public private(set) var services: [Service] = []
    public private(set) var challenge: Challenge = .math
    public private(set) var code: String?
    /// Being set on the iPhone, not yet confirmed. Kept so an interrupted change can't lose it.
    public private(set) var pending: String?
    public private(set) var previous: [String] = []
    public private(set) var storedRequest: Request?
    public private(set) var opens = 0
    public private(set) var skips = 0
    public private(set) var usesOfCode = 0

    public init() {}

    public var isSetUp: Bool { code != nil }
    public var longestWait: Int { services.map(\.wait).max() ?? 0 }

    public func request(now: Date) -> Request? { storedRequest.flatMap { now < $0.expires ? $0 : nil } }

    private func readyRequest(now: Date) throws -> Request {
        guard let r = request(now: now), now >= r.ready else { throw VaultError.notReady }
        return r
    }

    public static func valid(_ services: [Service]) -> Bool {
        !services.isEmpty && services.allSatisfy {
            !$0.name.trimmingCharacters(in: .whitespaces).isEmpty && (1...maxWait).contains($0.wait)
        }
    }

    /// Free during first setup; afterwards needs a finished "change" wait.
    public mutating func configure(services: [Service], challenge: Challenge, now: Date) throws {
        guard Self.valid(services) else { throw VaultError.invalidSettings }
        if isSetUp {
            guard try readyRequest(now: now).service == nil else { throw VaultError.notReady }
            storedRequest = nil
        }
        self.services = services
        self.challenge = challenge
    }

    public mutating func startWait(for service: Service?, now: Date) {
        storedRequest = Request(service: service?.name, ready: now + TimeInterval(service?.wait ?? longestWait))
    }

    public mutating func cancel(now: Date) {
        if request(now: now)?.service != nil { skips += 1 }
        storedRequest = nil
    }

    /// Codes that might be the live one, most likely first.
    public func codes(now: Date) throws -> [String] {
        guard try readyRequest(now: now).service != nil, let code else { throw VaultError.notReady }
        return [code] + [pending, previous.first].compactMap { $0 }
    }

    public mutating func finishUnlock() {
        storedRequest = nil
        opens += 1
        usesOfCode += 1
    }

    /// Returns the code to set, reusing one from an interrupted attempt.
    public mutating func beginNewCode(now: Date) throws -> String {
        if isSetUp { guard try readyRequest(now: now).service == nil else { throw VaultError.notReady } }
        let new = pending ?? Self.randomCode()
        pending = new
        return new
    }

    public mutating func confirmNewCode() {
        guard let pending else { return }
        if let code { previous = Array(([code] + previous).prefix(5)) }
        code = pending
        self.pending = nil
        storedRequest = nil
        usesOfCode = 0
    }

    public static func randomCode() -> String {
        while true {
            let c = (0..<4).map { _ in String(Int.random(in: 0...9)) }.joined()
            if Set(c).count > 2, !"01234567890 09876543210".contains(c) { return c }
        }
    }
}

public enum Key: Equatable, Sendable { case digit(Character), delete }

public enum Scrambler {
    /// Real digits with wrong ones typed and deleted in between. Four digits are only
    /// reached at the very end, because iOS submits on the fourth.
    public static func keys(for code: String) -> [Key] {
        while true {
            var out: [Key] = []
            for (i, digit) in code.enumerated() {
                let decoys = i < 3 ? Int.random(in: 0...(3 - i)) : 0
                for _ in 0..<decoys { out.append(.digit(Character(String(Int.random(in: 0...9))))) }
                for _ in 0..<decoys { out.append(.delete) }
                out.append(.digit(digit))
            }
            if out.count >= 8 { return out }
        }
    }
}
