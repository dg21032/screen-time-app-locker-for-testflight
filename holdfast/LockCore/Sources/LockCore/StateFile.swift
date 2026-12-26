import Foundation

/// JSON state shared between the app and its extensions. Writers take a file lock;
/// readers don't need one because the file is replaced atomically.
public struct StateFile: Sendable {
    let url: URL
    public init(directory: URL) { url = directory.appendingPathComponent("state.json") }

    public func read() throws -> AppState {
        // Only a missing file means "new". Unreadable data must throw, never reset locks.
        guard FileManager.default.fileExists(atPath: url.path) else { return AppState() }
        return try JSONDecoder().decode(AppState.self, from: Data(contentsOf: url))
    }

    /// Nothing is saved if `change` throws.
    @discardableResult
    public func update<T>(_ change: (inout AppState) throws -> T) throws -> T {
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
