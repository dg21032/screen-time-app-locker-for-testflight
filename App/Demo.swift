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

    static func state() -> AppState {
        let now = Date(), calendar = Calendar.current
        var s = AppState(startedAt: now - 4 * 86400)
        let social = Lock(name: "Instagram", selection: Data(), waitSeconds: 60)
        let video = Lock(name: "Video", selection: Data(), waitSeconds: 30, maxSessionMinutes: 30)
        let work = Lock(name: "News", selection: Data(), rule: .dailyLimit(minutes: 30), waitSeconds: 300)
        for lock in [social, video, work] { try? s.add(lock, now: now - 3600) }
        _ = try? s.startWait(social.id, purpose: .open, now: now - 1800, calendar: calendar)
        s.cancelWait(social.id, now: now - 1790)
        _ = try? s.startWait(video.id, purpose: .open, now: now - 90, calendar: calendar)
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
            case "wait":
                WaitView(wait: ActiveWait(lockIDs: [], name: "Instagram", purpose: .open, link: nil,
                                          startedAt: Date() - 20, readyAt: Date() + 600, maxMinutes: 15))
            case "editor": EditorView(lock: nil)
            case "lock": NavigationStack { if let lock = model.state.locks.first { LockView(id: lock.id) } }
            default: HomeView()
            }
        }
        .onAppear { if screen != "empty" { model.state = Demo.state() } }
    }
}
#endif
