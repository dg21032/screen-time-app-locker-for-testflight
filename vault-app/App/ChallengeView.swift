import SwiftUI
import VaultCore

struct ChallengeView: View {
    private static let passage = "I am choosing to open this app right now. I set this lock because my time matters to me, and I can still close this screen and do something better."

    @EnvironmentObject private var model: Model
    @Environment(\.dismiss) private var dismiss
    let challenge: Challenge
    let service: Service?
    @State private var sums = (0..<5).map { _ in (Int.random(in: 12...98), Int.random(in: 3...9)) }
    @State private var answers = Array(repeating: "", count: 5)
    @State private var typed = ""
    @State private var wrong = false

    private var passed: Bool {
        if challenge == .math { return zip(sums, answers).allSatisfy { Int($1) == $0.0 * $0.1 } }
        // iOS swaps in curly quotes and extra spaces; neither should count as a mistake.
        let words = typed.replacingOccurrences(of: "’", with: "'").split(whereSeparator: \.isWhitespace)
        return words.joined(separator: " ") == Self.passage
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if challenge == .math {
                        ForEach(0..<5, id: \.self) { i in
                            HStack {
                                Text("\(sums[i].0) × \(sums[i].1) =")
                                TextField("Answer", text: $answers[i]).keyboardType(.numberPad)
                            }.font(.title3.monospacedDigit())
                        }
                    } else {
                        Text(Self.passage)
                        TextField("Type it exactly", text: $typed, axis: .vertical).autocorrectionDisabled()
                    }
                } footer: {
                    if wrong { Text("That's not right yet. Check it and try again.").foregroundStyle(.red) }
                }
                Button("Start my wait") {
                    guard passed else { wrong = true; return }
                    model.startWait(for: service)
                    dismiss()
                }
            }
            .navigationTitle("Earn it first")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Never mind") { dismiss() } } }
        }
    }
}
