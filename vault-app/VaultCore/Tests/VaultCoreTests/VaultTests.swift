import XCTest
@testable import VaultCore

final class VaultTests: XCTestCase {
    let t = Date(timeIntervalSince1970: 1_000_000)
    let insta = Service(name: "Instagram", wait: 600), tik = Service(name: "TikTok", wait: 1200)

    func ready() throws -> (Vault, String) {
        var v = Vault()
        try v.configure(services: [insta, tik], challenge: .math, now: t)
        let c = try v.beginNewCode(now: t)
        v.confirmNewCode()
        return (v, c)
    }
    func testScrambleTypesTheCodeAndNeverSubmitsEarly() {
        for _ in 0..<3000 {
            let code = Vault.randomCode()
            var typed = "", keys = Scrambler.keys(for: code)[...]
            while let k = keys.popFirst() {
                switch k { case .digit(let d): typed.append(d); case .delete: XCTAssertFalse(typed.isEmpty); typed.removeLast() }
                if typed.count == 4 { XCTAssertTrue(keys.isEmpty) }
            }
            XCTAssertEqual(typed, code)
        }
    }
    func testCodeNeedsFullWaitAndExpires() throws {
        var (v, c) = try ready()
        XCTAssertThrowsError(try v.codes(now: t))
        v.startWait(for: insta, now: t)
        XCTAssertThrowsError(try v.codes(now: t + 599))
        XCTAssertEqual(try v.codes(now: t + 600), [c])
        XCTAssertThrowsError(try v.codes(now: t + 1200))
        v.finishUnlock()
        XCTAssertEqual(v.opens, 1); XCTAssertThrowsError(try v.codes(now: t + 601))
    }
    func testChangesNeedLongestWaitOfTheirOwn() throws {
        var (v, c) = try ready()
        XCTAssertThrowsError(try v.configure(services: [insta], challenge: .none, now: t))
        v.startWait(for: insta, now: t)
        XCTAssertThrowsError(try v.beginNewCode(now: t + 601))
        XCTAssertThrowsError(try v.configure(services: [insta], challenge: .none, now: t + 601))
        v.startWait(for: nil, now: t)
        XCTAssertThrowsError(try v.beginNewCode(now: t + 1199))
        XCTAssertThrowsError(try v.codes(now: t + 1200))
        let d = try v.beginNewCode(now: t + 1200)
        XCTAssertEqual(try v.beginNewCode(now: t + 1201), d)
        v.startWait(for: insta, now: t + 1300)
        XCTAssertEqual(try v.codes(now: t + 1900), [c, d])
        v.confirmNewCode()
        XCTAssertEqual(v.code, d); XCTAssertEqual(v.previous, [c]); XCTAssertNil(v.pending)
    }
    func testInvalidSettingsAndSkips() throws {
        var v = Vault()
        XCTAssertThrowsError(try v.configure(services: [], challenge: .math, now: t))
        XCTAssertThrowsError(try v.configure(services: [Service(name: " ", wait: 5)], challenge: .math, now: t))
        XCTAssertThrowsError(try v.configure(services: [Service(name: "A", wait: 0)], challenge: .math, now: t))
        (v, _) = try ready()
        v.startWait(for: nil, now: t); v.cancel(now: t); XCTAssertEqual(v.skips, 0)
        v.startWait(for: insta, now: t); v.cancel(now: t); XCTAssertEqual(v.skips, 1)
    }
    func testRoundTrip() throws {
        let (v, _) = try ready()
        XCTAssertEqual(try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(v)), v)
    }
}
