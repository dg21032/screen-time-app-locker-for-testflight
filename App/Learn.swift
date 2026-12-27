import LockCore
import SwiftUI

enum LearnRoute: Hashable { case category(String), course(String), topic(String), notebook, entry(UUID), achievements }

extension LearnLevel {
    var label: String { ["Beginner", "Intermediate", "Advanced", "Expert"][rawValue] }
}

struct LearnTab: View {
    @EnvironmentObject private var model: Model
    @State private var search = ""

    var body: some View {
        NavigationStack(path: $model.learnPath) {
            ScrollView {
                VStack(spacing: 16) {
                    if search.isEmpty { home } else { results }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Learn")
            .searchable(text: $search, prompt: "Search or type any topic")
            .navigationDestination(for: LearnRoute.self) { route in
                switch route {
                case .category(let name): CategoryPage(name: name)
                case .course(let name): CoursePage(name: name)
                case .topic(let name): TopicPage(topic: name)
                case .notebook: NotebookPage()
                case .entry(let id): EntryPage(id: id)
                case .achievements: AchievementsPage()
                }
            }
        }
    }

    @ViewBuilder private var home: some View {
        let learn = model.learn, now = Date()
        if let problem = Tutors.problem {
            Card { Label(problem, systemImage: "exclamationmark.triangle.fill").font(.subheadline) }
        }
        StatusCard()
        let due = learn.due(now: now).count, next = learn.next(in: Catalog.current)
        Card {
            Text(learn.entries.isEmpty ? "Start here" : "Continue").font(.headline)
            VStack(alignment: .leading, spacing: 3) {
                Text(next.topic).font(.title3.bold())
                Text([next.course?.name, next.level.label].compactMap { $0 }.joined(separator: ", ")).font(.subheadline).foregroundStyle(.secondary)
            }
            LessonButton(title: learn.entries.isEmpty ? "Start your first lesson" : "Next lesson", scope: next.topic)
            if due > 0 {
                LessonButton(title: "Review \(due) idea\(due == 1 ? "" : "s")", scope: Catalog.reviews, count: min(due, 5), prominent: false)
            }
        }
        HStack(spacing: 12) {
            tile("Notebook", "\(learn.entries.filter { !$0.hidden }.count) saved", "book.closed.fill", .notebook)
            tile("Achievements", "\(learn.earned.count) of \(Achievement.allCases.count)", "trophy.fill", .achievements)
        }
        if !learn.courses.isEmpty {
            Card {
                Text("Your courses").font(.headline)
                ForEach(learn.courses.prefix(4), id: \.name) { CourseRow(course: $0) }
            }
        }
        if !learn.ownTopics.isEmpty {
            Card {
                Text("Your own topics").font(.headline)
                ForEach(learn.ownTopics.prefix(6), id: \.self) { TopicRow(topic: $0) }
            }
        }
        VStack(alignment: .leading, spacing: 12) {
            Text("Explore").font(.title2.bold())
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                ForEach(Catalog.all, id: \.name) { c in tile(c.name, "\(c.courses.count) courses", c.icon, .category(c.name)) }
            }
        }
        Text("An AI on your phone writes the lessons, so it can get facts wrong. Nothing leaves your phone.")
            .font(.footnote).foregroundStyle(.secondary)
    }

    @ViewBuilder private var results: some View {
        let typed = String(search.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)), found = Catalog.search(typed)
        if !typed.isEmpty, !found.contains(where: { $0.topic.lowercased() == typed.lowercased() }) {
            Card {
                Text("Learn about “\(typed)”").font(.headline)
                LessonButton(title: "Start a lesson", scope: typed)
            }
        }
        if !found.isEmpty {
            Card { ForEach(found.prefix(30), id: \.topic) { TopicRow(topic: $0.topic, detail: $0.course.name) } }
        }
    }

    private func tile(_ title: String, _ detail: String, _ icon: String, _ route: LearnRoute) -> some View {
        NavigationLink(value: route) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: icon).font(.title2).foregroundStyle(.tint).frame(height: 28)
                Text(title).font(.headline).lineLimit(1).minimumScaleFactor(0.8)
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct LessonButton: View {
    @EnvironmentObject private var model: Model
    let title: String, scope: String
    var count = 1, prominent = true
    var body: some View {
        BigButton(title: title, prominent: prominent) { model.practice(.learn(topic: scope, count: count)) }
            .disabled(Tutors.problem != nil).opacity(Tutors.problem == nil ? 1 : 0.4)
    }
}

private struct StatusCard: View {
    @EnvironmentObject private var model: Model
    var body: some View {
        let learn = model.learn, now = Date(), done = learn.doneToday(now: now, calendar: .current), streak = learn.streak(now: now, calendar: .current)
        Card {
            HStack(alignment: .firstTextBaseline) {
                Text(learn.rank.name).font(.title2.bold())
                Spacer()
                Text("\(learn.points) points").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
            if let next = learn.nextRank {
                ProgressView(value: Double(learn.points - learn.rank.points), total: Double(next.points - learn.rank.points))
                Text("\(next.points - learn.points) points to \(next.name)").font(.footnote).foregroundStyle(.secondary)
            }
            HStack {
                Label("\(streak) day\(streak == 1 ? "" : "s") in a row", systemImage: "flame.fill")
                Spacer()
                Label("\(done) of \(learn.dailyGoal) today", systemImage: done >= learn.dailyGoal ? "checkmark.circle.fill" : "circle")
            }
            .font(.subheadline.weight(.semibold))
        }
    }
}

// MARK: Courses

/// Four segments, one for each level.
struct LevelBar: View {
    let steps: Int
    var body: some View {
        HStack(spacing: 4) {
            ForEach(LearnLevel.allCases, id: \.self) { level in
                let part = Double(min(max(steps - level.rawValue * LearnLevel.passes, 0), LearnLevel.passes)) / Double(LearnLevel.passes)
                Capsule().fill(Theme.quiet)
                    .overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(Theme.action).frame(width: g.size.width * part) } }
                    .frame(height: 6)
            }
        }
        .accessibilityElement().accessibilityLabel("\(steps) of \(LearnLevel.allSteps) steps done")
    }
}

private struct CourseRow: View {
    @EnvironmentObject private var model: Model
    let course: Course
    var body: some View {
        NavigationLink(value: LearnRoute.course(course.name)) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(course.name).fontWeight(.semibold)
                    if model.learn.isComplete(course) { Image(systemName: "graduationcap.fill").foregroundStyle(.tint).accessibilityLabel("Complete") }
                    Spacer()
                    Text(model.learn.progress(course), format: .percent.precision(.fractionLength(0))).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                }
                ProgressView(value: model.learn.progress(course))
            }
            .padding(.vertical, 6).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct TopicRow: View {
    @EnvironmentObject private var model: Model
    let topic: String
    var detail: String?
    var body: some View {
        NavigationLink(value: LearnRoute.topic(topic)) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(topic).fontWeight(.semibold)
                    Spacer()
                    Text(detail ?? (model.learn.isMastered(topic) ? "Mastered" : model.learn.level(topic).label)).font(.subheadline).foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                }
                LevelBar(steps: model.learn.steps(topic))
            }
            .padding(.vertical, 6).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct Page<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView { VStack(spacing: 16) { content }.padding(16) }
            .background(Color(.systemGroupedBackground)).navigationTitle(title).navigationBarTitleDisplayMode(.large)
    }
}

private struct CategoryPage: View {
    let name: String
    var body: some View {
        Page(title: name) {
            Card { ForEach(Catalog.category(named: name)?.courses ?? [], id: \.name) { CourseRow(course: $0) } }
            LessonButton(title: "Surprise me with anything in \(name)", scope: name, prominent: false)
        }
    }
}

private struct CoursePage: View {
    @EnvironmentObject private var model: Model
    let name: String
    var body: some View {
        if let course = Catalog.course(named: name) {
            let next = model.learn.next(in: name)
            Page(title: name) {
                Card {
                    Text("Next: \(next.topic)").font(.headline)
                    Text("\(next.level.label). You go through every topic at one level, then move up.").font(.subheadline).foregroundStyle(.secondary)
                    LessonButton(title: "Next lesson", scope: name)
                }
                Card { ForEach(course.topics, id: \.self) { TopicRow(topic: $0) } }
            }
        }
    }
}

private struct TopicPage: View {
    @EnvironmentObject private var model: Model
    let topic: String
    var body: some View {
        let learn = model.learn, done = learn.entries.reversed().filter { $0.topic == topic && !$0.hidden }
        Page(title: topic) {
            Card {
                Text(learn.isMastered(topic) ? "Mastered" : learn.level(topic).label).font(.title3.bold())
                LevelBar(steps: learn.steps(topic))
                Text("\(LearnLevel.passes) correct lessons finish each level.").font(.subheadline).foregroundStyle(.secondary)
                LessonButton(title: learn.isMastered(topic) ? "Keep learning" : "Next lesson", scope: topic)
                if learn.steps(topic) == 0 {
                    Menu("I already know the basics") {
                        ForEach(LearnLevel.allCases.dropFirst(), id: \.self) { level in
                            Button("Start at \(level.label)") { model.learning { $0.start(topic, at: level) } }
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            if !done.isEmpty { Card { Text("What you've learned").font(.headline); ForEach(done) { EntryRow(entry: $0) } } }
        }
    }
}

// MARK: Notebook

private struct EntryRow: View {
    let entry: LearnEntry
    var body: some View {
        NavigationLink(value: LearnRoute.entry(entry.id)) {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(entry.title).fontWeight(.semibold)
                    Spacer()
                    if entry.starred { Image(systemName: "star.fill").foregroundStyle(Theme.amber).accessibilityLabel("Starred") }
                }
                Text(entry.takeaway).font(.subheadline).lineLimit(2)
                Text("\(entry.topic), \(entry.date.formatted(date: .abbreviated, time: .omitted))").font(.footnote).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct NotebookPage: View {
    @EnvironmentObject private var model: Model
    @State private var search = ""
    @State private var starredOnly = false
    @State private var category: String?

    private var shown: [LearnEntry] {
        model.learn.entries.reversed().filter { e in
            !e.hidden && (!starredOnly || e.starred) && (category == nil || e.course?.category == category)
                && (search.isEmpty || [e.title, e.takeaway, e.topic, e.lesson, e.answer].contains { $0.localizedCaseInsensitiveContains(search) })
        }
    }

    var body: some View {
        let entries = shown
        List {
            if entries.isEmpty {
                Text(model.learn.entries.isEmpty ? "Every lesson you finish is saved here." : "Nothing matches.").foregroundStyle(.secondary)
            }
            ForEach(entries) { EntryRow(entry: $0) }
        }
        .navigationTitle("Notebook")
        .searchable(text: $search, prompt: "Search what you've learned")
        .toolbar {
            Menu("Filter", systemImage: starredOnly || category != nil ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle") {
                Toggle("Starred only", isOn: $starredOnly)
                Picker("Category", selection: $category) {
                    Text("Every category").tag(String?.none)
                    ForEach(model.learn.categories, id: \.self) { Text($0).tag(String?.some($0)) }
                }
            }
            if !entries.isEmpty {
                ShareLink(item: entries.map { "\($0.title) (\($0.topic))\n\($0.takeaway)" }.joined(separator: "\n\n"))
            }
        }
    }
}

private struct EntryPage: View {
    @EnvironmentObject private var model: Model
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var confirming = false

    var body: some View {
        if let e = model.learn.entries.first(where: { $0.id == id }) {
            Page(title: e.title) {
                Card {
                    Text(e.takeaway).font(.title3.weight(.semibold))
                    Text("\(e.topic), \(e.level.label), \(e.date.formatted(date: .abbreviated, time: .omitted))").font(.footnote).foregroundStyle(.secondary)
                }
                if !e.lesson.isEmpty { Card { Text("Lesson").font(.headline); Text(e.lesson).lineSpacing(3) } }
                if !e.answer.isEmpty {
                    Card { Text(e.question).font(.headline); Text(e.answer); Text("Your answer").font(.footnote).foregroundStyle(.secondary) }
                }
                if e.canReview {
                    let ready = e.dueAt <= Date()
                    Text(ready ? "Ready to review now" : "Next review \(e.dueAt.formatted(.relative(presentation: .named)))").font(.subheadline).foregroundStyle(.secondary)
                }
                Button("Remove from notebook", role: .destructive) { confirming = true }.frame(minHeight: 44)
            }
            .toolbar {
                Button(e.starred ? "Unstar" : "Star", systemImage: e.starred ? "star.fill" : "star") { model.learning { $0.setStarred(id, !e.starred) } }
            }
            .confirmationDialog("Remove this lesson?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Remove", role: .destructive) { model.learning { $0.hide(id) }; dismiss() }
            } message: { Text("It won't come up for review. You keep the points.") }
        }
    }
}

// MARK: Achievements

private struct AchievementsPage: View {
    @EnvironmentObject private var model: Model

    var body: some View {
        let learn = model.learn, now = Date()
        Page(title: "Achievements") {
            Card {
                Text("Your learning").font(.headline)
                row("Lessons finished", learn.entries.count)
                row("Reviews passed", learn.reviewDates.count)
                row("Topics mastered", Set(learn.entries.map(\.topic)).filter(learn.isMastered).count)
                row("Courses completed", learn.courses.filter(learn.isComplete).count)
                let tries = learn.entries.count + learn.reviewDates.count + learn.missed
                if tries > 0 { row("Answers right", "\((tries - learn.missed) * 100 / tries)%") }
                Stepper("Daily goal: \(learn.dailyGoal) lesson\(learn.dailyGoal == 1 ? "" : "s")", value: Binding(
                    get: { model.learn.dailyGoal }, set: { goal in model.learning { $0.dailyGoal = goal } }), in: 1...20)
            }
            Card {
                Text("Ranks").font(.headline)
                ForEach(LearnRank.all, id: \.name) { rank in
                    HStack {
                        Image(systemName: learn.points >= rank.points ? "checkmark.circle.fill" : "circle").foregroundStyle(.tint)
                        Text(rank.name).fontWeight(rank == learn.rank ? .bold : .regular)
                        Spacer()
                        Text("\(rank.points)").monospacedDigit().foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Card {
                Text("Badges").font(.headline)
                ForEach(Achievement.allCases.sorted { (learn.earned[$0] != nil ? 0 : 1) < (learn.earned[$1] != nil ? 0 : 1) }, id: \.self) { a in
                    let date = learn.earned[a]
                    HStack(spacing: 14) {
                        Image(systemName: a.icon).font(.title3).frame(width: 46, height: 46)
                            .foregroundStyle(date != nil ? Theme.deep : Color.secondary)
                            .background(date != nil ? Theme.amber : Theme.quiet, in: Circle())
                        VStack(alignment: .leading, spacing: 3) {
                            Text(a.title).fontWeight(.semibold)
                            Text(a.detail).font(.subheadline).foregroundStyle(.secondary)
                            if date == nil, a.target > 1 {
                                ProgressView(value: Double(learn.progress(a, now: now, calendar: .current)), total: Double(a.target))
                            }
                        }
                        Spacer(minLength: 0)
                        if let date { Text(date.formatted(.dateTime.month(.abbreviated).day())).font(.footnote).foregroundStyle(.secondary) }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
    private func row(_ title: String, _ value: Int) -> some View { row(title, "\(value)") }
    private func row(_ title: String, _ value: String) -> some View {
        HStack { Text(title).foregroundStyle(.secondary); Spacer(); Text(value).fontWeight(.semibold).monospacedDigit() }
    }
}

// MARK: Choosing what a lock teaches

struct ScopePicker: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var scope: String
    @State private var search = ""

    var body: some View {
        let typed = String(search.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        List {
            if typed.isEmpty {
                Section {
                    choice(Catalog.current, "Your current course")
                    choice(Catalog.reviews, "Your reviews, then new lessons")
                }
                ForEach(Catalog.all, id: \.name) { category in
                    Section(category.name) {
                        choice(category.name, "Anything in \(category.name), at random")
                        ForEach(category.courses, id: \.name) { course in
                            DisclosureGroup(course.name) {
                                choice(course.name, "The whole course")
                                ForEach(course.topics, id: \.self) { choice($0, $0) }
                            }
                        }
                    }
                }
            } else {
                choice(typed, "“\(typed)”")
                ForEach(Catalog.search(typed).prefix(30), id: \.topic) { choice($0.topic, $0.topic) }
            }
        }
        .navigationTitle("Learn about").navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search or type any topic")
    }

    private func choice(_ value: String, _ title: String) -> some View {
        Button { scope = value; dismiss() } label: {
            HStack { Text(title).foregroundStyle(Color.primary); Spacer(); if scope == value { Image(systemName: "checkmark").fontWeight(.bold) } }
        }
    }
}
