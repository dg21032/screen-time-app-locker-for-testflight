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
        case timer = "Wait", math = "Math", learn = "Learn", move = "Move"
        var icon: String {
            switch self {
            case .timer: "hourglass"
            case .math: "function"
            case .learn: "book.fill"
            case .move: "figure.run"
            }
        }
    }
    /// Shielding more individual items than this makes iOS shield none of them.
    private static let maxItems = 50

    @EnvironmentObject private var model: Model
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
    @State private var capOpens: Bool
    @State private var opens: Int
    @State private var enabled: Bool
    @State private var picking = false

    init(lock: Lock?) {
        original = lock
        var kind = Kind.always, limit = 30, window = LockWindow(startMinute: 540, endMinute: 1020, weekdays: Set(2...6))
        switch lock?.rule {
        case .dailyLimit(let m): kind = .limit; limit = m
        case .schedule(let w): kind = .schedule; window = w
        default: break
        }
        var way = Way.timer, wait = lock?.waitSeconds ?? 60, level = MathLevel.medium, problems = 5
        var topic = Catalog.current, questions = 3, move = MoveKind.squats, reps = 10
        switch lock?.challenge {
        case .timer(let s): wait = s
        case .math(let l, let n): way = .math; level = l; problems = n
        case .learn(let t, let n): way = .learn; topic = t; questions = n
        case .move(let k, let n): way = .move; move = k; reps = n
        case nil: break
        }
        _way = State(initialValue: way)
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
        _capOpens = State(initialValue: lock?.dailyOpens != nil)
        _opens = State(initialValue: lock?.dailyOpens ?? 5)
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
    private var canSave: Bool {
        itemCount > 0 && !tooMany && challenge.isValid
    }

    private var challenge: Challenge {
        switch way {
        case .timer: .timer(seconds: waitSeconds)
        case .math: .math(level: level, count: problems)
        case .learn: .learn(topic: topic.trimmingCharacters(in: .whitespacesAndNewlines), count: questions)
        case .move: .move(kind: move, count: reps)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { picking = true } label: {
                        HStack {
                            if itemCount == 0 {
                                Label("Choose apps", systemImage: "plus.circle.fill").font(.headline)
                            } else {
                                AppIcons(selection: selection)
                                Spacer()
                                Text("Change")
                            }
                        }.frame(minHeight: 36)
                    }
                    TextField("Name (optional)", text: $name)
                } header: { Text("What to lock") } footer: {
                    if tooMany {
                        Text("iPhone allows 50 apps per lock. Pick a whole category, or split them across locks.")
                            .foregroundStyle(.red)
                    }
                }
                Section {
                    ways
                    options
                } header: { Text("To open it") } footer: { Text(wayNote) }
                Section("Then it stays open for up to") {
                    TimeChips(presets: [300, 600, 900, 1800, 3600], seconds: $maxSession.asSeconds) {
                        Stepper("\(maxSession) minutes", value: $maxSession, in: 1...240)
                    }
                }
                Section("When to lock it") {
                    ForEach(Kind.allCases, id: \.self) { option in
                        Button { kind = option } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(option.rawValue).foregroundStyle(Color.primary)
                                    Text(option.detail).font(.footnote).foregroundStyle(Color.secondary)
                                }
                                Spacer()
                                if kind == option { Image(systemName: "checkmark").fontWeight(.bold) }
                            }
                        }.accessibilityAddTraits(kind == option ? .isSelected : [])
                    }
                    switch kind {
                    case .always: EmptyView()
                    case .limit:
                        TimeChips(presets: [900, 1800, 3600, 7200], seconds: $limitMinutes.asSeconds) {
                            Stepper("\(limitMinutes) minutes a day", value: $limitMinutes, in: 1...720)
                        }
                    case .schedule:
                        DatePicker("From", selection: $start, displayedComponents: .hourAndMinute)
                        DatePicker("To", selection: $end, displayedComponents: .hourAndMinute)
                        WeekdayPicker(selection: $weekdays)
                    }
                }
                Section {
                    DisclosureGroup("More options") {
                        Toggle("Limit opens per day", isOn: $capOpens)
                        if capOpens { Stepper("\(opens) a day", value: $opens, in: 0...50) }
                        if original != nil { Toggle("Lock is on", isOn: $enabled) }
                    }
                } footer: {
                    if original == nil { Text("You have 10 minutes after saving to fix mistakes. After that, changes take the same challenge.") }
                }
            }
            .navigationTitle(original == nil ? "New lock" : "Edit lock")
            .navigationBarTitleDisplayMode(.inline)
            .familyActivityPicker(isPresented: $picking, selection: $selection)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(!canSave) }
            }
            .alert("Can't save this lock", isPresented: Binding(
                get: { model.errorText != nil }, set: { if !$0 { model.errorText = nil } })) {
                Button("OK") {}
            } message: { Text(model.errorText ?? "") }
        }
    }

    private var ways: some View {
        HStack(spacing: 8) {
            ForEach(Way.allCases, id: \.self) { option in
                let on = way == option
                Button { way = option } label: {
                    VStack(spacing: 6) {
                        Image(systemName: option.icon).font(.title3).frame(height: 24)
                        Text(option.rawValue).font(.subheadline.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity, minHeight: 68)
                    .foregroundStyle(on ? Theme.onAction : Color.primary)
                    .background(on ? Theme.action : Theme.quiet, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("way \(option.rawValue)")
            }
        }
        .padding(.vertical, 4)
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
            Picker("Level", selection: $level) { ForEach(MathLevel.allCases, id: \.self) { Text($0.label).tag($0) } }.pickerStyle(.segmented)
            Stepper("\(problems) correct answers", value: $problems, in: 1...50)
        case .learn:
            NavigationLink { ScopePicker(scope: $topic) } label: {
                LabeledContent("Topic", value: topic == Catalog.current ? "Current course" : topic == Catalog.reviews ? "Reviews" : topic)
            }
            Stepper("\(questions) correct answers", value: $questions, in: 1...20)
        case .move:
            Picker("Exercise", selection: $move) {
                Text("Steps").tag(MoveKind.steps); Text("Squats").tag(MoveKind.squats); Text("Push-ups").tag(MoveKind.pushups)
            }
            .pickerStyle(.segmented)
            .onChange(of: move) { reps = move == .steps ? 100 : 10 }
            if move == .steps { Stepper("\(reps) steps", value: $reps, in: 10...5000, step: 10) }
            else { Stepper("\(reps) \(move == .squats ? "squats" : "push-ups")", value: $reps, in: 1...200) }
        }
    }

    private var wayNote: String {
        switch way {
        case .timer: "You have to keep watching it. Leaving cancels the timer."
        case .math: "A wrong answer costs a point and a pause, and brings a new problem."
        case .learn: Tutors.problem.map { $0 + " Until then, this lock asks 10 hard math problems." }
            ?? "An AI on your phone teaches you something, then checks what you understood."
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

    private func save() {
        guard let data = try? JSONEncoder().encode(selection) else { return }
        let rule: Rule = switch kind {
        case .always: .always
        case .limit: .dailyLimit(minutes: limitMinutes)
        case .schedule: .schedule(LockWindow(startMinute: Self.minute(start), endMinute: Self.minute(end), weekdays: weekdays))
        }
        let typed = name.trimmingCharacters(in: .whitespaces)
        let lock = Lock(id: original?.id ?? UUID(), name: typed.isEmpty ? "My apps" : typed, selection: data,
                        rule: rule, waitSeconds: waitSeconds, maxSessionMinutes: maxSession,
                        dailyOpens: capOpens ? opens : nil, enabled: enabled, task: challenge)
        if model.save(lock, isNew: original == nil) { dismiss() }
    }
}

private extension Binding where Value == Int {
    /// Shows a value stored in minutes as seconds.
    var asSeconds: Binding<Int> { Binding(get: { wrappedValue * 60 }, set: { wrappedValue = $0 / 60 }) }
}

private struct WeekdayPicker: View {
    @Binding var selection: Set<Int>

    var body: some View {
        HStack {
            ForEach(1...7, id: \.self) { day in
                let on = selection.contains(day)
                Button(Calendar.current.veryShortStandaloneWeekdaySymbols[day - 1]) {
                    if on { selection.remove(day) } else { selection.insert(day) }
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(on ? Theme.action : Theme.quiet, in: Circle())
                .foregroundStyle(on ? Theme.onAction : Color.primary)
                .accessibilityLabel(Calendar.current.standaloneWeekdaySymbols[day - 1])
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}
