import LockCore
import SwiftUI

enum AppTab: Hashable { case locks, learn, train, progress }

struct RootTabs: View {
    @EnvironmentObject private var model: Model
    var body: some View {
        TabView(selection: $model.tab) {
            HomeView().tabItem { Label("Locks", systemImage: "lock.fill") }.tag(AppTab.locks)
            LearnTab().tabItem { Label("Learn", systemImage: "book.fill") }.tag(AppTab.learn)
            TrainTab().tabItem { Label("Train", systemImage: "figure.run") }.tag(AppTab.train)
            ProgressTab().tabItem { Label("Progress", systemImage: "chart.bar.fill") }.tag(AppTab.progress)
        }
    }
}

private struct TabPage<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    var body: some View {
        NavigationStack {
            ScrollView { VStack(spacing: 16) { content }.padding(16) }
                .scrollDismissesKeyboard(.interactively)
                .background(Color(.systemGroupedBackground))
                .navigationTitle(title)
        }
    }
}

struct TrainTab: View {
    @EnvironmentObject private var model: Model
    @AppStorage("mathLevel") private var level = MathLevel.medium

    var body: some View {
        TabPage(title: "Train") {
            Text("Try a challenge here first, then choose it for a lock.")
                .foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            Card {
                Label("Math", systemImage: "function").font(.headline)
                Picker("Level", selection: $level) { ForEach(MathLevel.allCases, id: \.self) { Text($0.label).tag($0) } }.pickerStyle(.segmented)
                BigButton(title: "5 problems") { model.practice(.math(level: level, count: 5)) }
            }
            Card {
                Label("Move", systemImage: "figure.run").font(.headline)
                BigButton(title: "Walk 30 steps", prominent: false) { model.practice(.move(kind: .steps, count: 30)) }
                BigButton(title: "5 squats", prominent: false) { model.practice(.move(kind: .squats, count: 5)) }
                BigButton(title: "5 push-ups", prominent: false) { model.practice(.move(kind: .pushups, count: 5)) }
                Text("The camera counts squats and push-ups. Video is never saved.").font(.footnote).foregroundStyle(.secondary)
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
            if !state.locks.isEmpty {
                Card {
                    Text("Opens left today").font(.headline)
                    ForEach(state.locks) { lock in
                        HStack {
                            Text(lock.name)
                            Spacer()
                            Text("\(state.opensLeft(lock, now: now, calendar: .current)) of \(lock.opensPerDay)").fontWeight(.semibold).monospacedDigit()
                        }
                    }
                }
            }
            if !state.events.isEmpty {
                Card {
                    Text("Recent").font(.headline)
                    ForEach(Array(state.events.sorted { $0.date > $1.date }.prefix(20).enumerated()), id: \.offset) { _, event in
                        let name = state.locks.first { $0.id == event.lockID }?.name ?? "a deleted lock"
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading) {
                                Text(event.kind == .opened ? "Opened \(name)" : "Walked away from \(name)")
                                if let why = event.intention { Text(why).font(.footnote).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            Text(event.date, format: .relative(presentation: .named)).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}
