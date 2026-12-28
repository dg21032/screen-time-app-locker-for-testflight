import SwiftUI
import UIKit

/// Holdfast's mark: an H made of two heavy posts, held shut by one bolt. It's the app icon too.
enum Bolt {
    /// The posts, with a slot for the bolt.
    static func posts(in r: CGRect) -> Path {
        let cut = 0.13 * min(r.width, r.height), gap = 0.035 * min(r.width, r.height)
        let x = { r.minX + $0 * r.width }, y = { r.minY + $0 * r.height }
        let (top, bottom) = (y(0.40) - gap, y(0.60) + gap)
        return Path { p in
            p.addLines([.init(x: x(0.10), y: y(0.08)), .init(x: x(0.47), y: y(0.08)), .init(x: x(0.47), y: top), .init(x: x(0.22) - gap, y: top),
                        .init(x: x(0.22) - gap, y: bottom), .init(x: x(0.47), y: bottom), .init(x: x(0.47), y: y(0.92)), .init(x: x(0.10), y: y(0.92))])
            p.closeSubpath()
            p.addLines([.init(x: x(0.66), y: y(0.08)), .init(x: x(0.90), y: y(0.08)), .init(x: x(0.90), y: y(0.92) - cut), .init(x: x(0.90) - cut, y: y(0.92)),
                        .init(x: x(0.66), y: y(0.92)), .init(x: x(0.66), y: bottom), .init(x: x(0.80) + gap, y: bottom), .init(x: x(0.80) + gap, y: top),
                        .init(x: x(0.66), y: top)])
            p.closeSubpath()
        }
    }

    /// From 0, shut, to 1, all the way inside the left post.
    static func bar(in r: CGRect, slid: CGFloat) -> CGRect {
        CGRect(x: r.minX + 0.22 * r.width, y: r.minY + 0.40 * r.height, width: (0.58 - 0.33 * slid) * r.width, height: 0.20 * r.height)
    }

    static func image(size: CGFloat, posts: UIColor, bar: UIColor) -> UIImage {
        let r = CGRect(x: 0, y: 0, width: size, height: size)
        return UIGraphicsImageRenderer(size: r.size).image { context in
            posts.setFill()
            context.cgContext.addPath(self.posts(in: r).cgPath)
            context.cgContext.fillPath()
            bar.setFill()
            context.fill(self.bar(in: r, slid: 0))
        }
    }
}

struct BoltMark: View {
    var slid: CGFloat = 0
    let posts: Color, bar: Color

    var body: some View {
        ZStack {
            Posts().fill(posts)
            Slide(slid: slid).fill(bar)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private struct Posts: Shape {
        func path(in r: CGRect) -> Path { Bolt.posts(in: r) }
    }
    private struct Slide: Shape {
        var slid: CGFloat
        var animatableData: CGFloat { get { slid } set { slid = newValue } }
        func path(in r: CGRect) -> Path { Path(Bolt.bar(in: r, slid: slid)) }
    }
}
