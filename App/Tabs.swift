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

let topicIdeas = ["Space", "The human body", "Money", "History", "Psychology", "How things work", "Cooking science", "Nature"]

struct TopicIdeas: View {
    @Binding var topic: String
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(topicIdeas, id: \.self) { idea in
                    let on = topic == idea
                    Button(idea) { topic = idea }
                        .buttonStyle(.plain).font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14).frame(minHeight: 44)
                        .foregroundStyle(on ? Theme.onAction : Color.primary)
                        .background(on ? Theme.action : Theme.quiet, in: Capsule())
                        .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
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

struct LearnTab: View {
    @EnvironmentObject private var model: Model
    @AppStorage("topic") private var topic = "Space"

    var body: some View {
        TabPage(title: "Learn") {
            Card {
                Text("What do you want to learn about?").font(.headline)
                TextField("Any topic", text: $topic)
                    .padding(12).background(Theme.quiet, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                TopicIdeas(topic: $topic)
                if let problem = Tutors.problem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill").font(.subheadline)
                } else {
                    BigButton(title: "Start a lesson") { model.practice(.learn(topic: String(topic.prefix(80)), count: 1)) }
                        .disabled(topic.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                Text("An AI on your phone writes the lessons, so it can get facts wrong. Nothing leaves your phone.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if model.state.learned.isEmpty {
                Text("Things you learn will be kept here.").foregroundStyle(.secondary).padding(.top, 8)
            } else {
                Card {
                    Text("What you've learned").font(.headline)
                    ForEach(model.state.learned.prefix(50), id: \.self) { item in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.title).fontWeight(.semibold)
                            Text(item.takeaway).font(.subheadline)
                            Text("\(item.topic), \(item.date.formatted(date: .abbreviated, time: .omitted))").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }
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
            Card {
                Text("Daily goal").font(.headline)
                Stepper(value: Binding(
                    get: { model.state.dailyGoal },
                    set: { goal in model.attempt { try Engine.file.update { $0.dailyGoal = goal } } }), in: 0...100) {
                    Text("At most \(state.dailyGoal) opens").monospacedDigit()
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
