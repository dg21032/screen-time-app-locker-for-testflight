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
                    Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44)
                        .background(Theme.paper.opacity(0.14), in: Circle())
                }
                .accessibilityLabel(wait.practice ? "Stop practising" : "Never mind")
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    if wait.stages.count > 1 {
                        Text("Step \(wait.index + 1) of \(wait.stages.count)").font(.subheadline).opacity(0.8)
                    }
                }
                Spacer()
                if wait.purpose == .open, !wait.practice {
                    Menu {
                        Picker("Open for", selection: $minutes) {
                            ForEach(choices, id: \.self) { Text(shortTime($0 * 60)).tag($0) }
                        }
                    } label: {
                        Label("For \(shortTime(minutes * 60))", systemImage: "chevron.up.chevron.down")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).frame(minHeight: 44)
                            .background(Theme.paper.opacity(0.14), in: Capsule())
                    }
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 10)

            stage.id("\(wait.index)\(swapped)").frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .foregroundStyle(Theme.paper)
        .tint(Theme.amber)
        .background(Theme.deep.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .onChange(of: wait.index) { swapped = false }
    }

    @ViewBuilder private var stage: some View {
        switch swapped ? .fallback : wait.stages[wait.index] {
        case .timer(let seconds):
            TimerStage(startedAt: wait.startedAt, seconds: seconds, intention: $intention, asksWhy: wait.purpose == .open, done: finish)
        case .math(let level, let count): MathStage(level: level, count: count, done: finish)
        case .learn(let topic, let count): LearnStage(scope: topic, count: count, practice: wait.practice, swap: swap, done: finish)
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

/// The amber button that moves a challenge forward.
struct NextButton: View {
    let title: String
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            Text(title).font(.headline).monospacedDigit()
                .frame(maxWidth: .infinity, minHeight: 52)
                .foregroundStyle(Theme.deep)
                .background(Theme.amber.opacity(enabled ? 1 : 0.45), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }
}

struct ProgressDots: View {
    let done: Int, total: Int
    var body: some View {
        VStack(spacing: 8) {
            ProgressView(value: Double(min(done, total)), total: Double(total)).tint(Theme.amber)
            Text("\(done) of \(total) correct").font(.subheadline.monospacedDigit()).opacity(0.85).accessibilityIdentifier("score")
        }
    }
}

/// Shown when a challenge can't run. Hard math is never easier, so it's safe to offer.
struct SwapOffer: View {
    let reason: String
    let swap: () -> Void
    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "exclamationmark.triangle").font(.largeTitle)
            Text(reason).multilineTextAlignment(.center)
            NextButton(title: "Do 10 hard math problems instead", action: swap)
        }
        .padding(24)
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

    @State private var finished = false

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                TimelineView(.periodic(from: startedAt, by: 1)) { circle(now: $0.date) }
                if finished { NextButton(title: "Continue", action: done) }
                QuoteCard()
                if asksWhy {
                    TextField("", text: $intention, prompt: Text("What for? (optional)").foregroundStyle(Theme.paper.opacity(0.6)))
                        .padding(14)
                        .background(Theme.paper.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                Text(finished ? "Take your time. Leaving Holdfast still cancels it." : "Stay on this screen. If you leave, the timer cancels.")
                    .font(.footnote).opacity(0.8).multilineTextAlignment(.center)
            }
            .padding(24)
        }
        .scrollDismissesKeyboard(.interactively)
        .task {
            while Date() < readyAt {
                do { try await Task.sleep(for: .seconds(max(0.05, readyAt.timeIntervalSinceNow))) } catch { return }
            }
            withAnimation { finished = true }
        }
        .sensoryFeedback(.success, trigger: finished)
    }

    private func circle(now: Date) -> some View {
        let elapsed = max(0, now.timeIntervalSince(startedAt))
        let inhaling = Int(elapsed) / 4 % 2 == 0
        return ZStack {
            Circle().fill(Theme.paper.opacity(0.1))
                .scaleEffect(reduceMotion || inhaling ? 0.92 : 0.6)
                .animation(reduceMotion ? nil : .easeInOut(duration: 4), value: inhaling)
            Circle().stroke(Theme.paper.opacity(0.15), lineWidth: 10)
            Circle().trim(from: 0, to: min(1, elapsed / Double(max(1, seconds))))
                .stroke(Theme.amber, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 1), value: elapsed)
            VStack(spacing: 4) {
                if finished {
                    Image(systemName: "checkmark").font(.system(size: 60, weight: .bold)).foregroundStyle(Theme.amber)
                    Text("Done").font(.title3.bold())
                } else {
                    Text(countdown(to: readyAt, now: now)).font(.system(size: 56, weight: .bold, design: .rounded).monospacedDigit())
                    Text(inhaling ? "Breathe in" : "Breathe out").opacity(0.8)
                }
            }
        }
        .frame(width: 250, height: 250)
        .padding(6)
    }
}

/// Real quotes, taking turns with new lines from the on-device AI when it's available.
private struct QuoteCard: View {
    @State private var quote = Quotes.real.randomElement()!

    var body: some View {
        VStack(spacing: 10) {
            Text(quote.text).font(.system(.title3, design: .serif).weight(.semibold)).lineSpacing(3)
            Text(quote.credit).font(.footnote).opacity(0.8)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, minHeight: 110)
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
            VStack(spacing: 20) {
                ProgressDots(done: drill.solved, total: drill.needed)
                // Hidden while Siri or Control Center covers the app.
                Text(phase == .active ? drill.problem.text : " ")
                    .font(.system(size: drill.problem.text.count > 40 ? 24 : 34, weight: .bold, design: .rounded))
                    .multilineTextAlignment(.center).frame(minHeight: 90)
                    .accessibilityIdentifier("problem")
                TextField("", text: $typed, prompt: Text("Answer").foregroundStyle(Theme.paper.opacity(0.5)))
                    .keyboardType(.numberPad).focused($focused)
                    .font(.title.bold().monospacedDigit()).multilineTextAlignment(.center)
                    .padding(12)
                    .background(Theme.paper.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityIdentifier("number")
                NextButton(title: pause > 0 ? "Next try in \(pause)" : "Check") { check() }
                    .disabled(pause > 0 || Int(typed) == nil)
                    .accessibilityIdentifier("check")
                Text(message).font(.subheadline).multilineTextAlignment(.center).opacity(0.9).accessibilityIdentifier("message")
            }
            .padding(20)
        }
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

    var body: some View {
        if tutor == nil {
            SwapOffer(reason: Tutors.problem ?? "Lessons aren't available right now.", swap: swap)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ProgressDots(done: correct, total: count)
                    content
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .task(id: round) { await load() }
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
            Button("Try another lesson") { round += 1 }.frame(maxWidth: .infinity, minHeight: 44)
        case .lesson: if let lesson { reading(lesson) }
        case .question: if let lesson { answering(lesson) }
        case .result(let verdict):
            Label(verdict.correct ? "Correct" : "Not quite", systemImage: verdict.correct ? "checkmark.circle.fill" : "arrow.counterclockwise.circle.fill")
                .font(.title2.bold())
            Text(verdict.outcome == .partly ? lesson?.takeaway ?? verdict.feedback : verdict.feedback).font(.title3)
            if !verdict.correct, reviewing != nil, let lesson {
                Text("Here's the lesson again. It will come back tomorrow.").font(.subheadline).opacity(0.85)
                Text(lesson.text).lineSpacing(4)
            }
            if let reward { rewards(reward) }
            NextButton(title: verdict.correct ? (correct >= count ? "Finish" : "Next lesson") : "Try a new lesson") {
                if correct >= count { done() } else { round += 1 }
            }
            if practice, correct >= count {
                Button("Keep learning") { round += 1 }.font(.headline).frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }

    @ViewBuilder private func rewards(_ reward: LearnState.Reward) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("\(reward.points) points", systemImage: "plus.circle.fill")
            if let level = reward.finishedLevel { Label("\(level.label) finished in \(assignment.topic)", systemImage: "arrow.up.circle.fill") }
            ForEach(reward.achievements, id: \.self) { Label("New badge: \($0.title)", systemImage: $0.icon) }
        }
        .font(.headline).foregroundStyle(Theme.amber)
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.paper.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func busy(_ text: String) -> some View {
        VStack(spacing: 14) { ProgressView().controlSize(.large); Text(text) }
            .frame(maxWidth: .infinity, minHeight: 220)
    }

    @ViewBuilder private func reading(_ lesson: Lesson) -> some View {
        Text("\(assignment.topic), \(assignment.level.label)").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.amber)
        Text(lesson.title).font(.title2.bold())
        Text(lesson.text).font(.title3).lineSpacing(4)
        ForEach(Array(replies.enumerated()), id: \.offset) { _, reply in
            Text(reply).padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.paper.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        HStack {
            TextField("", text: $asking, prompt: Text("Ask about this").foregroundStyle(Theme.paper.opacity(0.6)))
                .submitLabel(.send).onSubmit(ask)
            if thinking { ProgressView() } else {
                Button("Ask", action: ask).fontWeight(.semibold).disabled(asking.isEmpty).frame(minHeight: 44)
            }
        }
        .padding(.horizontal, 14)
        .background(Theme.paper.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        NextButton(title: readingLeft > 0 ? "Read it first (\(readingLeft))" : "Hide the lesson and answer") { step = .question }
            .disabled(readingLeft > 0).accessibilityIdentifier("ready")
        Text("You'll get a question about this from memory.").font(.footnote).opacity(0.8)
        Button("This seems wrong. Give me another lesson") { round += 1 }.font(.subheadline).frame(minHeight: 44)
    }

    @ViewBuilder private func answering(_ lesson: Lesson) -> some View {
        if reviewing != nil {
            Label("From memory: \(assignment.topic)", systemImage: "clock.arrow.circlepath").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.amber)
        }
        Text(lesson.question).font(.title3.bold())
        // One slot above the box, so a message never moves the button under the keyboard.
        if let hint {
            Text(hint).foregroundStyle(Theme.amber).accessibilityIdentifier("hint")
        } else {
            Text("Use your own words. Any correct answer counts, even if it wasn't in the lesson.").font(.footnote).opacity(0.8)
        }
        TypedTextView(text: $answer)
            .frame(height: 110).padding(8)
            .background(Theme.paper.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            // A rejection is about the old text. A tutor's hint is still useful while typing.
            .onChange(of: answer) { if !hintIsFromTutor { hint = nil } }
        let left = AnswerCheck.wordsLeft(answer)
        NextButton(title: left > 0 ? "\(left) more word\(left == 1 ? "" : "s")" : "Check my answer") { Task { await judge(lesson) } }
            .disabled(left > 0).accessibilityIdentifier("submit")
        Button("Ask me a different question") { Task { await changeQuestion(lesson) } }
            .font(.headline).frame(maxWidth: .infinity, minHeight: 44).accessibilityIdentifier("different")
    }

    /// Stays on the same topic, so there's nothing new to read.
    private func changeQuestion(_ old: Lesson) async {
        guard step == .question else { return }
        step = .loading
        asked.append(old.question)
        do {
            guard let next = try await tutor?.newQuestion(assignment, lesson: old, avoiding: asked) else { return }
            lesson = next
            (answer, hint, hintIsFromTutor, usedSecondTry) = ("", nil, false, false)
        } catch {
            hintIsFromTutor = false
            hint = "Couldn't come up with another question. Try again, or answer this one."
        }
        step = .question
    }

    private func load() async {
        (step, answer, hint, replies, asking, reviewing, reward) = (.loading, "", nil, [], "", nil, nil)
        usedSecondTry = false
        asked = []
        // A lock starts with one review if any is due, and the reviews scope goes through all of them.
        if scope == Catalog.reviews || (!practice && round == 0), let old = model.learn.due(now: Date()).first {
            assignment = .init(topic: old.topic, level: old.level)
            lesson = Lesson(title: old.title, text: old.lesson, question: old.question, takeaway: old.takeaway, keyPoints: old.keyPoints)
            reviewing = old.id
            step = .question
            return
        }
        assignment = model.learn.next(in: scope)
        do {
            guard let next = try await tutor?.lesson(assignment, avoiding: titles + model.learn.taught(assignment.topic)) else { return }
            lesson = next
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
                VStack(spacing: 16) {
                    BigCount(count: watcher.steps, goal: goal, unit: "steps")
                    Text("Walk with your phone in your hand and this screen open. The count can lag a few seconds.")
                        .font(.subheadline).multilineTextAlignment(.center).opacity(0.85)
                    Button("I can't walk right now. Do 10 hard math problems", action: swap).font(.subheadline).frame(minHeight: 44)
                }.padding(24)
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

    init(kind: MoveKind, goal: Int, swap: @escaping () -> Void, done: @escaping () -> Void) {
        (self.kind, self.goal, self.swap, self.done) = (kind, goal, swap, done)
        _camera = StateObject(wrappedValue: RepCamera(kind: kind))
    }

    var body: some View {
        Group {
            if camera.unavailable {
                SwapOffer(reason: "Holdfast counts these with the front camera. Allow Camera for Holdfast in Settings.", swap: swap)
            } else {
                VStack(spacing: 12) {
                    CameraPreview(session: camera.session)
                        .overlay(alignment: .top) {
                            Text(camera.seesBody ? "I can see you" : "Step back until your whole body shows")
                                .font(.subheadline.bold()).padding(.horizontal, 14).padding(.vertical, 8)
                                .background(Theme.deep.opacity(0.85), in: Capsule()).padding(10)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    BigCount(count: camera.count, goal: goal, unit: kind == .squats ? "squats" : "push-ups")
                    Text(kind == .squats ? "Prop your phone up and face it. Go down until your thighs are level."
                                         : "Prop your phone up so it sees you from the side. Bend your elbows all the way.")
                        .font(.subheadline).multilineTextAlignment(.center).opacity(0.85)
                    Button("I can't do this now. Do 10 hard math problems", action: swap).font(.subheadline).frame(minHeight: 44)
                }.padding(.horizontal, 20)
            }
        }
        .task { await camera.start() }
        .onDisappear { camera.stop() }
        .onChange(of: camera.count) { old, new in if old < goal, new >= goal { done() } }
    }
}

private struct BigCount: View {
    let count: Int, goal: Int, unit: String
    var body: some View {
        VStack(spacing: 0) {
            Text("\(min(count, goal))").font(.system(size: 64, weight: .bold, design: .rounded).monospacedDigit()).contentTransition(.numericText())
            Text("of \(goal) \(unit)").font(.headline)
        }.accessibilityElement(children: .combine)
    }
}
