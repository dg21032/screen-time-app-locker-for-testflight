import SwiftUI

struct WelcomeView: View {
    @EnvironmentObject private var model: Model

    @State private var room = Room()

    var body: some View {
        GeometryReader { page in
            ScrollView {
                let layout = room.isWide ? AnyLayout(HStackLayout(alignment: .bottom, spacing: 36)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 36))
                layout {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 10) {
                            BoltMark(posts: Theme.text, bar: Theme.signal).frame(width: 30, height: 30)
                            Text("Holdfast").font(.headline)
                        }
                        Spacer(minLength: 24)
                        Text("Make opening an app take effort.").font(.system(size: 46, weight: .semibold)).tracking(-1.6).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    steps.frame(maxWidth: .infinity)
                }
                .padding(.horizontal, 20).padding(.vertical, 16)
                .frame(minHeight: page.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .measures($room)
        .background(Theme.ink)
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 0) {
            step("Pick the apps that pull you in")
            step("To open one, solve, learn, move or wait")
            step("Leave halfway and the app stays locked")
            Line()
            BigButton(title: "Get started") { Task { await model.authorize() } }.padding(.top, 28)
            Text("iPhone will ask to let Holdfast use Screen Time. Your choices stay on this phone.")
                .font(.footnote).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true).padding(.top, 14)
        }
    }

    private func step(_ text: String) -> some View {
        Text(text).fixedSize(horizontal: false, vertical: true).padding(.vertical, 16).frame(maxWidth: .infinity, alignment: .leading).overlay(alignment: .top) { Line() }
    }
}
