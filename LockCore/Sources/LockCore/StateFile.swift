import Foundation

public typealias StateFile = JSONFile<AppState>

extension JSONFile where Value == AppState {
    public init(directory: URL) { self.init(directory: directory, name: "state") { AppState() } }
}

/// Opens and walks away from two to 30 days ago, as far back as any screen looks. App only.
public typealias History = JSONFile<[LogEvent]>

extension JSONFile where Value == [LogEvent] {
    public init(directory: URL) { self.init(directory: directory, name: "history") { [] } }

    /// Moves what's finished here and returns it all. Saved here before it's dropped there, so stopping halfway loses
    /// nothing, and the same one arriving twice counts once.
    public func collect(from file: StateFile, now: Date) throws -> [LogEvent] {
        let moving = try file.read().finished(now: now)
        guard !moving.isEmpty else { return try read() }
        let all = try update { log in
            let known = Set(log)
            log = (log + moving.filter { !known.contains($0) }).filter { $0.date > now - 30 * 86400 }
            return log
        }
        try file.update { $0.forget(moving) }
        return all
    }
}

/// JSON state shared between the app and its extensions. Writers take a file lock;
/// readers don't need one because the file is replaced atomically.
public struct JSONFile<Value: Codable>: Sendable {
    let url: URL
    private let initial: @Sendable () throws -> Value
    public init(directory: URL, name: String, initial: @escaping @Sendable () throws -> Value) {
        url = directory.appendingPathComponent(name + ".json")
        self.initial = initial
    }

    public func read() throws -> Value {
        // Only a missing file means "new". Unreadable data must throw, never be reset.
        guard FileManager.default.fileExists(atPath: url.path) else { return try initial() }
        return try JSONDecoder().decode(Value.self, from: Data(contentsOf: url))
    }

    /// Nothing is saved if `change` throws.
    @discardableResult
    public func update<T>(_ change: (inout Value) throws -> T) throws -> T {
        let fd = open(url.path + ".lock", O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown) }
        // Never waits for good: iOS can pause the app or an extension in the middle of its turn.
        let start = Date()
        while flock(fd, LOCK_EX | LOCK_NB) != 0 {
            guard Date().timeIntervalSince(start) < 2 else { close(fd); throw CocoaError(.fileLocking) }
            usleep(20_000)
        }
        defer { flock(fd, LOCK_UN); close(fd) }
        var state = try read()
        let result = try change(&state)
        try JSONEncoder().encode(state).write(to: url, options: .atomic)
        return result
    }
}
