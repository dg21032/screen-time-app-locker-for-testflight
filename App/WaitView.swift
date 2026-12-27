import LockCore
import SwiftUI

/// Replaces the whole app while a timer runs.
struct WaitView: View {
    @EnvironmentObject private var model: Model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let wait: ActiveWait
    @State private var minutes: Int
    @State private var intention = ""

    init(wait: ActiveWait) {
        self.wait = wait
        _minutes = State(initialValue: min(5, wait.maxMinutes))
    }

    private var choices: [Int] {
        Array(Set([1, 5, 10, 15, 30, 60].filter { $0 < wait.maxMinutes } + [wait.maxMinutes])).sorted()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Text(wait.purpose == .open ? "\(wait.name) opens in" : "You can change \(wait.name) in")
                    .font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                TimelineView(.periodic(from: wait.startedAt, by: 1)) { circle(now: $0.date) }
                Text("Stay on this screen. If you leave, the timer cancels.")
                    .font(.subheadline).opacity(0.8).multilineTextAlignment(.center)
                if wait.purpose == .open {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("How long do you need?").font(.headline)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) { ForEach(choices, id: \.self) { chip($0) } }
                        }
                        TextField("", text: $intention, prompt: Text("What for? (optional)").foregroundStyle(Theme.paper.opacity(0.6)))
                            .padding(14)
                            .background(Theme.paper.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
                Button { model.cancelWait() } label: {
                    Text(wait.purpose == .open ? "Never mind, I don't need it" : "Never mind").font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .foregroundStyle(Theme.deep)
                        .background(Theme.amber, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
            .padding(24)
        }
        .scrollDismissesKeyboard(.interactively)
        .foregroundStyle(Theme.paper)
        .background(Theme.deep.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .task {
            while Date() < wait.readyAt {
                do { try await Task.sleep(for: .seconds(max(0.05, wait.readyAt.timeIntervalSinceNow))) } catch { return }
            }
            // Its own task, because finishing removes this view and would cancel this one.
            let (minutes, intention) = (minutes, intention)
            Task { await model.finishWait(minutes: minutes, intention: intention) }
        }
    }

    private func chip(_ value: Int) -> some View {
        let on = minutes == value
        return Button { minutes = value } label: {
            Text(shortTime(value * 60)).font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16).frame(minHeight: 44)
                .foregroundStyle(on ? Theme.deep : Theme.paper)
                .background(on ? Theme.paper : Theme.paper.opacity(0.12), in: Capsule())
        }
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func circle(now: Date) -> some View {
        let elapsed = max(0, now.timeIntervalSince(wait.startedAt))
        let total = max(1, wait.readyAt.timeIntervalSince(wait.startedAt))
        let inhaling = Int(elapsed) / 4 % 2 == 0
        return ZStack {
            Circle().fill(Theme.paper.opacity(0.1))
                .scaleEffect(reduceMotion || inhaling ? 0.92 : 0.6)
                .animation(reduceMotion ? nil : .easeInOut(duration: 4), value: inhaling)
            Circle().stroke(Theme.paper.opacity(0.15), lineWidth: 10)
            Circle().trim(from: 0, to: min(1, elapsed / total))
                .stroke(Theme.amber, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 1), value: elapsed)
            VStack(spacing: 4) {
                Text(countdown(to: wait.readyAt, now: now)).font(.system(size: 56, weight: .bold, design: .rounded).monospacedDigit())
                Text(inhaling ? "Breathe in" : "Breathe out").opacity(0.8)
            }
        }
        .frame(width: 250, height: 250)
        .padding(6)
    }
}
