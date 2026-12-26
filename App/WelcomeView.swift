import SwiftUI

struct WelcomeView: View {
    @EnvironmentObject private var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Spacer()
            Image(systemName: "lock.fill").font(.system(size: 52)).foregroundStyle(.tint)
            Text("Put a wait between you and your apps").font(.largeTitle.bold())
            Text("Choose apps to lock and how long each lock makes you wait. Your choices stay on this iPhone.")
                .font(.title3).foregroundStyle(.secondary)
            Spacer()
            Button { Task { await model.authorize() } } label: {
                Text("Allow Screen Time access").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).controlSize(.large)
        }
        .padding(28)
    }
}
