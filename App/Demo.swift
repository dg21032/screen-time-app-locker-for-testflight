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

    private static var numbers: UUID?
    private static func tapButton() {
        if let numbers { Engine.request(Route(lockIDs: [numbers], link: nil, at: Date())) }
    }

    static func prepare() {
        guard screen != nil else { return }
        let args = ProcessInfo.processInfo.arguments
        if !args.contains("-keep") {
            Looks.chosen = args.firstIndex(of: "-look").flatMap { $0 + 1 < args.count ? Look(rawValue: args[$0 + 1]) : nil } ?? .dark
            UserDefaults.standard.removeObject(forKey: "profile")
            UserDefaults.standard.removeObject(forKey: "remindAt")
        }
        guard isLive else { return }
        if args.contains("-keep") { return }
        try? FileManager.default.contentsOfDirectory(at: Engine.directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }.forEach(FileManager.default.removeItem)
        let locks = [Lock(name: "Waiting", selection: Data(), waitSeconds: 6),
                     Lock(name: "Numbers", selection: Data(), task: .math(level: .easy, count: 2)),
                     Lock(name: "Lesson", selection: Data(), task: .learn(topic: "History", count: 1)),
                     Lock(name: "Squats", selection: Data(), task: .move(kind: .squats, count: 3))]
            + (args.contains("-ads") ? [Lock(name: "Videos", selection: Data(), task: .ads(count: 2))] : [])
        try? Engine.file.update { state in for lock in locks { try state.add(lock, now: Date() - 3600) } }
        // What the button on a locked app does, once while opening and once while Holdfast is already open.
        numbers = locks[1].id
        if args.contains("-tapped") { tapButton() }
        // The test says when, because a slow Mac can take longer than any fixed wait.
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
            Demo.tapButton()
        }, "holdfast.demo.tap" as CFString, nil, .deliverImmediately)
        if ProcessInfo.processInfo.arguments.contains("-notes") { try? Engine.notes.update { $0 = notes() } }
    }

    static func learn() -> LearnState {
        let now = Date()
        var s = LearnState()
        let past: [(String, String, String)] = [
            ("Coffee", "Why coffee keeps you awake", "Caffeine blocks the brain signal that builds up sleepiness."),
            ("The Silk Road", "What the Silk Road carried", "Ideas, faiths and inventions travelled the same routes as silk."),
            ("Color and light", "Why the sky is blue", "Air scatters short blue wavelengths much more than long red ones."),
            ("The Black Death", "How the plague spread", "Fleas and trade ships carried it from port to port."),
            ("Castles", "Why castles had moats", "Water kept attackers from digging under the walls."),
            ("The Black Death", "What changed for workers", "With fewer people left to work, those who survived could ask for better pay."),
            ("The printing press", "Why books got cheap", "Reusable metal type made copying far faster than writing by hand.")]
        for (i, p) in past.enumerated() {
            let date = now - Double(past.count - 1 - i) * 86400 - 60
            _ = s.record(LearnEntry(date: date, topic: p.0, level: s.level(p.0), title: p.1, lesson: p.2 + " " + p.2, question: "How does it work?",
                                    takeaway: p.2, answer: "In my own words, " + p.2.lowercased(), keyPoints: [p.2]), now: date, calendar: .current)
        }
        s.setStarred(s.entries[1].id, true)
        return s
    }

    static func notes(added: Date = Date()) -> NotesLibrary {
        var library = NotesLibrary()
        let text = "Cells and energy\n\nMitochondria turn sugar and oxygen into ATP, the molecule a cell spends to do work. Muscle cells hold thousands of them because they need so much energy.\n\n"
        _ = try? library.add(name: "Biology chapter 4", text: String(repeating: text, count: 40), now: added)
        for i in 0..<2 { library.pass("Biology chapter 4", part: i) }
        return library
    }

    static func state() -> AppState {
        let now = Date(), calendar = Calendar.current
        var s = AppState(startedAt: now - 20 * 86400)
        let social = Lock(name: "Social", selection: Data(), waitSeconds: 60, task: .learn(topic: "History", count: 3))
        let video = Lock(name: "Video", selection: Data(), waitSeconds: 30, maxSessionMinutes: 30, task: .math(level: .medium, count: 5))
        let work = Lock(name: "News", selection: Data(), rule: .dailyLimit(minutes: 30), waitSeconds: 300, task: .move(kind: .squats, count: 10))
        for lock in [social, video, work] { try? s.add(lock, now: now - 20 * 86400) }
        // Gave in once, nine days ago.
        var easier = social; easier.maxSessionMinutes = 30
        let slip = now - 9 * 86400
        _ = try? s.startWait(social.id, purpose: .edit, now: slip, calendar: calendar)
        _ = try? s.completeStage([social.id], now: slip + 60)
        try? s.beginEdit(social.id, now: slip + 60)
        try? s.update(easier, now: slip + 61)
        // Two weeks of ups and downs for the charts.
        for back in stride(from: 13, through: 1, by: -1) {
            let day = now - Double(back) * 86400
            for i in 0..<[3, 1, 2, 4, 2, 0, 3][back % 7] {
                let at = day - Double(i) * 1500
                if i % 2 == 0 {
                    _ = try? s.startWait(social.id, purpose: .open, now: at, calendar: calendar)
                    s.cancelWait(social.id, now: at + 5)
                } else {
                    _ = try? s.startWait(video.id, purpose: .open, now: at, calendar: calendar)
                    _ = try? s.completeStage([video.id], now: at + 40)
                    _ = try? s.open(video.id, minutes: 5, intention: nil, now: at + 40, calendar: calendar)
                }
            }
        }
        _ = try? s.startFocus(minutes: 50, now: now - 2 * 86400)
        _ = try? s.startWait(social.id, purpose: .open, now: now - 1800, calendar: calendar)
        s.cancelWait(social.id, now: now - 1790)
        _ = try? s.startWait(video.id, purpose: .open, now: now - 90, calendar: calendar)
        _ = try? s.completeStage([video.id], now: now - 50)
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
            case "pro": ProPage(reason: .achievements)
            case "ads": challenge(.ads(count: 3))
            case "wait": challenge(.timer(seconds: 600))
            case "opening": OpeningView(name: "Social")
            case "reading": ChallengeView(wait: ActiveWait(lockIDs: [], name: "Practice", purpose: .open, link: nil, startedAt: Date(), maxMinutes: 1,
                                                           stages: [.learn(topic: "The printing press", count: 3)], practice: true))
            case "notes-read": NotesReaderCheck()
            case "settings": SettingsView()
            case "focus": FocusView()
            case "settings-end": SettingsView().defaultScrollAnchor(.bottom)
            case "math": challenge(.math(level: .medium, count: 5))
            case "lesson": challenge(.learn(topic: "History", count: 3))
            case "squats": challenge(.move(kind: .squats, count: 10))
            case "editor": EditorView(lock: nil)
            case "editor-end": EditorView(lock: nil).defaultScrollAnchor(.bottom)
            case "edit": if let lock = Demo.state().locks.first { EditorView(lock: lock) }
            case "learn-end", "achievements-end", "progress-end": RootTabs().defaultScrollAnchor(.bottom)
            case "hours": NavigationStack { UsagePage() }
            case "lock": NavigationStack { if let lock = model.state.locks.first { LockView(id: lock.id) } }
            default: RootTabs()
            }
        }
        .onAppear {
            if screen.hasPrefix("friends") { Friends.shared.showSample() }
            if screen != "empty" { model.state = Demo.state(); if screen == "focusing" { _ = try? model.state.startFocus(minutes: 50, now: Date() - 700) }; model.learn = Demo.learn(); model.notes = Demo.notes(added: Date() - 30 * 86400) }
            if screen == "settings-sheet" { model.showsSettings = true }
            model.learnPath = ["category": [.category("History")], "course": [.course("The Middle Ages")], "topic": [.topic("The Black Death")], "notebook": [.notebook],
                               "achievements": [.achievements], "notes": [.topic("Biology chapter 4")], "achievements-end": [.achievements]][screen] ?? []
            model.tab = !model.learnPath.isEmpty ? .learn : ["learn": .learn, "learn-end": .learn, "learn-free": .learn, "train": .train, "friends": .friends, "progress": .progress, "progress-end": .progress][screen] ?? .locks
        }
    }

    private func challenge(_ c: Challenge) -> some View {
        ChallengeView(wait: ActiveWait(lockIDs: [], name: "Social", purpose: .open, link: nil, startedAt: Date() - 20, maxMinutes: 15, stages: [c]))
    }
}
#endif
