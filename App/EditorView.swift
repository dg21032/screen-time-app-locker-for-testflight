import FamilyControls
import LockCore
import SwiftUI

struct EditorView: View {
    private enum Kind: String, CaseIterable {
        case always = "All the time", limit = "After a daily limit", schedule = "At set times"
        var detail: String {
            switch self {
            case .always: "Every open needs the timer"
            case .limit: "Free to use until your time runs out"
            case .schedule: "For example, during work"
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
        let wait = lock?.waitSeconds ?? 60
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
        itemCount > 0 && !tooMany && waitSeconds > 0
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
                    TimeChips(presets: [30, 60, 300, 600, 900], seconds: $waitSeconds) {
                        HStack(spacing: 0) {
                            wheel(3600, 0..<25, "h"); wheel(60, 0..<60, "min"); wheel(1, 0..<60, "s")
                        }.frame(height: 130)
                    }
                } header: { Text("Timer before it opens") } footer: {
                    Text("You have to keep watching it. Leaving cancels the timer.")
                }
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
                    if original == nil { Text("You have 10 minutes after saving to fix mistakes. After that, changes take the same timer.") }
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
                        dailyOpens: capOpens ? opens : nil, enabled: enabled)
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
                .background(on ? AnyShapeStyle(Theme.deep) : AnyShapeStyle(.quaternary), in: Circle())
                .foregroundStyle(on ? Theme.paper : .primary)
                .accessibilityLabel(Calendar.current.standaloneWeekdaySymbols[day - 1])
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}
