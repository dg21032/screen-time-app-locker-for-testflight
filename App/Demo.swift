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
        guard screen != nil else { return }
        let args = ProcessInfo.processInfo.arguments
        if !args.contains("-keep") {
            Looks.chosen = args.firstIndex(of: "-look").flatMap { $0 + 1 < args.count ? Look(rawValue: args[$0 + 1]) : nil } ?? .dark
            UserDefaults.standard.removeObject(forKey: "profile")
        }
        guard isLive else { return }
        try? FileManager.default.contentsOfDirectory(at: Engine.directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }.forEach(FileManager.default.removeItem)
        let locks = [Lock(name: "Waiting", selection: Data(), waitSeconds: 6),
                     Lock(name: "Numbers", selection: Data(), task: .math(level: .easy, count: 2)),
                     Lock(name: "Lesson", selection: Data(), task: .learn(topic: "Space", count: 1)),
                     Lock(name: "Squats", selection: Data(), task: .move(kind: .squats, count: 3))]
        try? Engine.file.update { state in for lock in locks { try state.add(lock, now: Date() - 3600) } }
        if ProcessInfo.processInfo.arguments.contains("-notes") { try? Engine.notes.update { $0 = notes() } }
    }

    static func learn() -> LearnState {
        let now = Date()
        var s = LearnState()
        let past: [(String, String, String)] = [
            ("Coffee", "Why coffee keeps you awake", "Caffeine blocks the brain signal that builds up sleepiness."),
            ("Black holes", "What an event horizon is", "Past the event horizon, not even light can get back out."),
            ("Color and light", "Why the sky is blue", "Air scatters short blue wavelengths much more than long red ones."),
            ("The Moon", "Why we see one side", "The Moon turns once per orbit, so the same side always faces us."),
            ("The Sun", "How the Sun shines", "Hydrogen fuses into helium in the core and releases energy."),
            ("The Moon", "Where craters come from", "With no air or rain, impact marks stay for billions of years."),
            ("Mars", "Why Mars is red", "Iron in the soil has rusted.")]
        for (i, p) in past.enumerated() {
            let date = now - Double(past.count - 1 - i) * 86400 - 60
            _ = s.record(LearnEntry(date: date, topic: p.0, level: s.level(p.0), title: p.1, lesson: p.2 + " " + p.2, question: "How does it work?",
                                    takeaway: p.2, answer: "In my own words, " + p.2.lowercased(), keyPoints: [p.2]), now: date, calendar: .current)
        }
        s.setStarred(s.entries[1].id, true)
        return s
    }

    static func notes() -> NotesLibrary {
        var library = NotesLibrary()
        let text = "Cells and energy\n\nMitochondria turn sugar and oxygen into ATP, the molecule a cell spends to do work. Muscle cells hold thousands of them because they need so much energy.\n\n"
        _ = try? library.add(name: "Biology chapter 4", text: String(repeating: text, count: 40), now: Date())
        for i in 0..<2 { library.pass("Biology chapter 4", part: i) }
        return library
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
            case "reading": ChallengeView(wait: ActiveWait(lockIDs: [], name: "Practice", purpose: .open, link: nil, startedAt: Date(), maxMinutes: 1,
                                                           stages: [.learn(topic: "Space", count: 3)], practice: true))
            case "notes-read": NotesReaderCheck()
            case "settings": SettingsView()
            case "settings-end": SettingsView().defaultScrollAnchor(.bottom)
            case "math": challenge(.math(level: .medium, count: 5))
            case "lesson": challenge(.learn(topic: "Space", count: 3))
            case "squats": challenge(.move(kind: .squats, count: 10))
            case "editor": EditorView(lock: nil)
            case "editor-end": EditorView(lock: nil).defaultScrollAnchor(.bottom)
            case "edit": if let lock = Demo.state().locks.first { EditorView(lock: lock) }
            case "learn-end", "achievements-end": RootTabs().defaultScrollAnchor(.bottom)
            case "lock": NavigationStack { if let lock = model.state.locks.first { LockView(id: lock.id) } }
            default: RootTabs()
            }
        }
        .onAppear {
            if screen.hasPrefix("friends") { Friends.shared.showSample() }
            if screen != "empty" { model.state = Demo.state(); model.learn = Demo.learn(); model.notes = Demo.notes() }
            model.learnPath = ["category": [.category("Space")], "course": [.course("The Solar System")], "topic": [.topic("The Moon")], "notebook": [.notebook],
                               "achievements": [.achievements], "notes": [.topic("Biology chapter 4")], "achievements-end": [.achievements]][screen] ?? []
            model.tab = !model.learnPath.isEmpty ? .learn : ["learn": .learn, "learn-end": .learn, "train": .train, "friends": .friends, "progress": .progress][screen] ?? .locks
        }
    }

    private func challenge(_ c: Challenge) -> some View {
        ChallengeView(wait: ActiveWait(lockIDs: [], name: "Instagram", purpose: .open, link: nil, startedAt: Date() - 20, maxMinutes: 15, stages: [c]))
    }
}
#endif
