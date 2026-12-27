import SwiftUI

struct WelcomeView: View {
    @EnvironmentObject private var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Holdfast").font(.headline)
            Spacer()
            Text("Make opening an app take effort.").font(.system(size: 46, weight: .semibold)).tracking(-1.6)
                .minimumScaleFactor(0.7).padding(.bottom, 36)
            step("Pick the apps that pull you in")
            step("To open one, wait, solve, learn or move")
            step("Leave halfway and the app stays locked")
            Line()
            BigButton(title: "Get started") { Task { await model.authorize() } }.padding(.top, 28)
            Text("iPhone will ask to let Holdfast use Screen Time. Your choices stay on this phone.")
                .font(.footnote).foregroundStyle(Theme.dim).padding(.top, 14)
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Theme.ink)
    }

    private func step(_ text: String) -> some View {
        Text(text).padding(.vertical, 16).frame(maxWidth: .infinity, alignment: .leading).overlay(alignment: .top) { Line() }
    }
}
