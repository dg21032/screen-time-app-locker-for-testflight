import Foundation

public typealias StateFile = JSONFile<AppState>

extension JSONFile where Value == AppState {
    public init(directory: URL) { self.init(directory: directory, name: "state") { AppState() } }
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
        guard fd >= 0, flock(fd, LOCK_EX) == 0 else {
            if fd >= 0 { close(fd) }
            throw CocoaError(.fileWriteUnknown)
        }
        defer { flock(fd, LOCK_UN); close(fd) }
        var state = try read()
        let result = try change(&state)
        try JSONEncoder().encode(state).write(to: url, options: .atomic)
        return result
    }
}
