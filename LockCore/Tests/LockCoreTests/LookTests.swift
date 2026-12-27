import XCTest
@testable import LockCore

final class LookTests: XCTestCase {
    func testAutomaticFollowsTheDay() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        func at(_ h: Int, _ m: Int = 0) -> Date { cal.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: h, minute: m))! }
        for (h, m, look) in [(0, 0, Look.dark), (5, 59, .dark), (6, 0, .light), (11, 59, .light), (12, 0, .afternoon), (17, 59, .afternoon), (18, 0, .dark)] {
            XCTAssertEqual(Look.automatic.resolved(at: at(h, m), calendar: cal), look, "\(h):\(m)")
        }
        for look in [Look.light, .afternoon, .dark] { XCTAssertEqual(look.resolved(at: at(3), calendar: cal), look) }
    }

    func testEverythingIsReadableInEveryLook() {
        func light(_ c: UInt32) -> Double {
            zip([16, 8, 0], [0.2126, 0.7152, 0.0722]).reduce(0) { sum, p in
                let v = Double((c >> UInt32(p.0)) & 255) / 255
                return sum + p.1 * (v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4))
            }
        }
        func contrast(_ a: UInt32, _ b: UInt32) -> Double { (max(light(a), light(b)) + 0.05) / (min(light(a), light(b)) + 0.05) }
        for look in [Look.light, .afternoon, .dark] {
            let p = look.palette
            for page in [p.ink, p.fill] {
                XCTAssertGreaterThan(contrast(p.text, page), 10, "\(look)")
                for (name, c) in [("dim", p.dim), ("mint", p.mint), ("signal", p.signal), ("danger", p.danger)] {
                    XCTAssertGreaterThan(contrast(c, page), 4.5, "\(look) \(name)")
                }
            }
            XCTAssertGreaterThan(contrast(p.onAccent, p.accent), 4.5, "\(look) button")
        }
    }

    func testProfileNames() throws {
        XCTAssertEqual(Profile().shownName, "You")
        XCTAssertEqual(Profile(name: "  ").shownName, "You")
        var p = Profile(name: " Sam ")
        XCTAssertEqual(p.shownName, "Sam")
        p.name = String(repeating: "a", count: 99)
        XCTAssertEqual(p.name.count, Profile.maxName)
        XCTAssertEqual(try JSONDecoder().decode(Profile.self, from: JSONEncoder().encode(p)), p)
    }
}
