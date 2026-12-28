import LockCore
import UIKit

/// The chosen look, kept where the screen over locked apps can read it too.
enum Looks {
    private static let defaults = UserDefaults(suiteName: Engine.appGroup) ?? .standard

    static var chosen: Look {
        get { defaults.string(forKey: "look").flatMap(Look.init) ?? .dark }
        set { defaults.set(newValue.rawValue, forKey: "look") }
    }
    static func now() -> Look { chosen.resolved(at: Date(), calendar: .current) }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}
