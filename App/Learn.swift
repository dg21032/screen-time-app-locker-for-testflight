import LockCore
import SwiftUI

enum LearnRoute: Hashable { case category(String), course(String), topic(String), notes(String), notebook, entry(UUID), achievements }

extension LearnLevel {
    var label: String { ["Beginner", "Intermediate", "Advanced", "Expert"][rawValue] }
}

struct LearnTab: View {
    @EnvironmentObject private var model: Model
    @ObservedObject private var store = Store.shared
    @State private var wanted: ProFeature?
    @State private var search = ""

    var body: some View {
        NavigationStack(path: $model.learnPath) {
            PageBody { if search.isEmpty { home } else { results } }
            .navigationTitle("Learn")
            .settingsButton()
            .proSheet($wanted)
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search or type any topic")
            .navigationDestination(for: LearnRoute.self) { route in
                switch route {
                case .category(let name): CategoryPage(name: name)
                case .course(let name): CoursePage(name: name)
                case .topic(let name): TopicPage(topic: name)
                case .notes(let name): NotesPage(name: name)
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
            Card { Label(problem, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(Theme.signal) }
        }
        if store.plan.isPro { continuing(learn, now) } else {
            Card(learn.entries.isEmpty ? "Start here" : "Next lesson") {
                Text("Something new, at random").font(.title2.weight(.semibold)).tracking(-0.4)
                LessonButton(title: "Teach me something", scope: Catalog.anything)
            }
            ProCard(title: learn.earned.isEmpty ? "Pick what you learn" : "You've earned \(learn.earned.count) badge\(learn.earned.count == 1 ? "" : "s")",
                    text: "Pro lets you choose any topic or course and shows your badges, rank and streak.", feature: learn.earned.isEmpty ? .topics : .achievements)
        }
        Matrix {
            tile("Notebook", store.plan.isPro ? "\(store.plan.notebook(learn).count) saved" : "Last \(Plan.freeNotebook) lessons", "book.closed", .notebook)
            if store.plan.isPro {
                tile("Achievements", "\(learn.earned.count) of \(Achievement.allCases.count)", "rosette", .achievements)
            } else {
                Button { wanted = .achievements } label: { tileLabel("Achievements", "With Pro", "lock.fill") }.buttonStyle(Press())
            }
        }
        .padding(.bottom, 22)
        rest(learn)
    }

    @ViewBuilder private func continuing(_ learn: LearnState, _ now: Date) -> some View {
        StatusCard()
        let due = learn.due(now: now).count, next = learn.next(in: learn.current(model.notes))
        Card(learn.entries.isEmpty ? "Start here" : "Continue") {
            VStack(alignment: .leading, spacing: 3) {
                Text(next.topic).font(.title2.weight(.semibold)).tracking(-0.4)
                Text([next.course?.name ?? (model.notes.named(next.topic) == nil ? nil : "Your notes"), next.level.label].compactMap { $0 }.joined(separator: ", ")).font(.subheadline).foregroundStyle(Theme.dim)
            }
            LessonButton(title: learn.entries.isEmpty ? "Start your first lesson" : "Next lesson", scope: next.topic)
            if due > 0 {
                LessonButton(title: "Review \(due) idea\(due == 1 ? "" : "s")", scope: Catalog.reviews, count: min(due, 5), prominent: false)
            }
        }
    }

    @ViewBuilder private func rest(_ learn: LearnState) -> some View {
        Card("Your notes") {
            if model.notes.all.isEmpty {
                Text("Studying for something? Add a PDF or photos of your notes and get lessons, questions and reviews from them.").foregroundStyle(Theme.dim)
            }
            ForEach(model.notes.all) { NotesRow(material: $0) }
            AddNotesButton { model.learnPath = [.topic($0.name)] }
        }
        if !learn.courses.isEmpty {
            Card("Your courses") {
                ForEach(learn.courses.prefix(4), id: \.name) { CourseRow(course: $0) }
            }
        }
        let typed = learn.ownTopics.filter { model.notes.named($0) == nil }
        if !typed.isEmpty {
            Card("Your own topics") {
                ForEach(typed.prefix(6), id: \.self) { TopicRow(topic: $0) }
            }
        }
        Card("Explore") {
            Matrix {
                ForEach(Catalog.all, id: \.name) { c in tile(c.name, "\(c.courses.count) courses", c.icon, .category(c.name)) }
            }
        }
        Text("An AI on your phone writes the lessons, so it can get facts wrong. Lessons, notes and answers stay on your phone.")
            .font(.footnote).foregroundStyle(Theme.dim)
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
        NavigationLink(value: route) { tileLabel(title, detail, icon) }.buttonStyle(Press())
    }
    private func tileLabel(_ title: String, _ detail: String, _ icon: String) -> some View {
            VStack(alignment: .leading, spacing: 3) {
                Image(systemName: icon).font(.title3).foregroundStyle(Theme.mint).frame(height: 26).padding(.bottom, 12).accessibilityHidden(true)
                Text(title).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.75)
                Text(detail).font(.footnote).foregroundStyle(Theme.dim)
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.ink)
    }
}

/// Starts a lesson, or opens the Pro page if picking it needs Pro.
struct LessonButton: View {
    @EnvironmentObject private var model: Model
    @ObservedObject private var store = Store.shared
    @State private var wanted: ProFeature?
    let title: String, scope: String
    var count = 1, prominent = true
    var body: some View {
        let allowed = store.plan.allows(topic: scope, ownNotes: model.notes.all.map(\.name))
        BigButton(title: title, icon: allowed ? "arrow.right" : "lock.fill", prominent: prominent) {
            if allowed { model.practice(.learn(topic: scope, count: count)) } else { wanted = .topics }
        }
        .disabled(allowed && Tutors.problem != nil)
        .proSheet($wanted)
    }
}

private struct StatusCard: View {
    @EnvironmentObject private var model: Model
    var body: some View {
        let learn = model.learn, now = Date(), done = learn.doneToday(now: now, calendar: .current), streak = learn.streak(now: now, calendar: .current)
        Card {
            HStack(alignment: .firstTextBaseline) {
                Text(learn.rank.name).font(.title.weight(.semibold)).tracking(-0.6)
                Spacer()
                Text("\(learn.points) points").monospacedDigit()
            }
            if let next = learn.nextRank {
                Bar(value: Double(learn.points - learn.rank.points) / Double(next.points - learn.rank.points))
                Text("\(next.points - learn.points) points to \(next.name)").font(.footnote).foregroundStyle(Theme.dim)
            }
            HStack {
                Text("\(streak) day\(streak == 1 ? "" : "s") in a row")
                Spacer()
                Text("\(done) of \(learn.dailyGoal) today").foregroundStyle(done >= learn.dailyGoal ? Theme.signal : Theme.text)
            }
            .font(.subheadline.weight(.medium)).monospacedDigit()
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
                Bar(value: part)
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
                    if model.learn.isComplete(course) { Image(systemName: "checkmark").font(.footnote.bold()).foregroundStyle(Theme.signal).accessibilityLabel("Complete") }
                    Spacer()
                    Text(model.learn.progress(course), format: .percent.precision(.fractionLength(0))).font(.subheadline.monospacedDigit()).foregroundStyle(Theme.dim)
                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Theme.dim)
                }
                Bar(value: model.learn.progress(course))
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
                    Text(detail ?? (model.learn.isMastered(topic) ? "Mastered" : model.learn.level(topic).label)).font(.subheadline).foregroundStyle(Theme.dim)
                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Theme.dim)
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
        PageBody { content }.navigationTitle(title).navigationBarTitleDisplayMode(.large)
    }
}

private struct CategoryPage: View {
    let name: String
    var body: some View {
        Page(title: name) {
            Card { ForEach(Catalog.category(named: name)?.courses ?? [], id: \.name) { CourseRow(course: $0) } }
            Card { LessonButton(title: "Surprise me with anything in \(name)", scope: name) }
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
                Card("Next") {
                    Text(next.topic).font(.title2.weight(.semibold)).tracking(-0.4)
                    Text("\(next.level.label). You go through every topic at one level, then move up.").font(.subheadline).foregroundStyle(Theme.dim)
                    LessonButton(title: "Next lesson", scope: name)
                }
                Card { ForEach(course.topics, id: \.self) { TopicRow(topic: $0) } }
            }
        }
    }
}

private struct TopicPage: View {
    @EnvironmentObject private var model: Model
    @Environment(\.dismiss) private var dismiss
    @State private var deleting = false
    @ObservedObject private var store = Store.shared
    let topic: String
    var body: some View {
        let learn = model.learn, done = store.plan.notebook(learn).filter { $0.topic == topic }
        Page(title: topic) {
            Card {
                Text(learn.isMastered(topic) ? "Mastered" : learn.level(topic).label).font(.title2.weight(.semibold)).tracking(-0.4)
                LevelBar(steps: learn.steps(topic))
                Text("\(LearnLevel.passes) correct lessons finish each level.").font(.subheadline).foregroundStyle(Theme.dim)
                LessonButton(title: learn.isMastered(topic) ? "Keep learning" : "Next lesson", scope: topic)
                if store.plan.isPro, learn.steps(topic) == 0 {
                    Menu("I already know the basics") {
                        ForEach(LearnLevel.allCases.dropFirst(), id: \.self) { level in
                            Button("Start at \(level.label)") { model.learning { $0.start(topic, at: level) } }
                        }
                    }
                    .frame(minHeight: 44)
                }
            }
            if let own = model.notes.named(topic) {
                Card("Your notes") {
                    Text("\(own.covered) of \(own.parts.count) parts covered").monospacedDigit()
                    Bar(value: Double(own.covered) / Double(own.parts.count))
                    NavigationLink(value: LearnRoute.notes(topic)) {
                        HStack { Text("Read your notes").fontWeight(.medium); Spacer(); Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.dim).accessibilityHidden(true) }
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(Press())
                    Button("Delete these notes", role: .destructive) { deleting = true }.foregroundStyle(Theme.danger).frame(minHeight: 44)
                }
                .confirmationDialog("Delete \(topic)?", isPresented: $deleting, titleVisibility: .visible) {
                    Button("Delete notes", role: .destructive) { model.changeNotes { $0.delete(own.id) }; dismiss() }
                } message: { Text("Finished lessons stay in your notebook. A lock that uses these notes teaches the topic from its name instead.") }
            }
            if !done.isEmpty { Card("What you've learned") { ForEach(done) { EntryRow(entry: $0) } } }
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
                    if entry.starred { Image(systemName: "star.fill").font(.footnote).foregroundStyle(Theme.signal).accessibilityLabel("Starred") }
                }
                Text(entry.takeaway).font(.subheadline).lineLimit(2)
                Text("\(entry.topic), \(entry.date.formatted(date: .abbreviated, time: .omitted))").font(.footnote).foregroundStyle(Theme.dim)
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
    @ObservedObject private var store = Store.shared

    private var shown: [LearnEntry] {
        store.plan.notebook(model.learn).filter { e in
            (!starredOnly || e.starred) && (category == nil || e.course?.category == category)
                && (search.isEmpty || [e.title, e.takeaway, e.topic, e.lesson, e.answer].contains { $0.localizedCaseInsensitiveContains(search) })
        }
    }

    var body: some View {
        let entries = shown
        List {
            if entries.isEmpty {
                Text(model.learn.entries.isEmpty ? "Every lesson you finish is saved here." : "Nothing matches.").foregroundStyle(Theme.dim)
            }
            ForEach(entries) { EntryRow(entry: $0) }
                .listRowBackground(Theme.ink).listRowSeparatorTint(Theme.line)
            if !store.plan.isPro, model.learn.entries.count > Plan.freeNotebook {
                ProCard(title: "Keep every lesson", text: "You've finished \(model.learn.entries.count). Pro shows them all and brings them back for review.", feature: .notebook)
                    .listRowBackground(Theme.ink).listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain).scrollContentBackground(.hidden).background(Theme.ink)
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
                    Text(e.takeaway).font(.title3.weight(.medium)).lineSpacing(3)
                    Text("\(e.topic), \(e.level.label), \(e.date.formatted(date: .abbreviated, time: .omitted))").font(.footnote).foregroundStyle(Theme.dim)
                }
                if !e.lesson.isEmpty { Card("Lesson") { Text(e.lesson).lineSpacing(4) } }
                if !e.answer.isEmpty {
                    Card("Your answer") { Text(e.question).fontWeight(.semibold); Text(e.answer).lineSpacing(4) }
                }
                Card {
                    if e.canReview {
                        let ready = e.dueAt <= Date()
                        Text(ready ? "Ready to review now" : "Next review \(e.dueAt.formatted(.relative(presentation: .named)))").font(.subheadline).foregroundStyle(Theme.dim)
                    }
                    Button("Remove from notebook", role: .destructive) { confirming = true }.foregroundStyle(Theme.danger).frame(minHeight: 44)
                }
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
            Card("Your learning") {
                row("Lessons finished", learn.entries.count)
                row("Reviews passed", learn.reviewDates.count)
                row("Topics mastered", Set(learn.entries.map(\.topic)).filter(learn.isMastered).count)
                row("Courses completed", learn.courses.filter(learn.isComplete).count)
                let tries = learn.entries.count + learn.reviewDates.count + learn.missed
                if tries > 0 { row("Answers right", "\((tries - learn.missed) * 100 / tries)%") }
                Count(title: "Daily goal: \(learn.dailyGoal) lesson\(learn.dailyGoal == 1 ? "" : "s")", value: Binding(
                    get: { model.learn.dailyGoal }, set: { goal in model.learning { $0.dailyGoal = goal } }), range: 1...20)
            }
            Card("Ranks") {
                ForEach(LearnRank.all, id: \.name) { rank in
                    HStack {
                        Text(rank.name).fontWeight(rank == learn.rank ? .semibold : .regular)
                        if rank == learn.rank { Text("You're here").font(.footnote).foregroundStyle(Theme.signal) }
                        Spacer()
                        Text("\(rank.points)").monospacedDigit()
                    }
                    .foregroundStyle(learn.points >= rank.points ? Theme.text : Theme.dim)
                    .accessibilityElement(children: .combine)
                }
            }
            Card("Badges") {
                ForEach(Achievement.allCases.sorted { (learn.earned[$0] != nil ? 0 : 1) < (learn.earned[$1] != nil ? 0 : 1) }, id: \.self) { a in
                    let date = learn.earned[a]
                    HStack(spacing: 14) {
                        Image(systemName: a.icon).font(.title3).frame(width: 46, height: 46)
                            .foregroundStyle(date != nil ? Theme.onAccent : Theme.dim)
                            .background(date != nil ? Theme.accent : Color.clear, in: Theme.shape)
                            .overlay { if date == nil { Theme.shape.strokeBorder(Theme.line) } }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(a.title).fontWeight(.semibold)
                            Text(a.detail).font(.subheadline).foregroundStyle(Theme.dim)
                            if date == nil, a.target > 1 {
                                let made = learn.progress(a, now: now, calendar: .current)
                                HStack(spacing: 10) {
                                    Bar(value: Double(made) / Double(a.target))
                                    Text("\(made) of \(a.target)").font(.footnote).monospacedDigit().foregroundStyle(Theme.dim)
                                }
                            }
                        }
                        Spacer(minLength: 0)
                        if let date { Text(date.formatted(.dateTime.month(.abbreviated).day())).font(.footnote).foregroundStyle(Theme.dim) }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
    private func row(_ title: String, _ value: Int) -> some View { row(title, "\(value)") }
    private func row(_ title: String, _ value: String) -> some View { SpecRow(title: title, value: value) }
}

// MARK: Choosing what a lock teaches

struct ScopePicker: View {
    @EnvironmentObject private var model: Model
    @Environment(\.dismiss) private var dismiss
    @Binding var scope: String
    @ObservedObject private var store = Store.shared
    @State private var wanted: ProFeature?
    var heading = "Learn about"
    @State private var search = ""

    var body: some View {
        let typed = String(search.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        List {
            if typed.isEmpty {
                Section {
                    choice(Catalog.anything, "Anything, at random")
                    choice(Catalog.current, "Your current course")
                    choice(Catalog.reviews, "Your reviews, then new lessons")
                }
                if !model.notes.all.isEmpty {
                    Section("Your notes") { ForEach(model.notes.all) { choice($0.name, $0.name) } }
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
                ForEach(model.notes.all.filter { $0.name.localizedCaseInsensitiveContains(typed) }) { choice($0.name, "\($0.name), your notes") }
                if model.notes.named(typed) == nil { choice(typed, "“\(typed)”") }
                ForEach(Catalog.search(typed).prefix(30), id: \.topic) { choice($0.topic, $0.topic) }
            }
        }
        .listStyle(.plain).scrollContentBackground(.hidden).background(Theme.ink)
        .proSheet($wanted)
        .navigationTitle(heading).navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search or type any topic")
    }

    private func choice(_ value: String, _ title: String) -> some View {
        let allowed = scope == value || store.plan.allows(topic: value, ownNotes: model.notes.all.map(\.name))
        return Button { if allowed { scope = value; dismiss() } else { wanted = .topics } } label: {
            HStack {
                Text(title).foregroundStyle(allowed ? Theme.text : Theme.dim)
                Spacer()
                if scope == value { Image(systemName: "checkmark").fontWeight(.semibold) }
                else if !allowed { Image(systemName: "lock.fill").font(.footnote).foregroundStyle(Theme.dim).accessibilityLabel("Needs Pro") }
            }
        }
        .listRowBackground(Theme.ink).listRowSeparatorTint(Theme.line)
    }
}
