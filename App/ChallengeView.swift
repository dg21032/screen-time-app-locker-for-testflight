import LockCore
import SwiftUI

/// Replaces the whole app until the challenge is finished or cancelled.
struct ChallengeView: View {
    @EnvironmentObject private var model: Model
    let wait: ActiveWait
    @State private var minutes: Int
    @State private var intention = ""
    @State private var swapped = false

    init(wait: ActiveWait) {
        self.wait = wait
        _minutes = State(initialValue: min(5, wait.maxMinutes))
    }

    private var choices: [Int] {
        Array(Set([1, 5, 10, 15, 30, 60].filter { $0 < wait.maxMinutes } + [wait.maxMinutes])).sorted()
    }
    private var title: String {
        if wait.practice { return "Practice" }
        return wait.purpose == .open ? "Opening \(wait.name)" : "Changing \(wait.name)"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Button { model.cancelWait() } label: {
                    Image(systemName: "xmark").fontWeight(.semibold).frame(width: 46, height: 46).field()
                }
                .buttonStyle(Press())
                .accessibilityLabel(wait.practice ? "Stop practising" : "Never mind")
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).fontWeight(.semibold).lineLimit(2).minimumScaleFactor(0.8)
                    if wait.stages.count > 1 {
                        Text("Step \(wait.index + 1) of \(wait.stages.count)").font(.footnote).foregroundStyle(Theme.dim)
                    }
                }
                Spacer(minLength: 0)
                if wait.purpose == .open, !wait.practice {
                    Menu {
                        Picker("Open for", selection: $minutes) {
                            ForEach(choices, id: \.self) { Text(shortTime($0 * 60)).tag($0) }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Text("For \(shortTime(minutes * 60))").lineLimit(1).fixedSize()
                            Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold)).accessibilityHidden(true)
                        }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                        .padding(.horizontal, 14).frame(minHeight: 46).field()
                    }
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .padding(.horizontal, 16).padding(.vertical, 10)
            Line()

            stage.id("\(wait.index)\(swapped)").frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(Theme.text)
        .tint(Theme.signal)
        .background(Theme.ink.ignoresSafeArea())
        .onChange(of: wait.index) { swapped = false }
    }

    @ViewBuilder private var stage: some View {
        switch swapped ? .fallback : wait.stages[wait.index] {
        case .timer(let seconds):
            TimerStage(startedAt: wait.startedAt, seconds: seconds, intention: $intention, asksWhy: wait.purpose == .open, done: finish)
        case .math(let level, let count): MathStage(level: level, count: count, done: finish)
        case .learn(let topic, let count): LearnStage(scope: topic, count: count, practice: wait.practice, swap: swap, done: finish)
        case .ads(let count): AdStage(goal: count, swap: swap, done: finish)
        case .move(.steps, let count): StepsStage(goal: count, swap: swap, done: finish)
        case .move(let kind, let count): RepsStage(kind: kind, goal: count, swap: swap, done: finish)
        }
    }

    private func swap() { swapped = true }

    private func finish() {
        let (index, id, minutes, intention) = (wait.index, wait.id, minutes, intention)
        // Its own task, because finishing removes this view.
        Task { await model.finishStage(index, of: id, minutes: minutes, intention: intention) }
    }
}

func secondsLeft(_ until: Date) -> Int { max(0, Int(until.timeIntervalSinceNow.rounded(.up))) }

/// Reports the seconds left, ending with 0. Throws if the screen goes away first.
@MainActor func countDown(_ until: Date, _ tick: (Int) -> Void) async throws {
    while secondsLeft(until) > 0 {
        tick(secondsLeft(until))
        try await Task.sleep(for: .milliseconds(250))
    }
    tick(0)
}

/// Moves a challenge forward.
struct NextButton: View {
    let title: String
    let action: () -> Void
    var body: some View { BigButton(title: title, action: action) }
}

struct ProgressDots: View {
    let done: Int, total: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Pips(filled: done, total: total, color: Theme.signal)
            Text("\(done) of \(total) correct").font(.subheadline).monospacedDigit().foregroundStyle(Theme.dim).accessibilityIdentifier("score")
        }
        .animation(.easeOut(duration: 0.3), value: done)
    }
}

/// Shown when a challenge can't run. Hard math is never easier, so it's safe to offer.
struct SwapOffer: View {
    let reason: String
    let swap: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(reason).font(.title3.weight(.medium)).lineSpacing(3)
            NextButton(title: "Do 10 hard math problems instead", action: swap)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Timer

private struct TimerStage: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let startedAt: Date
    let seconds: Int
    @Binding var intention: String
    let asksWhy: Bool
    let done: () -> Void
    private var readyAt: Date { startedAt + TimeInterval(seconds) }
    @State private var room = Room()

    @State private var finished = false
    @State private var inhaling = false

    var body: some View {
        ScrollView {
            Spread(spacing: 22, balances: false) {
                TimelineView(.periodic(from: startedAt, by: 1)) { breath(now: $0.date) }
                    .frame(maxWidth: .infinity)
                    // Bent like a laptop, the lock gets the top half and the rest sits below the fold.
                    .frame(minHeight: room.tableTop.map { max(0, $0 - 28) })
                VStack(spacing: 22) {
                    if finished { NextButton(title: "Continue", action: done) }
                    QuoteCard()
                }
                .startsRightSide()
                if asksWhy {
                    TextField("", text: $intention, prompt: Text("What for? (optional)").foregroundStyle(Theme.dim))
                        .padding(.horizontal, 14).frame(minHeight: 54).field()
                }
                Text(finished ? "Take your time. Leaving Holdfast still cancels it." : "Stay on this screen. If you leave, the timer cancels.")
                    .font(.footnote).foregroundStyle(Theme.dim).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 16).padding(.vertical, 28)
        }
        .measures($room)
        .scrollDismissesKeyboard(.interactively)
        .task {
            while Date() < readyAt {
                do { try await Task.sleep(for: .seconds(max(0.05, readyAt.timeIntervalSinceNow))) } catch { return }
            }
            withAnimation { finished = true }
        }
        .sensoryFeedback(.success, trigger: finished)
    }

    private func breath(now: Date) -> some View {
        let elapsed = max(0, now.timeIntervalSince(startedAt)), share = min(1, elapsed / Double(max(1, seconds)))
        return VStack(spacing: 22) {
            // The bolt draws back as you breathe in and settles as you breathe out. It only opens all the way at the end.
            BoltMark(slid: finished ? 1 : reduceMotion ? share * 0.8 : inhaling ? 0.62 : 0, posts: finished ? Theme.mint : Theme.accent, bar: Theme.signal)
                .animation(finished ? .snappy(duration: 0.5) : reduceMotion ? nil : .easeInOut(duration: Self.breathSeconds), value: finished ? 2 : inhaling ? 1 : 0)
                .frame(width: 210, height: 210)
            VStack(spacing: 4) {
                if finished {
                    Text("Done").font(.system(size: 34, weight: .medium)).tracking(-0.8).foregroundStyle(Theme.signal)
                } else {
                    Text(inhaling ? "Breathe in" : "Breathe out").font(.title2.weight(.medium))
                        .id(inhaling).transition(.opacity)
                        .animation(.easeInOut(duration: 0.8), value: inhaling)
                    Text(countdown(to: readyAt, now: now)).font(.title3).monospacedDigit().foregroundStyle(Theme.dim)
                }
            }
            .frame(minHeight: 62)
            Bar(value: finished ? 1 : share, color: finished ? Theme.signal : Theme.mint).animation(.linear(duration: 1), value: elapsed)
        }
        .frame(maxWidth: 310)
        .task {
            // In for four seconds, out for four, until the time is up.
            while !Task.isCancelled, !finished {
                withAnimation(.easeInOut(duration: 0.8)) { inhaling.toggle() }
                try? await Task.sleep(for: .seconds(Self.breathSeconds))
            }
        }
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.5), trigger: inhaling)
    }
    private static let breathSeconds = 4.0
}

/// Real quotes, taking turns with new lines from the on-device AI when it's available.
private struct QuoteCard: View {
    @State private var quote = Quotes.real.randomElement()!

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(quote.text).font(.title3.weight(.medium)).tracking(-0.2).lineSpacing(3)
            Text(quote.credit).font(.footnote).foregroundStyle(Theme.dim)
        }
        .padding(.top, 20)
        .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
        .overlay(alignment: .top) { Line() }
        .id(quote).transition(.opacity)
        .accessibilityElement(children: .combine).accessibilityIdentifier("quote")
        .task {
            let tutor = Tutors.make()
            var upcoming = Quotes.real.shuffled().filter { $0 != quote }, figures = Quotes.figures.shuffled(), useAI = true
            while !Task.isCancelled {
                let began = Date()
                var next: Quote?
                if useAI, let tutor, let figure = figures.popLast() {
                    next = (try? await tutor.line(inSpiritOf: figure.name, theme: figure.theme)).flatMap { Quotes.aiLine($0, spiritOf: figure.name) }
                }
                useAI.toggle()
                if upcoming.isEmpty { upcoming = Quotes.real.shuffled() }
                if figures.isEmpty { figures = Quotes.figures.shuffled() }
                do { try await Task.sleep(for: .seconds(max(1, 14 - Date().timeIntervalSince(began)))) } catch { return }
                let shown = next ?? upcoming.removeLast()
                withAnimation(.easeInOut(duration: 0.8)) { quote = shown }
            }
        }
    }
}

// MARK: Math

private struct MathStage: View {
    @Environment(\.scenePhase) private var phase
    let done: () -> Void
    @State private var drill: MathDrill
    @State private var typed = ""
    @State private var pause = 0
    @State private var message = "Work it out and type the answer."
    @FocusState private var focused: Bool

    init(level: MathLevel, count: Int, done: @escaping () -> Void) {
        self.done = done
        _drill = State(initialValue: MathDrill(level: level, needed: count))
    }

    var body: some View {
        ScrollView {
            Spread(spacing: 20, balances: false) {
                ProgressDots(done: drill.solved, total: drill.needed)
                // Hidden while Siri or Control Center covers the app.
                Text(phase == .active ? drill.problem.text : " ")
                    .font(.system(size: drill.problem.text.count > 40 ? 24 : 40, weight: .medium)).tracking(-0.6)
                    .frame(maxWidth: .infinity, minHeight: 104, alignment: .leading)
                    .accessibilityIdentifier("problem")
                TextField("", text: $typed, prompt: Text("Answer").foregroundStyle(Theme.dim))
                    .keyboardType(.numberPad).focused($focused)
                    .font(.title2.weight(.medium)).monospacedDigit()
                    .padding(.horizontal, 14).frame(minHeight: 58).field()
                    .accessibilityIdentifier("number")
                    .startsRightSide()
                NextButton(title: pause > 0 ? "Next try in \(pause)" : "Check") { check() }
                    .disabled(pause > 0 || Int(typed) == nil)
                    .accessibilityIdentifier("check")
                Text(message).font(.subheadline).foregroundStyle(Theme.dim).frame(maxWidth: .infinity, alignment: .leading).accessibilityIdentifier("message")
            }
            .padding(.horizontal, 16).padding(.vertical, 20)
        }
        .sensoryFeedback(trigger: drill.solved) { $1 > $0 ? .success : .error }
        .task(id: drill.blockedUntil) {
            pause = 0
            if let until = drill.blockedUntil { try? await countDown(until) { pause = $0 } }
        }
        .onAppear { focused = true }
        .onChange(of: phase) { if phase != .active { drill.skip(); typed = "" } }
    }

    private func check() {
        guard let answer = Int(typed) else { return }
        switch drill.submit(answer, now: Date()) {
        case .right: message = "Correct."
        case .wrong(let right): message = "Not quite, it was \(right). That costs a point. Take your time with the next one."
        case .tooSoon: return
        }
        typed = ""
        if drill.isDone { done() }
    }
}

// MARK: Learning

private struct LearnStage: View {
    private enum Step: Equatable { case loading, lesson, question, judging, result(Verdict), failed }
    @EnvironmentObject private var model: Model
    @ObservedObject private var store = Store.shared
    @AppStorage("askedOn") private var askedOn = ""
    @AppStorage("askedCount") private var askedCount = 0
    @State private var wanted: ProFeature?
    let scope: String
    let count: Int
    let practice: Bool
    let swap: () -> Void
    let done: () -> Void

    @State private var tutor = Tutors.make()
    @State private var step = Step.loading
    @State private var lesson: Lesson?
    @State private var assignment = LearnState.Assignment(topic: "", level: .beginner)
    /// Set when recalling an earlier lesson instead of reading a new one.
    @State private var reviewing: UUID?
    @State private var reward: LearnState.Reward?
    @State private var round = 0
    @State private var correct = 0
    @State private var readingLeft = 0
    @State private var answer = ""
    @State private var hint: String?
    @State private var hintIsFromTutor = false
    @State private var usedSecondTry = false
    @State private var earlier: [String] = []
    @State private var titles: [String] = []
    /// Questions already asked about this lesson.
    @State private var asked: [String] = []
    @State private var asking = ""
    @State private var replies: [String] = []
    @State private var thinking = false
    /// Something else to learn, picked during the challenge.
    @State private var chosen: String?
    @State private var choosing = false
    /// Which part of someone's own notes this lesson is from.
    @State private var part: Int?

    var body: some View {
        if tutor == nil {
            SwapOffer(reason: Tutors.problem ?? "Lessons aren't available right now.", swap: swap)
        } else {
            ScrollView {
                Spread(spacing: 14, balances: false) {
                    ProgressDots(done: correct, total: count)
                    if step != .judging { topicBar }
                    content
                }
                .padding(.horizontal, 16).padding(.vertical, 20)
            }
            .scrollDismissesKeyboard(.interactively)
            .proSheet($wanted)
            .task(id: round) { await load() }
            .sheet(isPresented: $choosing) {
                NavigationStack {
                    ScopePicker(scope: Binding(get: { chosen ?? scope }, set: { chosen = $0; round += 1 }), heading: "Pick a lesson")
                        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { choosing = false } } }
                }
            }
            // A screenshot of the lesson would make the question pointless.
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.userDidTakeScreenshotNotification)) { _ in
                if step == .lesson || step == .question { round += 1 }
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .loading: busy(asked.isEmpty ? "Preparing a lesson about \(assignment.topic)" : "Thinking of another question about \(assignment.topic)")
        case .judging: busy("Checking your answer")
        case .failed:
            SwapOffer(reason: "The on-device AI couldn't do that. It may not teach some topics.", swap: swap)
            Button("Try another lesson") { round += 1 }.foregroundStyle(Theme.text).fontWeight(.medium).padding(.horizontal, 16).frame(minHeight: 44)
        case .lesson: if let lesson { reading(lesson) }
        case .question: if let lesson { answering(lesson) }
        case .result(let verdict):
            Label(verdict.correct ? "Correct" : "Not quite", systemImage: verdict.correct ? "checkmark" : "arrow.counterclockwise")
                .font(.title.weight(.semibold)).foregroundStyle(verdict.correct ? Theme.signal : Theme.text)
            Text(verdict.outcome == .partly ? lesson?.takeaway ?? verdict.feedback : verdict.feedback).font(.title3).lineSpacing(3)
            if !verdict.correct, reviewing != nil, let lesson {
                Text("Here's the lesson again. It will come back tomorrow.").font(.subheadline).opacity(0.85)
                Text(lesson.text).lineSpacing(4)
            }
            if let reward {
                if store.plan.isPro { rewards(reward) } else if !reward.achievements.isEmpty { Text("You earned a badge. Holdfast Pro shows it.").foregroundStyle(Theme.dim) }
            }
            NextButton(title: verdict.correct ? (correct >= count ? "Finish" : "Next lesson") : "Try a new lesson") {
                if correct >= count { done() } else { round += 1 }
            }
            if practice, correct >= count {
                BigButton(title: "Keep learning", prominent: false) { round += 1 }
            }
        }
    }

    /// What this lesson is about. Tap it to learn something else right away.
    private var topicBar: some View {
        let pick = Button { choosing = true } label: {
            HStack(spacing: 8) {
                Text(assignment.topic.isEmpty ? "Pick a lesson" : assignment.topic).fontWeight(.semibold).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(Theme.mint).accessibilityHidden(true)
            }
            .padding(.horizontal, 12).frame(minHeight: 44).field()
        }
        .buttonStyle(Press()).accessibilityIdentifier("pick lesson").accessibilityHint("Picks another lesson")
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { pick; Spacer(minLength: 0); if step == .question, let lesson { changeButton(lesson) } }
            VStack(alignment: .leading, spacing: 10) { pick; if step == .question, let lesson { changeButton(lesson) } }
        }
        .font(.subheadline)
    }

    @ViewBuilder private func rewards(_ reward: LearnState.Reward) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("\(reward.points) points", systemImage: "plus")
            if let level = reward.finishedLevel { Label("\(level.label) finished in \(assignment.topic)", systemImage: "arrow.up") }
            ForEach(reward.achievements, id: \.self) { Label("New badge: \($0.title)", systemImage: $0.icon) }
        }
        .fontWeight(.medium)
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).field()
    }

    private func busy(_ text: String) -> some View {
        VStack(spacing: 14) { ProgressView().controlSize(.large); Text(text) }
            .frame(maxWidth: .infinity, minHeight: 220)
    }

    @ViewBuilder private func reading(_ lesson: Lesson) -> some View {
        Text(part == nil ? assignment.level.label : "From your notes").font(.subheadline).foregroundStyle(Theme.dim)
        Text(lesson.title).font(.title.weight(.semibold)).tracking(-0.6)
        Text(lesson.text).font(.title3).lineSpacing(5)
        ForEach(Array(replies.enumerated()), id: \.offset) { _, reply in
            Text(reply).padding(14).frame(maxWidth: .infinity, alignment: .leading).field()
        }
        HStack {
            TextField("", text: $asking, prompt: Text("Ask about this").foregroundStyle(Theme.dim))
                .submitLabel(.send).onSubmit(ask)
            if thinking { ProgressView() } else {
                Button("Ask", action: ask).fontWeight(.semibold).foregroundStyle(asking.isEmpty ? Theme.dim : Theme.text).disabled(asking.isEmpty)
            }
        }
        .padding(.horizontal, 14).frame(minHeight: 54).field()
        .startsRightSide()
        NextButton(title: readingLeft > 0 ? "Read it first (\(readingLeft))" : "Hide the lesson and answer") { step = .question }
            .disabled(readingLeft > 0).accessibilityIdentifier("ready")
        Text("You'll get a question about this from memory.").font(.footnote).opacity(0.8)
        Button("This seems wrong. Give me another lesson") { round += 1 }.font(.subheadline).foregroundStyle(Theme.text).frame(minHeight: 44)
    }

    @ViewBuilder private func answering(_ lesson: Lesson) -> some View {
        Text(lesson.question).font(.title2.weight(.semibold)).tracking(-0.4)
        // One slot above the box, so a message never moves the button under the keyboard.
        if let hint {
            Text(hint).foregroundStyle(Theme.signal).accessibilityIdentifier("hint")
        } else {
            Text(reviewing == nil ? "Use your own words. Any correct answer counts." : "From an earlier lesson. Any correct answer counts.").font(.footnote).opacity(0.8)
        }
        TypedTextView(text: $answer)
            .frame(height: 88).padding(8)
            .field()
            // A rejection is about the old text. A tutor's hint is still useful while typing.
            .onChange(of: answer) { if !hintIsFromTutor { hint = nil } }
            .startsRightSide()
        let left = AnswerCheck.wordsLeft(answer)
        NextButton(title: left > 0 ? "\(left) more word\(left == 1 ? "" : "s")" : "Check my answer") { Task { await judge(lesson) } }
            .disabled(left > 0).accessibilityIdentifier("submit")
    }

    private func changeButton(_ lesson: Lesson) -> some View {
        Button { Task { await changeQuestion(lesson) } } label: {
            Text("Change question").fontWeight(.semibold).fixedSize().padding(.horizontal, 12).frame(minHeight: 44).field()
        }
        .buttonStyle(Press()).accessibilityIdentifier("different")
    }

    /// Stays on the same topic, so there's nothing new to read.
    private func changeQuestion(_ old: Lesson) async {
        guard step == .question else { return }
        let current = round // they may pick another lesson meanwhile
        step = .loading
        asked.append(old.question)
        do {
            guard let next = try await tutor?.newQuestion(assignment, lesson: old, avoiding: asked), round == current else { return }
            lesson = next
            (answer, hint, hintIsFromTutor, usedSecondTry) = ("", nil, false, false)
        } catch {
            guard round == current else { return }
            hintIsFromTutor = false
            hint = "Couldn't come up with another question. Try again, or answer this one."
        }
        step = .question
    }

    private func load() async {
        (step, answer, hint, replies, asking, reviewing, reward) = (.loading, "", nil, [], "", nil, nil)
        usedSecondTry = false
        asked = []
        part = nil
        // A lock starts with one review if any is due, and the reviews scope goes through all of them.
        var scope = chosen ?? self.scope
        if scope == Catalog.reviews || (!practice && round == 0 && chosen == nil), store.plan.isPro, let old = model.learn.due(now: Date(), in: scope).first {
            assignment = .init(topic: old.topic, level: old.level)
            lesson = Lesson(title: old.title, text: old.lesson, question: old.question, takeaway: old.takeaway, keyPoints: old.keyPoints)
            reviewing = old.id
            step = .question
            return
        }
        if scope == Catalog.current { scope = model.learn.current(model.notes) }
        assignment = store.plan.next(in: scope, model.learn)
        do {
            let avoid = titles + model.learn.taught(assignment.topic)
            let made: Lesson?
            var fromPart: Int?
            if let own = model.notes.named(assignment.topic) {
                made = try await tutor?.review(own.parts[own.next], assignment, avoiding: avoid)
                fromPart = own.next
            } else {
                made = try await tutor?.lesson(assignment, avoiding: avoid)
            }
            // They may have picked something else while this one was being written.
            guard let next = made, !Task.isCancelled else { return }
            (lesson, part) = (next, fromPart)
            titles.insert(next.title, at: 0)
            let until = Date() + max(10, Double(AnswerCheck.words(next.text).count) / 5)
            readingLeft = secondsLeft(until)
            step = .lesson
            // Counted here, not by a TimelineView: one that stalls would lock the lesson for good.
            try await countDown(until) { readingLeft = $0 }
        } catch { if !Task.isCancelled { step = .failed } }
    }

    private func ask() {
        guard let lesson, !asking.isEmpty, !thinking else { return }
        let today = Date().formatted(.iso8601.year().month().day())
        let asked = askedOn == today ? askedCount : 0
        guard store.plan.canAsk(asked: asked) else { return wanted = .asking }
        (askedOn, askedCount) = (today, asked + 1)
        let request = asking
        (asking, thinking) = ("", true)
        Task {
            let reply = (try? await tutor?.explain(request, lesson: lesson)) ?? "I can't answer that one."
            if self.lesson == lesson { replies.append(reply) }
            thinking = false
        }
    }

    private func judge(_ lesson: Lesson) async {
        guard step == .question else { return }
        if let problem = AnswerCheck.problem(with: answer, lesson: ([lesson.text, lesson.takeaway] + replies).joined(separator: "\n"),
                                             question: lesson.question, earlier: earlier) {
            hintIsFromTutor = false
            hint = switch problem {
            case .tooShort: "Say a bit more. Use at least \(AnswerCheck.minimumWords) words."
            case .repetitive: "That repeats itself. Explain the idea in a full sentence."
            case .copied: "That's too close to the lesson. Use your own words."
            case .repeated: "You've already used that answer. Answer this question."
            }
            return
        }
        let given = answer
        step = .judging
        do {
            guard let verdict = try await tutor?.judge(given, lesson: lesson) else { return }
            if verdict.outcome == .partly, !usedSecondTry {
                usedSecondTry = true
                hintIsFromTutor = true
                hint = "Almost. \(verdict.feedback)"
                step = .question
                return
            }
            earlier.append(given)
            if verdict.correct {
                correct += 1
            }
            let now = Date()
            if let id = reviewing {
                reward = model.learning { $0.review(id, remembered: verdict.correct, now: now, calendar: .current) } ?? nil
            } else if verdict.correct {
                let entry = LearnEntry(date: now, topic: assignment.topic, level: assignment.level, title: lesson.title, lesson: lesson.text,
                                       question: lesson.question, takeaway: lesson.takeaway, answer: given, keyPoints: lesson.keyPoints)
                reward = model.learning { $0.record(entry, now: now, calendar: .current) }
                if let part { model.changeNotes { $0.pass(assignment.topic, part: part) } }
            } else {
                model.learning { $0.recordMiss() }
            }
            step = .result(verdict)
        } catch {
            hintIsFromTutor = false
            hint = "That couldn't be checked. Try wording it differently."
            step = .question
        }
    }
}

// MARK: Movement

private struct StepsStage: View {
    @StateObject private var watcher = StepWatcher()
    let goal: Int
    let swap: () -> Void
    let done: () -> Void

    var body: some View {
        Group {
            if watcher.unavailable {
                SwapOffer(reason: "Holdfast can't count your steps. Allow Motion & Fitness for Holdfast in Settings.", swap: swap)
            } else {
                VStack(alignment: .leading, spacing: 20) {
                    Spacer()
                    BigCount(count: watcher.steps, goal: goal, unit: "steps")
                    Text("Walk with your phone in your hand and this screen open. The count can lag a few seconds.")
                        .font(.subheadline).foregroundStyle(Theme.dim)
                    Button("I can't walk right now. Do 10 hard math problems", action: swap).font(.subheadline).foregroundStyle(Theme.text).frame(minHeight: 44)
                }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onAppear { watcher.start() }
        .onDisappear { watcher.stop() }
        .onChange(of: watcher.steps) { old, new in if old < goal, new >= goal { done() } }
    }
}

private struct RepsStage: View {
    @StateObject private var camera: RepCamera
    let kind: MoveKind
    let goal: Int
    let swap: () -> Void
    let done: () -> Void
    @State private var room = Room()

    init(kind: MoveKind, goal: Int, swap: @escaping () -> Void, done: @escaping () -> Void) {
        (self.kind, self.goal, self.swap, self.done) = (kind, goal, swap, done)
        _camera = StateObject(wrappedValue: RepCamera(kind: kind))
    }

    var body: some View {
        Group {
            if camera.unavailable {
                SwapOffer(reason: "Holdfast counts these with the front camera. Allow Camera for Holdfast in Settings.", swap: swap)
            } else {
                let layout = room.isWide ? AnyLayout(HStackLayout(alignment: .bottom, spacing: 36)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
                layout {
                    CameraPreview(camera: camera)
                        .overlay(alignment: .top) {
                            Text(camera.seesBody ? "I can see you" : "Step back until your whole body shows")
                                .font(.subheadline.weight(.medium)).foregroundStyle(camera.seesBody ? Theme.signal : Theme.text)
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(Theme.ink.opacity(0.85), in: Theme.shape).padding(10)
                        }
                        .clipShape(Theme.shape).overlay { Theme.shape.strokeBorder(camera.seesBody ? Theme.signal : Theme.line) }
                        .frame(width: room.isWide ? room.middle - 34 : nil) // 16 of margin and half the gap
                        .frame(height: room.isWide ? nil : room.tableTop.map { max(0, $0 - 16) })
                    VStack(alignment: .leading, spacing: 14) {
                        BigCount(count: camera.count, goal: goal, unit: kind == .squats ? "squats" : "push-ups")
                        Text(kind == .squats ? "Prop your phone up and face it. Go down until your thighs are level."
                                             : "Prop your phone up so it sees you from the side. Bend your elbows all the way.")
                            .font(.subheadline).foregroundStyle(Theme.dim)
                        Button("I can't do this now. Do 10 hard math problems", action: swap).font(.subheadline).foregroundStyle(Theme.text).frame(minHeight: 44)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }.padding(.horizontal, 16).padding(.top, 16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .measures($room)
        .task { await camera.start() }
        .onDisappear { camera.stop() }
        .onChange(of: camera.count) { old, new in if old < goal, new >= goal { done() } }
    }
}

private struct BigCount: View {
    let count: Int, goal: Int, unit: String
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(min(count, goal))").font(.system(size: 80, weight: .medium)).tracking(-3).monospacedDigit().contentTransition(.numericText())
                Text("of \(goal) \(unit)").font(.title3).foregroundStyle(Theme.dim)
            }
            Pips(filled: min(count, goal), total: goal, color: Theme.signal)
        }
        .animation(.easeOut(duration: 0.25), value: count)
        .sensoryFeedback(.increase, trigger: count)
        .accessibilityElement(children: .combine)
    }
}

/// The bolt sliding back, for the moment between finishing and the app coming up.
struct OpeningView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let name: String
    @State private var open = false

    var body: some View {
        VStack(spacing: 26) {
            BoltMark(slid: open ? 1 : 0, posts: Theme.accent, bar: Theme.signal).frame(width: 170, height: 170)
            Text("Opening \(name)").font(.title2.weight(.semibold)).multilineTextAlignment(.center)
        }
        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Theme.text).background(Theme.ink.ignoresSafeArea())
        .onAppear { if reduceMotion { open = true } else { withAnimation(.snappy(duration: 0.35)) { open = true } } }
        .sensoryFeedback(.impact(weight: .heavy), trigger: open)
        .accessibilityElement(children: .combine)
    }
}
