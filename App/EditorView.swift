import FamilyControls
import LockCore
import SwiftUI

struct EditorView: View {
    private enum Kind: String, CaseIterable { case always = "Always", limit = "Time limit", schedule = "Schedule" }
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
    @State private var hours: Int
    @State private var minutes: Int
    @State private var seconds: Int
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
        _hours = State(initialValue: wait / 3600)
        _minutes = State(initialValue: wait / 60 % 60)
        _seconds = State(initialValue: wait % 60)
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

    private var waitSeconds: Int { hours * 3600 + minutes * 60 + seconds }
    private var itemCount: Int {
        selection.applicationTokens.count + selection.categoryTokens.count + selection.webDomainTokens.count
    }
    private var tooMany: Bool {
        selection.applicationTokens.count > Self.maxItems || selection.webDomainTokens.count > Self.maxItems
    }
    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && itemCount > 0 && !tooMany && waitSeconds > 0
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    Button { picking = true } label: {
                        LabeledContent("Apps and sites", value: itemCount == 0 ? "Choose" : "\(itemCount) selected")
                    }
                    if original != nil { Toggle("Lock is on", isOn: $enabled) }
                } footer: {
                    if tooMany {
                        Text("iOS allows 50 apps per lock. Pick a whole category, or split these across several locks.")
                            .foregroundStyle(.red)
                    }
                }
                Section("When it locks") {
                    Picker("When it locks", selection: $kind) {
                        ForEach(Kind.allCases, id: \.self) { Text($0.rawValue) }
                    }.pickerStyle(.segmented).labelsHidden()
                    switch kind {
                    case .always: EmptyView()
                    case .limit:
                        Stepper("After \(waitText(limitMinutes * 60)) a day", value: $limitMinutes, in: 1...720,
                                step: limitMinutes < 5 ? 1 : 5)
                    case .schedule:
                        DatePicker("From", selection: $start, displayedComponents: .hourAndMinute)
                        DatePicker("To", selection: $end, displayedComponents: .hourAndMinute)
                        WeekdayPicker(selection: $weekdays)
                    }
                }
                Section {
                    HStack(spacing: 0) {
                        wheel($hours, 0..<25, "h"); wheel($minutes, 0..<60, "min"); wheel($seconds, 0..<60, "s")
                    }.frame(height: 130)
                } header: { Text("Wait before opening") } footer: {
                    Text("Editing or deleting this lock takes the same wait. You get 10 minutes after creating it to fix mistakes.")
                }
                Section("Each time it opens") {
                    Stepper("Up to \(maxSession) min", value: $maxSession, in: 1...240)
                    Toggle("Limit opens per day", isOn: $capOpens)
                    if capOpens { Stepper("\(opens) a day", value: $opens, in: 0...50) }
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

    private func wheel(_ value: Binding<Int>, _ range: Range<Int>, _ unit: String) -> some View {
        Picker(unit, selection: value) { ForEach(range, id: \.self) { Text("\($0) \(unit)") } }
            .pickerStyle(.wheel).frame(maxWidth: .infinity).clipped()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(selection) else { return }
        let rule: Rule = switch kind {
        case .always: .always
        case .limit: .dailyLimit(minutes: limitMinutes)
        case .schedule: .schedule(LockWindow(startMinute: Self.minute(start), endMinute: Self.minute(end), weekdays: weekdays))
        }
        let lock = Lock(id: original?.id ?? UUID(), name: name.trimmingCharacters(in: .whitespaces), selection: data,
                        rule: rule, waitSeconds: waitSeconds, maxSessionMinutes: maxSession,
                        dailyOpens: capOpens ? opens : nil, enabled: enabled)
        if model.save(lock, isNew: original == nil) { dismiss() }
    }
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
                .background(on ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: Circle())
                .foregroundStyle(on ? Color(.systemBackground) : .primary)
                .accessibilityLabel(Calendar.current.standaloneWeekdaySymbols[day - 1])
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}
