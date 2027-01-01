import FamilyControls
import LockCore
import SwiftUI

struct EditorView: View {
    private enum Kind: String, CaseIterable {
        case always = "All the time", limit = "After a daily limit", schedule = "At set times"
        var detail: String {
            switch self {
            case .always: "Every open needs the challenge"
            case .limit: "Free to use until your time runs out"
            case .schedule: "For example, during work"
            }
        }
    }
    private enum Way: String, CaseIterable {
        case timer = "Wait", math = "Math", learn = "Learn", move = "Move", ads = "Ads"
        static let offered = allCases.filter { $0 != .ads || Ads.openLocks }
        var icon: String {
            switch self {
            case .timer: "hourglass"
            case .math: "function"
            case .learn: "book.fill"
            case .move: "figure.run"
            case .ads: "play.rectangle.fill"
            }
        }
    }
    /// Shielding more individual items than this makes iOS shield none of them.
    private static let maxItems = 50

    @EnvironmentObject private var model: Model
    @ObservedObject private var store = Store.shared
    @Environment(\.dismiss) private var dismiss
    private let original: Lock?
    @State private var name: String
    @State private var selection: FamilyActivitySelection
    @State private var kind: Kind
    @State private var limitMinutes: Int
    @State private var start: Date
    @State private var end: Date
    @State private var weekdays: Set<Int>
    @State private var waitSeconds: Int
    @State private var way: Way
    @State private var level: MathLevel
    @State private var problems: Int
    @State private var topic: String
    @State private var questions: Int
    @State private var move: MoveKind
    @State private var reps: Int
    @State private var maxSession: Int
    @State private var opens: Int
    @State private var enabled: Bool
    @State private var picking = false
    @State private var ads: Int
    @State private var wanted: ProFeature?

    init(lock: Lock?) {
        original = lock
        var kind = Kind.always, limit = 30, window = LockWindow(startMinute: 540, endMinute: 1020, weekdays: Set(2...6))
        switch lock?.rule {
        case .dailyLimit(let m): kind = .limit; limit = m
        case .schedule(let w): kind = .schedule; window = w
        default: break
        }
        var way = Way.timer, wait = lock?.waitSeconds ?? 60, level = MathLevel.medium, problems = 5
        let isPro = Store.shared.plan.isPro
        var topic = isPro ? Catalog.current : Catalog.anything, questions = 3, move = isPro ? MoveKind.squats : .steps, reps = isPro ? 10 : 100, ads = 3
        switch lock?.challenge {
        case .timer(let s): wait = s
        case .math(let l, let n): way = .math; level = l; problems = n
        case .learn(let t, let n): way = .learn; topic = t; questions = n
        case .move(let k, let n): way = .move; move = k; reps = n
        case .ads(let n): way = .ads; ads = n
        case nil: break
        }
        _way = State(initialValue: way)
        _ads = State(initialValue: ads)
        _level = State(initialValue: level)
        _problems = State(initialValue: problems)
        _topic = State(initialValue: topic)
        _questions = State(initialValue: questions)
        _move = State(initialValue: move)
        _reps = State(initialValue: reps)
        _name = State(initialValue: lock?.name ?? "")
        _selection = State(initialValue: lock?.activitySelection ?? FamilyActivitySelection())
        _kind = State(initialValue: kind)
        _limitMinutes = State(initialValue: limit)
        _start = State(initialValue: Self.date(window.startMinute))
        _end = State(initialValue: Self.date(window.endMinute))
        _weekdays = State(initialValue: window.weekdays)
        _waitSeconds = State(initialValue: wait)
        _maxSession = State(initialValue: lock?.maxSessionMinutes ?? 15)
        _opens = State(initialValue: lock?.opensPerDay ?? Lock.defaultOpens)
        _enabled = State(initialValue: lock?.enabled ?? true)
    }

    private static func date(_ minute: Int) -> Date {
        Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date())!
    }
    private static func minute(_ date: Date) -> Int {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return c.hour! * 60 + c.minute!
    }

    private var itemCount: Int {
        selection.applicationTokens.count + selection.categoryTokens.count + selection.webDomainTokens.count
    }
    private var tooMany: Bool {
        selection.applicationTokens.count > Self.maxItems || selection.webDomainTokens.count > Self.maxItems
    }
    /// What this lock would need Pro for.
    private var needs: ProFeature? {
        let before = original?.activitySelection
        let unchanged = before.map {
            selection.applicationTokens.isSubset(of: $0.applicationTokens) && selection.categoryTokens.isSubset(of: $0.categoryTokens)
                && selection.webDomainTokens.isSubset(of: $0.webDomainTokens)
        } ?? false
        if !store.plan.canLock(apps: selection.applicationTokens.count, categories: selection.categoryTokens.count, sites: selection.webDomainTokens.count, unchanged: unchanged) { return .locks }
        return store.plan.missing(for: challenge, before: original?.challenge, ownNotes: model.notes.all.map(\.name))
    }
    private var canSave: Bool {
        itemCount > 0 && !tooMany && challenge.isValid
    }

    private var challenge: Challenge {
        switch way {
        case .timer: .timer(seconds: waitSeconds)
        case .math: .math(level: level, count: problems)
        case .learn: .learn(topic: topic.trimmingCharacters(in: .whitespacesAndNewlines), count: questions)
        case .move: .move(kind: move, count: reps)
        case .ads: .ads(count: ads)
        }
    }

    private var rule: Rule {
        switch kind {
        case .always: .always
        case .limit: .dailyLimit(minutes: limitMinutes)
        case .schedule: .schedule(LockWindow(startMinute: Self.minute(start), endMinute: Self.minute(end), weekdays: weekdays))
        }
    }

    var body: some View {
        NavigationStack {
            PageBody {
                Card("What to lock") {
                    Button { picking = true } label: {
                        HStack(spacing: 12) {
                            if itemCount == 0 {
                                Text("Choose apps").fontWeight(.semibold)
                                Spacer()
                                Image(systemName: "plus").fontWeight(.semibold).accessibilityHidden(true)
                            } else {
                                AppIcons(selection: selection)
                                Spacer()
                                Text("Change").fontWeight(.semibold)
                            }
                        }
                        .padding(.horizontal, 14).frame(minHeight: 54).field()
                    }
                    .buttonStyle(Press())
                    TextField("", text: $name, prompt: Text("Name (optional)").foregroundStyle(Theme.dim))
                        .padding(.horizontal, 14).frame(minHeight: 54).field()
                    if needs == .locks { note("Holdfast locks 1 app for free. Pro locks as many apps, categories and websites as you want.").foregroundStyle(Theme.signal) }
                    if tooMany {
                        note("iPhone allows 50 apps per lock. Pick a whole category, or split them across locks.").foregroundStyle(Theme.danger)
                    }
                }
                Card("To open it") {
                    ways
                    options
                    note(wayNote)
                }
                Card("Opens") {
                    Count(title: "\(opens) open\(opens == 1 ? "" : "s") a day", value: $opens, range: 0...50)
                    Text("Each one lasts up to").padding(.top, 6)
                    TimeChips(presets: [300, 600, 900, 1800, 3600], seconds: $maxSession.asSeconds) {
                        Count(title: "\(maxSession) minutes", value: $maxSession, range: 1...240)
                    }
                }
                Card("When it's locked") {
                    VStack(spacing: 0) {
                        ForEach(Kind.allCases, id: \.self) { option in
                            Button { kind = option } label: {
                                HStack(spacing: 14) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(option.rawValue).fontWeight(.medium)
                                        Text(option.detail).font(.footnote).foregroundStyle(Theme.dim)
                                    }
                                    Spacer(minLength: 0)
                                    if kind == option { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Theme.mint).accessibilityHidden(true) }
                                }
                                .padding(.vertical, 12)
                            }
                            .buttonStyle(Press()).accessibilityAddTraits(kind == option ? .isSelected : [])
                            if option != Kind.allCases.last { Line() }
                        }
                    }
                    switch kind {
                    case .always: EmptyView()
                    case .limit:
                        TimeChips(presets: [900, 1800, 3600, 7200], seconds: $limitMinutes.asSeconds) {
                            Count(title: "\(limitMinutes) minutes a day", value: $limitMinutes, range: 1...720)
                        }
                    case .schedule:
                        DatePicker("From", selection: $start, displayedComponents: .hourAndMinute)
                        DatePicker("To", selection: $end, displayedComponents: .hourAndMinute)
                        WeekdayPicker(selection: $weekdays)
                    }
                }
                if original != nil {
                    Card { Toggle("Lock is on", isOn: $enabled).fontWeight(.medium).tint(Theme.signal) }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { saveBar }
            .navigationTitle(original == nil ? "New lock" : "Edit lock")
            .navigationBarTitleDisplayMode(.inline)
            .familyActivityPicker(isPresented: $picking, selection: $selection)
            .proSheet($wanted)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() } } }
            .alert("Can't save this lock", isPresented: Binding(
                get: { model.errorText != nil }, set: { if !$0 { model.errorText = nil } })) {
                Button("OK") {}
            } message: { Text(model.errorText ?? "") }
        }
    }

    /// Always in view, because changing your mind after saving costs a wait.
    private var saveBar: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(itemCount == 0 ? "Choose something to lock" : "\(challenge.short), then up to \(shortTime(maxSession * 60))")
                    .font(.subheadline.weight(.medium))
                Text(original == nil ? "After you save, you have to wait \(waitText(challenge.editWait)) to change it."
                                     : "You can save once. To change it again, you have to wait \(waitText(challenge.editWait)).")
                    .font(.footnote).foregroundStyle(Theme.dim)
                if let endsRun { Text(endsRun).font(.footnote).foregroundStyle(Theme.signal) }
            }
            BigButton(title: needs == nil ? "Save" : "Save with Pro", icon: "checkmark") { if let needs { wanted = needs } else { save() } }.disabled(!canSave)
        }
        .padding(16)
        .background(Theme.ink)
        .overlay(alignment: .top) { Line() }
    }

    private func note(_ text: String) -> some View { Text(text).font(.footnote).foregroundStyle(Theme.dim) }

    private var ways: some View {
        Matrix(columns: Way.offered.count) {
            ForEach(Way.offered, id: \.self) { option in
                let on = way == option
                Button { way = option } label: {
                    VStack(spacing: 8) {
                        Image(systemName: option.icon).font(.title3).frame(minHeight: 24)
                        Text(option.rawValue).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity, minHeight: 78)
                    .foregroundStyle(on ? Theme.onAccent : Theme.text)
                    .background(on ? Theme.accent : Theme.ink)
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("way \(option.rawValue)")
            }
        }
        .sensoryFeedback(.selection, trigger: way)
    }

    @ViewBuilder private var options: some View {
        switch way {
        case .timer:
            TimeChips(presets: [30, 60, 300, 600, 900], seconds: $waitSeconds) {
                HStack(spacing: 0) {
                    wheel(3600, 0..<25, "h"); wheel(60, 0..<60, "min"); wheel(1, 0..<60, "s")
                }.frame(height: 130)
            }
        case .math:
            Segments(options: MathLevel.allCases, selection: $level) { $0.label }
            Count(title: "\(problems) correct answer\(problems == 1 ? "" : "s")", value: $problems, range: 1...50)
        case .learn:
            NavigationLink { ScopePicker(scope: $topic) } label: {
                HStack(spacing: 12) {
                    Text("Topic").foregroundStyle(Theme.dim)
                    Spacer()
                    Text(topic == Catalog.current ? "Current course" : topic == Catalog.reviews ? "Reviews" : topic == Catalog.anything ? "Random" : topic).fontWeight(.medium)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.dim).accessibilityHidden(true)
                }
                .padding(.horizontal, 14).frame(minHeight: 54).field()
            }
            .buttonStyle(Press())
            VStack(alignment: .leading, spacing: 10) {
                Text("Or study your own notes (optional)").font(.subheadline).foregroundStyle(Theme.dim)
                AddNotesButton(title: "Upload a PDF or photos") { topic = $0.name }
            }
            Count(title: "\(questions) correct answer\(questions == 1 ? "" : "s")", value: $questions, range: 1...20)
        case .move:
            Segments(options: [MoveKind.steps, .squats, .pushups], selection: $move) {
                $0 == .steps ? "Steps" : $0 == .squats ? "Squats" : "Push-ups"
            }
            .onChange(of: move) { reps = move == .steps ? 100 : 10 }
            if move == .steps { Count(title: "\(reps) steps", value: $reps, range: 10...5000, step: 10) }
            else { Count(title: "\(reps) \(move == .squats ? "squats" : "push-ups")", value: $reps, range: 1...200) }
        case .ads:
            Count(title: "\(ads) ad\(ads == 1 ? "" : "s")", value: $ads, range: 1...10)
        }
    }

    private var wayNote: String {
        switch way {
        case .timer: "You have to keep watching it. Leaving cancels the timer."
        case .math: "A wrong answer costs a point and a pause, and brings a new problem."
        case .learn: Tutors.problem.map { $0 + " Until then, this lock asks 10 hard math problems." }
            ?? "An AI on your phone teaches you something, then checks what you understood."
        case .ads: "Each one has to play to the end. If there's no ad to show, you get 10 hard math problems."
        case .move: move == .steps ? "Counted by your phone's motion sensor." : "Counted by the front camera. Video is never saved."
        }
    }

    /// Edits one part (hours, minutes or seconds) of the wait.
    private func wheel(_ unit: Int, _ range: Range<Int>, _ label: String) -> some View {
        let part = Binding(
            get: { waitSeconds / unit % (unit == 3600 ? 25 : 60) },
            set: { waitSeconds += ($0 - waitSeconds / unit % (unit == 3600 ? 25 : 60)) * unit })
        return Picker(label, selection: part) { ForEach(range, id: \.self) { Text("\($0) \(label)") } }
            .pickerStyle(.wheel).frame(maxWidth: .infinity).clipped()
    }

    private func lock(_ data: Data) -> Lock {
        let typed = name.trimmingCharacters(in: .whitespaces)
        return Lock(id: original?.id ?? UUID(), name: typed.isEmpty ? "My apps" : typed, selection: data,
                    rule: rule, waitSeconds: waitSeconds, maxSessionMinutes: maxSession,
                    opensPerDay: opens, enabled: enabled, task: challenge)
    }

    /// Something was taken out. Swapping apps for their whole category isn't that.
    private var fewerApps: Bool {
        guard let before = original?.activitySelection else { return false }
        return selection.categoryTokens.isSubset(of: before.categoryTokens)
            && !(before.categoryTokens.isSubset(of: selection.categoryTokens) && before.applicationTokens.isSubset(of: selection.applicationTokens)
                && before.webDomainTokens.isSubset(of: selection.webDomainTokens))
    }

    /// Said before saving, so a run never ends by surprise.
    private var endsRun: String? {
        guard let original, let slip = original.slip(to: lock(original.selection), fewerApps: fewerApps) else { return nil }
        let run = model.state.onTrack
        return run > 0 ? "\(slip.reason(nil)). That ends your run of \(dayCount(run)) on track." : nil
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(selection) else { return }
        if model.save(lock(data), isNew: original == nil, fewerApps: fewerApps) { dismiss() }
    }
}

private extension Binding where Value == Int {
    /// Shows a value stored in minutes as seconds.
    var asSeconds: Binding<Int> { Binding(get: { wrappedValue * 60 }, set: { wrappedValue = $0 / 60 }) }
}

private struct WeekdayPicker: View {
    @Binding var selection: Set<Int>

    var body: some View {
        Matrix(columns: 7) {
            ForEach(1...7, id: \.self) { day in
                let on = selection.contains(day)
                Button(Calendar.current.veryShortStandaloneWeekdaySymbols[day - 1]) {
                    if on { selection.remove(day) } else { selection.insert(day) }
                }
                .buttonStyle(.plain)
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity, minHeight: 46)
                .background(on ? Theme.accent : Theme.ink)
                .foregroundStyle(on ? Theme.onAccent : Theme.text)
                .accessibilityLabel(Calendar.current.standaloneWeekdaySymbols[day - 1])
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}
