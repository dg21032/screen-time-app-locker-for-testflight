import SwiftUI

struct WelcomeView: View {
    @EnvironmentObject private var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            Spacer()
            Text("Make opening an app take a moment").font(.largeTitle.bold())
            step("lock.fill", "Pick the apps that pull you in")
            step("brain.head.profile", "To open one, wait, solve, learn or move")
            step("arrow.uturn.left", "Leave halfway and the app stays locked")
            Spacer()
            Button { Task { await model.authorize() } } label: {
                Text("Get started").font(.headline).frame(maxWidth: .infinity, minHeight: 54)
                    .foregroundStyle(Theme.deep)
                    .background(Theme.amber, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            Text("iPhone will ask to let Holdfast use Screen Time. Your choices stay on this phone.")
                .font(.footnote).opacity(0.75)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .foregroundStyle(Theme.paper)
        .background(Theme.deep)
    }

    private func step(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 16) {
            Image(systemName: icon).font(.title2).foregroundStyle(Theme.amber).frame(width: 34)
            Text(text).font(.title3)
        }
    }
}
