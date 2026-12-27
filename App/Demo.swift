#if DEBUG
import LockCore
import SwiftUI

/// Screens with sample data for CI screenshots: launch with `-demo home`.
enum Demo {
    static let screen: String? = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-demo"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }()

    /// `-demo app` runs the whole app on sample locks, for UI tests.
    static let isLive = screen == "app"

    static func prepare() {
        guard isLive else { return }
        try? FileManager.default.contentsOfDirectory(at: Engine.directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }.forEach(FileManager.default.removeItem)
        let locks = [Lock(name: "Waiting", selection: Data(), waitSeconds: 6),
                     Lock(name: "Numbers", selection: Data(), task: .math(level: .easy, count: 2)),
                     Lock(name: "Lesson", selection: Data(), task: .learn(topic: "Space", count: 1)),
                     Lock(name: "Squats", selection: Data(), task: .move(kind: .squats, count: 3))]
        try? Engine.file.update { state in for lock in locks { try state.add(lock, now: Date() - 3600) } }
    }

    static func state() -> AppState {
        let now = Date(), calendar = Calendar.current
        var s = AppState(startedAt: now - 4 * 86400)
        let social = Lock(name: "Instagram", selection: Data(), waitSeconds: 60, task: .learn(topic: "Space", count: 3))
        let video = Lock(name: "Video", selection: Data(), waitSeconds: 30, maxSessionMinutes: 30, task: .math(level: .medium, count: 5))
        let work = Lock(name: "News", selection: Data(), rule: .dailyLimit(minutes: 30), waitSeconds: 300, task: .move(kind: .squats, count: 10))
        for lock in [social, video, work] { try? s.add(lock, now: now - 3600) }
        _ = try? s.startWait(social.id, purpose: .open, now: now - 1800, calendar: calendar)
        s.cancelWait(social.id, now: now - 1790)
        _ = try? s.startWait(video.id, purpose: .open, now: now - 90, calendar: calendar)
        _ = try? s.completeStage([video.id], now: now - 50)
        s.addLearned(Learned(date: now - 86400, topic: "Space", title: "Why the sky is blue", takeaway: "Air scatters short blue wavelengths much more than long red ones."))
        _ = try? s.open(video.id, minutes: 10, intention: nil, now: now - 50, calendar: calendar)
        return s
    }
}

struct DemoView: View {
    @EnvironmentObject private var model: Model
    let screen: String

    var body: some View {
        Group {
            switch screen {
            case "welcome": WelcomeView()
            case "wait": challenge(.timer(seconds: 600))
            case "math": challenge(.math(level: .medium, count: 5))
            case "lesson": challenge(.learn(topic: "Space", count: 3))
            case "squats": challenge(.move(kind: .squats, count: 10))
            case "editor": EditorView(lock: nil)
            case "lock": NavigationStack { if let lock = model.state.locks.first { LockView(id: lock.id) } }
            default: RootTabs()
            }
        }
        .onAppear {
            if screen != "empty" { model.state = Demo.state() }
            model.tab = ["learn": .learn, "train": .train, "progress": .progress][screen] ?? .locks
        }
    }

    private func challenge(_ c: Challenge) -> some View {
        ChallengeView(wait: ActiveWait(lockIDs: [], name: "Instagram", purpose: .open, link: nil, startedAt: Date() - 20, maxMinutes: 15, stages: [c]))
    }
}
#endif
