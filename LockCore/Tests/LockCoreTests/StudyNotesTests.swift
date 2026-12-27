import XCTest
@testable import LockCore

final class StudyNotesTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let sentence = "The mitochondria turn sugar and oxygen into energy the cell can use. "

    func testBrokenLinesBecomeParagraphs() {
        XCTAssertEqual(StudyNotes.split("Photo-\nsynthesis turns light\ninto  sugar.\n12\n\n• Needs water\n• Needs light"),
                       ["Photosynthesis turns light into sugar.\n• Needs water\n• Needs light"])
        XCTAssertEqual(StudyNotes.split("Well-known\nX-\nRay"), ["Well-known X- Ray"], "only joins words cut in two")
        XCTAssertEqual(StudyNotes.split(" \n\n 3 \n- 12 -\n4/20"), [])
        XCTAssertEqual(StudyNotes.split("Solve it\nx = 2\n2+2=4"), ["Solve it x = 2 2+2=4"], "short maths is not a page number")
    }
    func testLongNotesAreCutWithoutLosingWords() {
        let long = String(repeating: sentence, count: 200)
        for text in [long, String(repeating: sentence + "\n\n", count: 200), String(repeating: "word ", count: 3000), String(repeating: "x", count: 9000)] {
            let parts = StudyNotes.split(text)
            XCTAssertGreaterThan(parts.count, 1)
            XCTAssertTrue(parts.allSatisfy { !$0.isEmpty && $0.count <= StudyNotes.partLength + 301 })
            XCTAssertEqual(parts.joined().filter { !$0.isWhitespace }, text.filter { !$0.isWhitespace })
        }
        XCTAssertTrue(StudyNotes.split(long).dropLast().allSatisfy { $0.hasSuffix(".") }, "ends on a sentence")
        XCTAssertEqual(StudyNotes.split(String(repeating: sentence, count: 20_000)).count, StudyNotes.maxParts)
    }
    func testNamesStayUniqueAndNeverShadowACourse() throws {
        var lib = NotesLibrary()
        let text = String(repeating: sentence, count: 4)
        XCTAssertEqual(try lib.add(name: "  Bio   101 ", text: text, now: now).name, "Bio 101")
        XCTAssertEqual(try lib.add(name: "Bio 101", text: text, now: now).name, "Bio 101 2")
        XCTAssertEqual(try lib.add(name: "The Moon", text: text, now: now).name, "The Moon 2")
        XCTAssertEqual(try lib.add(name: "Space", text: text, now: now).name, "Space 2")
        XCTAssertEqual(try lib.add(name: "", text: text, now: now).name, "My notes")
        XCTAssertThrowsError(try lib.add(name: "Empty", text: "too short", now: now)) { XCTAssertEqual($0 as? NotesError, .noText) }
        XCTAssertEqual(lib.all.count, 5)
        lib.delete(lib.named("Bio 101")!.id)
        XCTAssertNil(lib.named("Bio 101"))
    }
    func testEveryPartComesUpBeforeAnyRepeats() throws {
        var lib = NotesLibrary()
        let m = try lib.add(name: "Bio", text: String(repeating: sentence, count: 100), now: now)
        var seen: [Int] = []
        for _ in m.parts { let next = lib.named("Bio")!.next; seen.append(next); lib.pass("Bio", part: next) }
        XCTAssertEqual(seen, Array(m.parts.indices))
        XCTAssertEqual(lib.named("Bio")!.covered, m.parts.count)
        XCTAssertEqual(lib.named("Bio")!.next, 0)
        lib.pass("Bio", part: 99); lib.pass("Gone", part: 0)
        let copy = try JSONDecoder().decode(NotesLibrary.self, from: JSONEncoder().encode(lib))
        XCTAssertEqual(copy.all, lib.all)
    }
    func testNotesWorkAsATopic() {
        XCTAssertEqual(LearnState().next(in: "Bio 101"), .init(topic: "Bio 101", level: .beginner))
    }
}
