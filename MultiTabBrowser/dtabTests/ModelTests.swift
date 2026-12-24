import XCTest
@testable import dtab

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

    func testReplacingKeepsThePlace() {
        var panes = PaneArrangement(first: ids[0])
        panes.setCapacity(2, tabs: Array(ids[0..<2]))
        panes.replace(ids[1], with: ids[2])
        XCTAssertEqual(panes.visible, [ids[0], ids[2]])
        XCTAssertEqual(panes.focused, ids[2])
        panes.replace(ids[2], with: ids[0])
        XCTAssertEqual(panes.visible, [ids[0], ids[2]], "Một tab không được nằm ở hai ô")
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

final class FloatingTests: XCTestCase {
    private let ids = (0..<4).map { _ in UUID() }
    private let stage = CGSize(width: 390, height: 600)

    private func group(capacity: Int = 1) -> TabGroup {
        var panes = PaneArrangement(first: ids[0])
        panes.setCapacity(capacity, tabs: ids)
        return TabGroup(name: "Thử", panes: panes)
    }

    func testFloatingFreesThePaneAndDockingReturnsIt() {
        var group = group(capacity: 2)
        group.float(ids[0], docked: Array(ids[1...]))
        XCTAssertEqual(group.focused, ids[0])
        XCTAssertFalse(group.panes.visible.contains(ids[0]))
        XCTAssertEqual(group.panes.visible.count, 2)
        XCTAssertTrue(group.isOnScreen(ids[0]))
        XCTAssertTrue(group.isValid(for: ids))

        group.minimize(ids[0])
        XCTAssertFalse(group.isOnScreen(ids[0]))
        XCTAssertNotEqual(group.focused, ids[0])
        group.select(ids[0])
        XCTAssertTrue(group.isOnScreen(ids[0]))

        group.dock(ids[0])
        XCTAssertTrue(group.floats.isEmpty)
        XCTAssertTrue(group.panes.visible.contains(ids[0]))
        XCTAssertTrue(group.isValid(for: ids))
    }

    func testSelectingAWindowBringsItToFront() {
        var group = group()
        group.float(ids[1], docked: [ids[0], ids[2], ids[3]])
        group.float(ids[2], docked: [ids[0], ids[3]])
        group.select(ids[1])
        XCTAssertEqual(group.floats.map(\.id), [ids[2], ids[1]])
        XCTAssertNotEqual(group.floats[0].frame.origin, group.floats[1].frame.origin)
    }

    func testWindowsStayInsideTheStage() {
        let bounds = CGRect(origin: .zero, size: stage)
        let window = FloatingWindow(id: ids[0], order: 0)
        for moved in [
            window.moved(by: CGSize(width: 5000, height: 5000)), window.moved(by: CGSize(width: -5000, height: -5000)),
            window.resized(by: CGSize(width: 5000, height: 5000)), window.resized(by: CGSize(width: -900, height: -900)),
        ] {
            XCTAssertTrue(bounds.contains(moved.frame(in: stage)))
            XCTAssertGreaterThanOrEqual(moved.frame.width, FloatingWindow.minimumSize.width)
        }
        // Kéo quá mép rồi kéo ngược lại thì cửa sổ phải nhúc nhích ngay.
        let settled = window.moved(by: CGSize(width: 5000, height: 0)).settled(in: stage)
        let back = settled.moved(by: CGSize(width: -10, height: 0)).frame(in: stage)
        XCTAssertEqual(back.minX, settled.frame.minX - 10)
    }
}

final class SessionTests: XCTestCase {
    private var defaults: UserDefaults!

    override func setUp() {
        defaults = UserDefaults(suiteName: "session-tests")
        defaults.removePersistentDomain(forName: "session-tests")
    }

    func testOldSessionIsMigrated() throws {
        let id = UUID().uuidString
        let old = """
        {"tabs":[{"id":"\(id)","url":"https://vnexpress.net/","title":"Báo","isMuted":true,"isDesktop":false}],
         "panes":{"capacity":2,"visible":["\(id)"],"focused":"\(id)"},"focusedSoundOnly":false}
        """
        defaults.set(old, forKey: "session.v1")
        let session = try XCTUnwrap(SavedSession.load(from: defaults))
        XCTAssertEqual(session.tabs.first?.url?.host, "vnexpress.net")
        XCTAssertEqual(session.groups.first?.panes.capacity, 2)
        XCTAssertEqual(session.tabs.first?.groupID, session.groupID)
        XCTAssertFalse(session.focusedSoundOnly)
    }

    func testRemovingPrivateTabsKeepsTheSessionValid() throws {
        let ids = (0..<3).map { _ in UUID() }
        var panes = PaneArrangement(first: ids[0])
        panes.setCapacity(2, tabs: Array(ids[0..<2]))
        var group = TabGroup(name: "Thử", panes: panes)
        group.float(ids[2], docked: Array(ids[0..<2]))
        let tabs = ids.map {
            SavedSession.Tab(id: $0, url: nil, title: "", isMuted: false, isDesktop: false, groupID: group.id)
        }
        let session = SavedSession(tabs: tabs, groups: [group], groupID: group.id, focusedSoundOnly: true)
        for removed in [[ids[0]], [ids[2]], [ids[0], ids[1]], ids] {
            session.removing(Set(removed)).save(to: defaults)
            let loaded = try XCTUnwrap(SavedSession.load(from: defaults), "Bỏ \(removed.count) tab")
            XCTAssertFalse(loaded.tabs.contains { removed.contains($0.id) })
        }
    }
}

final class PageAddressTests: XCTestCase {
    func testTranslation() throws {
        let url = try XCTUnwrap(URL(string: "https://my-site.example.com/a?b=c"))
        let translated = try XCTUnwrap(url.translated(to: "vi"))
        XCTAssertEqual(translated.host, "my--site-example-com.translate.goog")
        XCTAssertTrue(translated.query?.hasPrefix("b=c&") == true)
        XCTAssertNil(translated.translated(to: "vi"))
    }

    func testExtensionStorePages() {
        func package(_ page: String) -> String? {
            ExtensionPackage.downloadURL(forStorePage: URL(string: page))?.absoluteString
        }
        XCTAssertEqual(
            package("https://addons.mozilla.org/vi/firefox/addon/ublock-origin/"),
            "https://addons.mozilla.org/firefox/downloads/latest/ublock-origin/latest.xpi"
        )
        let id = "ddkjiahejlhfcafbddmgiahcphecmpfh"
        XCTAssertTrue(package("https://chromewebstore.google.com/detail/ten/\(id)?hl=vi")?.contains(id) == true)
        XCTAssertNil(package("https://chromewebstore.google.com/?hl=vi"))
        XCTAssertNil(package("https://example.com/detail/\(id)"))
    }
}

@MainActor
final class SettingsTests: XCTestCase {
    func testMissingKeysUseDefaultsAndKeepTheRest() throws {
        let data = Data(#"{"searchEngine":"brave","tuongLai":1}"#.utf8)
        let values = try JSONDecoder().decode(AppSettings.Values.self, from: data)
        XCTAssertEqual(values.searchEngine, .brave)
        XCTAssertTrue(values.blocksAds)
        XCTAssertEqual(values.containers.count, 2)
    }

    func testSiteSettingsShareWwwAndDropDefaults() {
        var values = AppSettings.Values()
        var site = SiteSettings()
        site.blocksAds = false
        values.setSite(site, for: URL(string: "https://www.bao.vn/a"))
        XCTAssertFalse(values.blocksAds(on: URL(string: "https://bao.vn/")))
        XCTAssertTrue(values.blocksAds(on: URL(string: "https://khac.vn/")))
        values.setSite(SiteSettings(), for: URL(string: "https://bao.vn/"))
        XCTAssertTrue(values.sites.isEmpty)
    }

    func testDownloadsNeverOverwrite() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for expected in ["a.pdf", "a 2.pdf", "a 3.pdf"] {
            let file = Downloads.freeFile(named: "../a.pdf", in: folder)
            XCTAssertEqual(file.lastPathComponent, expected)
            XCTAssertEqual(file.deletingLastPathComponent().path, folder.path)
            try Data().write(to: file)
        }
    }
}

final class FilterListTests: XCTestCase {
    private func rules(_ text: String) throws -> [[String: [String: Any]]] {
        let json = try XCTUnwrap(FilterList.webKitRules(from: text)).json
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: [String: Any]]])
    }

    func testDomainRule() throws {
        let rule = try rules("||quangcao.vn^$third-party").first
        XCTAssertEqual(rule?["action"]?["type"] as? String, "block")
        XCTAssertEqual(rule?["trigger"]?["load-type"] as? [String], ["third-party"])
        let filter = try XCTUnwrap(rule?["trigger"]?["url-filter"] as? String)
        for (url, matches) in [
            "https://quangcao.vn/a.js": true, "https://cdn.quangcao.vn/a.js": true, "https://khongquangcao.vn/": false,
        ] {
            XCTAssertEqual(url.range(of: filter, options: .regularExpression) != nil, matches, url)
        }
    }

    func testExceptionsComeLastAndUnsupportedRulesAreDropped() throws {
        let rules = try rules("""
        [Adblock Plus 2.0]
        ! ghi chú
        @@||bao.vn/ads.js$script,domain=bao.vn
        /ads.js$script
        ##.quang-cao
        bao.vn##.rieng
        bao.vn#@#.quang-cao
        ||x.vn^$redirect=noop.js
        ##.a:has-text(b)
        /regex[0-9]/
        """)
        XCTAssertEqual(rules.count, 4)
        XCTAssertEqual(rules.last?["action"]?["type"] as? String, "ignore-previous-rules")
        XCTAssertEqual(rules.last?["trigger"]?["if-domain"] as? [String], ["*bao.vn"])
        XCTAssertEqual(rules.first?["trigger"]?["unless-domain"] as? [String], ["*bao.vn"])
    }
}
