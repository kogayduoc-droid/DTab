import XCTest
@testable import DaTab

final class AddressParserTests: XCTestCase {
    func testAddresses() {
        let cases = [
            "https://example.com/a?b=c": "https://example.com/a?b=c",
            "  vnexpress.net ": "https://vnexpress.net",
            "example.com/duong/dan": "https://example.com/duong/dan",
            "example.com:8080": "https://example.com:8080",
            "localhost:3000": "http://localhost:3000",
            "192.168.1.1": "http://192.168.1.1",
        ]
        for (input, expected) in cases {
            XCTAssertEqual(AddressParser.url(from: input)?.absoluteString, expected, input)
        }
        XCTAssertNil(AddressParser.url(from: "   "))
    }

    func testEverythingElseIsASearch() {
        for input in ["thời tiết hà nội", "c++", "3.14", "a@b.com", "javascript:alert(1)", "kết thúc.", "swift"] {
            let url = AddressParser.url(from: input)
            XCTAssertEqual(url?.host, "www.google.com", input)
            let query = URLComponents(url: url!, resolvingAgainstBaseURL: false)?.queryItems?.first?.value
            XCTAssertEqual(query, input)
        }
        XCTAssertEqual(AddressParser.url(from: "c++")?.query, "q=c%2B%2B")
    }
}

final class PaneTests: XCTestCase {
    private let ids = (0..<6).map { _ in UUID() }

    func testSelectFillsFreePanesThenReplacesFocusedOne() {
        var panes = PaneArrangement(first: ids[0])
        panes.setCapacity(2, tabs: [ids[0]])
        panes.select(ids[1])
        XCTAssertEqual(panes.visible, [ids[0], ids[1]])
        panes.select(ids[0])
        panes.select(ids[2])
        XCTAssertEqual(panes.visible, [ids[2], ids[1]])
        XCTAssertEqual(panes.focused, ids[2])
    }

    func testShrinkingKeepsFocusedTab() {
        var panes = PaneArrangement(first: ids[0])
        panes.setCapacity(4, tabs: ids)
        XCTAssertEqual(panes.visible, Array(ids[0..<4]))
        panes.select(ids[3])
        panes.setCapacity(2, tabs: ids)
        XCTAssertEqual(panes.visible, [ids[0], ids[3]])
        panes.setCapacity(1, tabs: ids)
        XCTAssertEqual(panes.visible, [ids[3]])
    }

    func testRemovingUsesHiddenTabThenShrinks() {
        var panes = PaneArrangement(first: ids[0])
        panes.setCapacity(2, tabs: Array(ids[0..<3]))
        panes.remove(ids[0], remaining: [ids[1], ids[2]])
        XCTAssertEqual(panes.visible, [ids[2], ids[1]])
        XCTAssertEqual(panes.focused, ids[2])
        panes.remove(ids[2], remaining: [ids[1]])
        XCTAssertEqual(panes.visible, [ids[1]])
        XCTAssertEqual(panes.focused, ids[1])
    }

    func testFramesStayInsideAndDoNotOverlap() {
        for size in [CGSize(width: 390, height: 600), CGSize(width: 800, height: 300)] {
            for count in 1...6 {
                let frames = PaneGrid.frames(count: count, in: size)
                XCTAssertEqual(frames.count, count)
                let bounds = CGRect(origin: .zero, size: size).insetBy(dx: -0.01, dy: -0.01)
                for (index, frame) in frames.enumerated() {
                    XCTAssertTrue(bounds.contains(frame))
                    XCTAssertFalse(frames[(index + 1)...].contains { $0.intersects(frame) })
                }
            }
        }
    }
}
