import LockCore
import SwiftUI

enum AppTab: Hashable { case locks, learn, train, friends, progress }

struct RootTabs: View {
    private static let mark = Bolt.image(size: 26, posts: .black, bar: .black).withRenderingMode(.alwaysTemplate)
    @EnvironmentObject private var model: Model
    var body: some View {
        TabView(selection: $model.tab) {
            HomeView().tabItem { Label { Text("Locks") } icon: { Image(uiImage: Self.mark) } }.tag(AppTab.locks)
            LearnTab().tabItem { Label("Learn", systemImage: "book.fill") }.tag(AppTab.learn)
            TrainTab().tabItem { Label("Train", systemImage: "figure.run") }.tag(AppTab.train)
            FriendsTab().tabItem { Label("Friends", systemImage: "person.2.fill") }.tag(AppTab.friends)
            ProgressTab().tabItem { Label("Progress", systemImage: "chart.bar.fill") }.tag(AppTab.progress)
        }
    }
}

private struct TabPage<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    var body: some View {
        NavigationStack { PageBody { content }.navigationTitle(title).settingsButton() }
    }
}

struct TrainTab: View {
    @EnvironmentObject private var model: Model
    @AppStorage("mathLevel") private var level = MathLevel.medium
    @State private var wanted: ProFeature?
    @ObservedObject private var store = Store.shared

    private func move(_ kind: MoveKind, _ count: Int) {
        if store.plan.allows(kind) { model.practice(.move(kind: kind, count: count)) } else { wanted = .moves }
    }

    var body: some View {
        TabPage(title: "Train") {
            Text("Try a challenge before you put it on a lock.").foregroundStyle(Theme.dim).padding(.bottom, 20).proSheet($wanted)
            Card("Math") {
                Segments(options: MathLevel.allCases, selection: $level) { $0.label }
                BigButton(title: "5 problems") { model.practice(.math(level: level, count: 5)) }
            }
            Card("Move") {
                BigButton(title: "Walk 30 steps", prominent: false) { move(.steps, 30) }
                BigButton(title: "5 squats", prominent: false) { move(.squats, 5) }
                BigButton(title: "5 push-ups", prominent: false) { move(.pushups, 5) }
                Text("The camera counts squats and push-ups. Video is never saved.").font(.footnote).foregroundStyle(Theme.dim)
            }
        }
    }
}

struct ProgressTab: View {
    @EnvironmentObject private var model: Model

    var body: some View {
        let state = model.state, now = Date()
        TabPage(title: "Progress") {
            TodayCard(now: now)
            TrackCard(state: state, now: now)
            if UsageCard.isAvailable { UsageCard() }
            WeekCard(state: state, now: now)
            if !state.locks.isEmpty {
                Card("Opens left today") {
                    ForEach(state.locks) { lock in
                        let left = state.opensLeft(lock, now: now, calendar: .current)
                        VStack(spacing: 8) {
                            HStack(spacing: 12) {
                                LockIcon(lock: lock)
                                Text(lock.name).fontWeight(.medium)
                                Spacer()
                                Text("\(left) of \(lock.opensPerDay)").monospacedDigit().foregroundStyle(Theme.dim)
                            }
                            Pips(filled: left, total: lock.opensPerDay)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            if !state.events.isEmpty { RecentCard(events: state.events, locks: state.locks) }
        }
    }
}

/// What happened lately, by day.
private struct RecentCard: View {
    let events: [LogEvent], locks: [Lock]
    @State private var showsAll = false

    var body: some View {
        let sorted = events.sorted { $0.date > $1.date }
        let shown = Array(sorted.prefix(showsAll ? 50 : 6))
        let days = Dictionary(grouping: shown) { Calendar.current.startOfDay(for: $0.date) }.sorted { $0.key > $1.key }
        Card("Recent") {
            ForEach(days, id: \.key) { day, list in
                VStack(alignment: .leading, spacing: 0) {
                    Text(title(day)).font(.footnote).foregroundStyle(Theme.dim).padding(.bottom, 6)
                    ForEach(Array(list.enumerated()), id: \.offset) { i, event in
                        if i > 0 { Line() }
                        row(event)
                    }
                }
            }
            if sorted.count > 6 {
                Button(showsAll ? "Show less" : "Show more") { showsAll.toggle() }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.mint).frame(minHeight: 44)
            }
        }
    }

    private func row(_ event: LogEvent) -> some View {
        let lock = locks.first { $0.id == event.lockID }, opened = event.kind == .opened
        return HStack(spacing: 12) {
            LockIcon(lock: lock, limit: 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(lock?.name ?? "Deleted lock").fontWeight(.medium)
                Text(opened ? "Opened for \(shortTime(event.minutes * 60))" : "Walked away")
                    .font(.subheadline).foregroundStyle(opened ? Theme.dim : Theme.signal)
                if let why = event.intention { Text(why).font(.subheadline).foregroundStyle(Theme.dim).lineLimit(2) }
            }
            Spacer(minLength: 0)
            Text(event.date, format: .dateTime.hour().minute()).font(.subheadline).monospacedDigit().foregroundStyle(Theme.dim)
        }
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }

    private func title(_ day: Date) -> String {
        if Calendar.current.isDateInToday(day) { return "Today" }
        if Calendar.current.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }
}
