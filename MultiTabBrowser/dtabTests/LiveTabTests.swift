import SwiftUI
import WebKit
import XCTest
@testable import dtab

/// Chạy webview thật trong cửa sổ thật để kiểm tra lời hứa chính của app: mọi tab đều chạy.
@MainActor
final class LiveTabTests: XCTestCase {
    private var window: UIWindow!
    private var store: BrowserStore!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: "tests")
        defaults.removePersistentDomain(forName: "tests")
        AppSettings.shared.values = AppSettings.Values()
        store = BrowserStore(defaults: defaults)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: BrowserView().environmentObject(store))
        window.makeKeyAndVisible()
        try await pause(1)
    }

    override func tearDown() async throws {
        store.tabs.forEach { $0.shutDown() }
        window.isHidden = true
        window = nil
    }

    func testAllTabsKeepRunningIncludingHiddenOnes() async throws {
        store.setPaneCount(4)
        store.newTab()
        store.newTab()
        XCTAssertEqual(store.tabs.count, 6)
        XCTAssertEqual(store.panes.visible.count, 4)

        for tab in store.tabs {
            try await loadPage("""
            <script>
              let ticks = 0, frames = 0;
              setInterval(() => ticks++, 100);
              (function next() { frames++; requestAnimationFrame(next); })();
            </script>
            """, in: tab)
        }
        try await pause(1)
        var before: [[Int]] = []
        for tab in store.tabs { before.append(try await counters(of: tab)) }
        try await pause(4)
        var lines: [String] = []
        for (index, tab) in store.tabs.enumerated() {
            let now = try await counters(of: tab)
            let ticks = now[0] - before[index][0], frames = now[1] - before[index][1]
            lines.append("\(store.isVisible(tab) ? "visible" : "hidden") ticks=\(ticks) frames=\(frames)")
            XCTAssertGreaterThan(ticks, 20, "Hẹn giờ của tab \(index) bị chậm hoặc dừng")
            XCTAssertGreaterThan(frames, 20, "Hoạt ảnh của tab \(index) bị dừng")
        }
        print("REPORT tabs: " + lines.joined(separator: "; "))
    }

    func testWebViewsSurviveLayoutChanges() async throws {
        let first = store.focusedTab
        try await loadPage("<script>window.marker = 7</script>", in: first)
        store.setPaneCount(4)
        try await pause(0.5)
        store.setPaneCount(1)
        store.newTab()
        try await pause(0.5)
        XCTAssertFalse(store.isVisible(first))
        XCTAssertNotNil(first.webView.window)
        let marker = try await first.webView.evaluateJavaScript("window.marker") as? Int
        XCTAssertEqual(marker, 7)
    }

    func testNarrowPanesLayOutPagesAtPhoneWidth() async throws {
        store.setPaneCount(4)
        try await pause(0.5)
        for tab in store.tabs {
            try await loadPage("<meta name=viewport content='width=device-width'><p>x</p>", in: tab)
            let width = try await tab.webView.evaluateJavaScript("innerWidth") as? Double
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(width), 300)
            let pane = try XCTUnwrap(tab.webView.superview)
            XCTAssertEqual(tab.webView.frame.width, pane.bounds.width, accuracy: 0.5)
            XCTAssertEqual(tab.webView.frame.height, pane.bounds.height, accuracy: 0.5)
        }
    }

    func testPlayingMediaInSeveralTabs() async throws {
        store.setPaneCount(4)
        store.setFocusedSoundOnly(true)
        for tab in store.tabs {
            try await loadPage("""
            <iframe srcdoc="<p>khung con</p>"></iframe>
            <script>
              const rate = 8000, size = rate * 20, view = new DataView(new ArrayBuffer(44 + size));
              const text = (at, s) => [...s].forEach((c, i) => view.setUint8(at + i, c.charCodeAt(0)));
              text(0, 'RIFF'); view.setUint32(4, 36 + size, true); text(8, 'WAVEfmt ');
              view.setUint32(16, 16, true); view.setUint16(20, 1, true); view.setUint16(22, 1, true);
              view.setUint32(24, rate, true); view.setUint32(28, rate, true); view.setUint16(32, 1, true);
              view.setUint16(34, 8, true); text(36, 'data'); view.setUint32(40, size, true);
              for (let i = 0; i < size; i++) view.setUint8(44 + i, 128 + 20 * Math.sin(i / 3));
              const audio = new Audio(URL.createObjectURL(new Blob([view.buffer], { type: 'audio/wav' })));
              audio.loop = true;
            </script>
            """, in: tab)
            _ = try await tab.webView.evaluateJavaScript("audio.play(); 1")
        }
        try await pause(2)
        print("REPORT focused-only: " + (try await mediaStates()))
        for tab in store.tabs {
            let state = try await tab.webView.evaluateJavaScript("[audio.paused, audio.muted]") as? [Bool]
            XCTAssertEqual(state, [false, tab.id != store.panes.focused])
        }

        // Chuyển sang ô khác: tiếng chuyển theo, không tab nào bị dừng.
        store.select(store.tabs[2])
        try await pause(2)
        print("REPORT after switch: " + (try await mediaStates()))
        for tab in store.tabs {
            let state = try await tab.webView.evaluateJavaScript("[audio.paused, audio.muted]") as? [Bool]
            XCTAssertEqual(state, [false, tab.id != store.panes.focused])
        }

        // Bật nghe tất cả: mọi tab cùng phát, cùng có tiếng.
        store.setFocusedSoundOnly(false)
        try await pause(2)
        print("REPORT all audible: " + (try await mediaStates()))
        for tab in store.tabs {
            let state = try await tab.webView.evaluateJavaScript("[audio.paused, audio.muted]") as? [Bool]
            XCTAssertEqual(state, [false, false])
        }

        // Rồi quay về chỉ nghe một tab.
        store.setFocusedSoundOnly(true)
        try await pause(2)
        print("REPORT back to focused-only: " + (try await mediaStates()))
        for tab in store.tabs {
            let state = try await tab.webView.evaluateJavaScript("[audio.paused, audio.muted]") as? [Bool]
            XCTAssertEqual(state, [false, tab.id != store.panes.focused])
        }
    }

    func testMuteReachesIframes() async throws {
        let tab = store.focusedTab
        try await loadPage("<iframe srcdoc=\"<video id=v></video>\"></iframe>", in: tab)
        try await pause(0.5)
        store.toggleMute(tab)
        try await pause(0.5)
        let read = "document.querySelector('iframe').contentDocument.getElementById('v').muted"
        var muted = try await tab.webView.evaluateJavaScript(read) as? Bool
        XCTAssertEqual(muted, true)
        store.toggleMute(tab)
        try await pause(0.5)
        muted = try await tab.webView.evaluateJavaScript(read) as? Bool
        XCTAssertEqual(muted, false)
    }

    func testPopupOpensAndClosesAsTab() async throws {
        let opener = store.focusedTab
        try await loadPage("<p>mở</p>", in: opener)
        _ = try await opener.webView.evaluateJavaScript("window.child = window.open('about:blank'); 1")
        try await pause(1)
        XCTAssertEqual(store.tabs.count, 2)
        XCTAssertNotEqual(store.focusedTab.id, opener.id)
        _ = try await opener.webView.evaluateJavaScript("window.child.close(); 1")
        try await pause(1)
        XCTAssertEqual(store.tabs.map(\.id), [opener.id])
    }

    func testFailureIsShownAndSessionIsRestored() async throws {
        store.setPaneCount(2)
        store.focusedTab.load(try XCTUnwrap(URL(string: "http://localhost:59999/")))
        for _ in 0..<120 where store.focusedTab.failure == nil { try await pause(0.25) }
        XCTAssertNotNil(store.focusedTab.failure)
        XCTAssertEqual(store.focusedTab.url?.absoluteString, "http://localhost:59999/")

        store.saveNow()
        let restored = BrowserStore(defaults: defaults)
        XCTAssertEqual(restored.tabs.map(\.id), store.tabs.map(\.id))
        XCTAssertEqual(restored.panes, store.panes)
        XCTAssertEqual(restored.focusedTab.url, store.focusedTab.url)
    }

    func testClosingTabReleasesItsWebView() async throws {
        weak var tab: BrowserTab?
        weak var webView: WKWebView?
        tab = store.newTab()
        webView = tab?.webView
        try await loadPage("<p>x</p>", in: try XCTUnwrap(tab))
        store.close(try XCTUnwrap(tab))
        for _ in 0..<20 where tab != nil || webView != nil { try await pause(0.25) }
        XCTAssertNil(tab)
        XCTAssertNil(webView)
    }

    // MARK: Cửa sổ nổi

    func testFloatingWindowKeepsThePageAndKeepsRunning() async throws {
        let tab = store.focusedTab
        try await loadPage("<script>window.marker = 7; let ticks = 0, frames = 0; setInterval(() => ticks++, 100); "
            + "(function next() { frames++; requestAnimationFrame(next); })();</script>", in: tab)
        store.float(tab)
        try await pause(0.5)
        XCTAssertEqual(store.tabs.count, 2, "Ô vừa trống phải có tab khác lấp vào")
        XCTAssertEqual(store.focusedTab.id, tab.id)
        let pane = try XCTUnwrap(tab.webView.superview)
        var window = try XCTUnwrap(store.group.floats.first)
        let width = window.frame.width
        XCTAssertEqual(pane.bounds.width, width, accuracy: 0.5)

        window = window.resized(by: CGSize(width: 40, height: 0)).moved(by: CGSize(width: -30, height: 50))
        store.moveWindow(window)
        try await pause(0.5)
        XCTAssertEqual(pane.bounds.width, width + 40, accuracy: 0.5)

        store.minimize(tab)
        try await pause(0.5)
        let before = try await counters(of: tab)
        try await pause(2)
        let after = try await counters(of: tab)
        XCTAssertGreaterThan(after[0] - before[0], 10, "Tab trong bong bóng phải chạy tiếp")
        XCTAssertGreaterThan(after[1] - before[1], 10)

        store.saveNow()
        XCTAssertEqual(BrowserStore(defaults: defaults).group, store.group)

        store.select(tab)
        store.dock(tab)
        try await pause(0.5)
        XCTAssertEqual(store.tabs.map(\.id), [tab.id], "Tab trống lấp chỗ phải tự biến mất")
        let marker = try await tab.webView.evaluateJavaScript("window.marker") as? Int
        XCTAssertEqual(marker, 7)
    }

    /// "Tab nổi", "Đổi tab", "Mở lớn" và nút đóng cửa sổ.
    func testPeekingAtHiddenTabs() async throws {
        let first = store.focusedTab
        try await loadPage("<p>một</p>", in: first)
        store.popUp()
        let blank = store.focusedTab
        XCTAssertTrue(blank.isBlank && store.group.isFloating(blank.id), "Không có tab ẩn thì nổi một tab mới")
        store.closeWindow(blank)
        XCTAssertEqual(store.tabs.count, 1, "Cửa sổ trống đóng là mất luôn")

        let second = store.newTab()
        try await loadPage("<p>hai</p>", in: second)
        let third = store.newTab()
        try await loadPage("<p>ba</p>", in: third)
        store.popUp()
        XCTAssertTrue(store.group.isFloating(first.id), "Đi vòng về tab đầu")
        XCTAssertTrue(store.isVisible(third), "Trang đang xem vẫn còn đó")

        let frame = store.group.floats[0].frame
        store.swap(first)
        XCTAssertEqual(store.group.floats.map(\.id), [second.id])
        XCTAssertEqual(store.group.floats[0].frame, frame)
        store.closeWindow(second)
        XCTAssertTrue(store.group.floats.isEmpty)
        XCTAssertEqual(store.tabs.count, 3, "Đóng cửa sổ không đóng tab")

        store.setPaneCount(2)
        store.popUp()
        let floating = store.focusedTab
        store.enlarge(floating)
        XCTAssertEqual(store.panes.visible, [floating.id])
        XCTAssertTrue(store.group.floats.isEmpty)
    }

    func testHiddenTabsHaveSnapshots() async throws {
        let tab = store.focusedTab
        try await loadPage("<body style='background:red'>", in: tab)
        store.newTab()
        try await pause(0.5)
        let image: UIImage? = await withCheckedContinuation { done in tab.snapshot { done.resume(returning: $0) } }
        XCTAssertGreaterThan(try XCTUnwrap(image).size.width, 0)
    }

    func testPopupWithASizeFloats() async throws {
        let opener = store.focusedTab
        try await loadPage("<p>mở</p>", in: opener)
        _ = try await opener.webView.evaluateJavaScript("window.open('about:blank', 'x', 'width=300,height=300'); 1")
        try await pause(1)
        XCTAssertEqual(store.group.floats.map(\.id), [store.focusedTab.id])
        XCTAssertNotEqual(store.focusedTab.id, opener.id)
        store.close(store.focusedTab)
        XCTAssertEqual(store.tabs.map(\.id), [opener.id])
    }

    func testGroupsSwitchAndClose() async throws {
        let first = store.focusedTab
        store.newGroup(named: "Học")
        let second = store.focusedTab
        XCTAssertEqual(store.groupTabs.map(\.id), [second.id])
        XCTAssertFalse(store.isVisible(first))
        try await pause(0.3)
        XCTAssertNotNil(first.webView.window, "Tab ở nhóm khác vẫn phải chạy")
        store.move(first, to: store.groupID)
        XCTAssertEqual(store.focusedTab.id, first.id)
        XCTAssertEqual(store.groups.count, 2)
        store.closeGroup(store.groupID)
        XCTAssertEqual(store.groups.map(\.name), ["Chính"])
        XCTAssertEqual(store.tabs.count, 1)
    }

    // MARK: Riêng tư và vùng tách biệt

    func testPrivateTabsAndContainersHaveTheirOwnCookies() async throws {
        let container = try XCTUnwrap(AppSettings.shared.values.containers.first)
        let tabs = [
            store.focusedTab, store.newTab(profile: .incognito), store.newTab(profile: .container(container.id)),
        ]
        let name = "c" + UUID().uuidString.prefix(8)
        for (index, tab) in tabs.enumerated() {
            try await loadPage("<p>x</p>", in: tab)
            _ = try await tab.webView.evaluateJavaScript("document.cookie = '\(name)=\(index)'; 1")
        }
        try await pause(0.5)
        for (index, tab) in tabs.enumerated() {
            let cookies = try await tab.webView.evaluateJavaScript("document.cookie") as? String
            XCTAssertTrue(cookies?.contains("\(name)=\(index)") == true, "Tab \(index): \(cookies ?? "")")
        }
        store.saveNow()
        let restored = BrowserStore(defaults: defaults)
        XCTAssertEqual(restored.tabs.count, 2)
        XCTAssertFalse(restored.tabs.contains(where: \.isPrivate))
        XCTAssertTrue(restored.tabs.contains { $0.profile == .container(container.id) })
    }

    // MARK: Chặn quảng cáo, hiển thị, chế độ đọc

    func testBlockingFollowsSettings() async throws {
        let converted = try XCTUnwrap(FilterList.webKitRules(from: "##.quang-cao"))
        let compiled = try await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "test", encodedContentRuleList: converted.json
        )
        let list = try XCTUnwrap(compiled)
        let tab = store.focusedTab
        let page = "<div class=quang-cao>QC</div>"
        let isHidden = "getComputedStyle(document.querySelector('.quang-cao')).display === 'none'"

        ContentBlocker.shared.useForTesting(list)
        try await loadPage(page, in: tab)
        var hidden = try await tab.webView.evaluateJavaScript(isHidden) as? Bool
        XCTAssertEqual(hidden, true)

        AppSettings.shared.values.blocksAds = false
        try await loadPage(page, in: tab)
        hidden = try await tab.webView.evaluateJavaScript(isHidden) as? Bool
        XCTAssertEqual(hidden, false)
    }

    /// Danh sách thật, tải từ mạng: chỉ một luật sai cú pháp là WebKit từ chối cả danh sách.
    func testRealFilterListsCompile() async throws {
        await ContentBlocker.shared.update()
        for source in ContentBlocker.sources {
            let status = try XCTUnwrap(ContentBlocker.shared.status[source.id])
            print("REPORT \(source.id): \(status)")
            guard case .ready(let rules, _) = status else { XCTFail("\(source.id): \(status)"); continue }
            XCTAssertGreaterThan(rules, 100)
        }
        let tab = store.focusedTab
        try await loadPage("<div class='AdSense' style='height:50px'>QC</div><p>Nội dung</p>", in: tab)
        let hidden = try await tab.webView.evaluateJavaScript(
            "[...document.querySelectorAll('div, p')].map((node) => node.offsetHeight === 0)"
        ) as? [Bool]
        XCTAssertEqual(hidden, [true, false])
    }

    func testDarkModeAndSiteStyleApplyLive() async throws {
        let tab = store.focusedTab
        try await loadPage("<p>x</p>", in: tab)
        _ = try await tab.webView.evaluateJavaScript("history.replaceState(null, '', '/bai')" + "; 1")
        try await pause(0.3)
        AppSettings.shared.values.darkensPages = true
        var site = SiteSettings()
        site.css = "p { letter-spacing: 3px }"
        AppSettings.shared.values.setSite(site, for: URL(string: "https://test.example/"))
        try await pause(0.5)
        let read = "[getComputedStyle(document.documentElement).filter !== 'none', "
            + "getComputedStyle(document.querySelector('p')).letterSpacing === '3px']"
        var state = try await tab.webView.evaluateJavaScript(read) as? [Bool]
        XCTAssertEqual(state, [true, true])

        // Trang vốn đã tối thì không bị đảo màu.
        try await loadPage("<body style='background: #111'><p>x</p>", in: tab)
        try await pause(0.3)
        state = try await tab.webView.evaluateJavaScript(read) as? [Bool]
        XCTAssertEqual(state, [false, true])
    }

    func testReaderFindsTheArticle() async throws {
        let paragraph = "<p>" + String(repeating: "Đây là một câu khá dài trong bài viết, có đủ dấu phẩy. ", count: 12) + "</p>"
        let tab = store.focusedTab
        try await loadPage(
            "<nav><a href=/>Trang chủ</a></nav><article><h1>Tiêu đề</h1>"
                + String(repeating: paragraph, count: 5) + "</article><footer>Chân trang</footer>", in: tab
        )
        let article = await withCheckedContinuation { continuation in
            ReaderArticle.extract(from: tab.webView) { continuation.resume(returning: $0) }
        }
        let html = try XCTUnwrap(article).html(textSize: 19)
        XCTAssertTrue(html.contains("Đây là một câu"))
        XCTAssertFalse(html.contains("Chân trang"))
    }

    func testHistoryIsRecordedExceptInPrivateTabs() async throws {
        Library.shared.removeAll(in: .history)
        try await loadPage("<p>x</p>", in: store.focusedTab)
        try await pause(1.5)
        XCTAssertEqual(Library.shared[.history].map(\.url.host), ["test.example"])
        XCTAssertEqual(Library.shared.suggestions(for: "test exam").count, 1)
        Library.shared.removeAll(in: .history)
        try await loadPage("<p>x</p>", in: store.newTab(profile: .incognito))
        try await pause(1.5)
        XCTAssertTrue(Library.shared[.history].isEmpty)
    }

    func testLinkMenuIsConnected() {
        let selector = NSSelectorFromString("webView:contextMenuConfigurationForElement:completionHandler:")
        XCTAssertTrue(store.focusedTab.responds(to: selector))
    }

    // MARK: Tiện ích

    /// Content script của tiện ích hỏi phần nền số tab đang mở. Hai bản chỉ khác cách khai báo phần nền.
    func testChromeExtensionRuns() async throws { try await runExtension(Self.chromeExtension, id: "a") }
    func testFirefoxExtensionRuns() async throws { try await runExtension(Self.firefoxExtension, id: "b") }

    private func runExtension(_ source: String, id: String) async throws {
        guard #available(iOS 18.4, *) else { throw XCTSkip("Cần iOS 18.4") }
        let zip = try XCTUnwrap(Data(base64Encoded: source))
        let header = Data([0x43, 0x72, 0x32, 0x34, 3, 0, 0, 0, 5, 0, 0, 0, 1, 2, 3, 4, 5])
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try ExtensionPackage.unpack(header + zip, to: folder)

        let host = ExtensionHost.shared
        await host.attach(to: store)
        let package = try await host.load(folder)
        XCTAssertEqual(package.displayName, "Thử")
        try host.activate(package, id: id)
        let tab = store.newTab()
        store.newTab(profile: .incognito)
        try await loadPage("<p>x</p>", in: tab)
        var state: [String?]?
        for _ in 0..<40 {
            try await pause(0.25)
            state = try await tab.webView.evaluateJavaScript(
                "[document.documentElement.dataset.extension ?? '', document.documentElement.dataset.tabs ?? '']"
            ) as? [String]
            if state?.last != "" { break }
        }
        let context = try XCTUnwrap(host.controller.extensionContexts.first)
        try host.controller.unload(context)
        XCTAssertEqual(state, ["on", "2"], "Tiện ích phải thấy hai tab thường, không thấy tab riêng tư")
    }

    private static let chromeExtension = """
    UEsDBBQAAAAIADlImF3fGta+swAAABUBAAANAAAAbWFuaWZlc3QuanNvbmWPMQ6DMAxFr1J5RBUUVV0Ye4ZuLUIhGAiQBMWGDhF3bwJDpXaznp
    /8vz1oYVSLxNWKjpQ1UJyu5xMYoTGM8OhfS47YQGBfA/L0EsmMTiuKkAJ9ArF1osO4YlETlGHobTj+KyZFliVZsgu1kGPn7GKasPJA6FYlsXpb
    N6KLYXWXDgRbUIXko4CHBluxTFyx4mlveo9FxU3vorSG0XBF0qmZ90wfXmXZ43+B4UAyppRbuX0AUEsDBBQAAAAIADlImF1vFvUjaAAAAHoAAA
    AFAAAAYmcuanMli1EKg0AMBa+SzyxILrC0J2gPsdWHK2hsk+yHiHfXtl8Dw0xfbV0g1jSmi6s+4V5GSBmGx+QBhTEvHXlHhve8Jbrdaaf+/0V5
    uXwabOP9SBIVyvEtfi2HzNAxakr5MtFMKawh05HyCVBLAwQUAAAACAA5SJhdDqXukNkAAAB7AQAABAAAAGMuanONUL1qAzEM3u8p1OlkUo5AR9
    fdOhYK6Qu4ti4xJDLYMkko9+5V7e7tYllC359iDu1CLEv8/byeafRefCVZ6CbENWUGB3Pm2U7o650DoAH3Al8TwJoL4JkEku7srZZnePqpu53p
    CwAhcxV9G4vu+KtP2p1KvtBSdJa0VuL4RrX6I+F8m80SvIQTIg0diH86LUWNODhISXxUnIXN2C6fVsAh/uAcNI60JqZo/kMr/rMqa4dbKCStsD
    J33hGE6QrvmiVVQoyZh2PFfmiu3KTPHvUke9P9bNNm0NhvUEsBAhQDFAAAAAgAOUiYXd8a1r6zAAAAFQEAAA0AAAAAAAAAAAAAAIABAAAAAG1h
    bmlmZXN0Lmpzb25QSwECFAMUAAAACAA5SJhdbxb1I2gAAAB6AAAABQAAAAAAAAAAAAAAgAHeAAAAYmcuanNQSwECFAMUAAAACAA5SJhdDqXukN
    kAAAB7AQAABAAAAAAAAAAAAAAAgAFpAQAAYy5qc1BLBQYAAAAAAwADAKAAAABkAgAAAAA=
    """.replacingOccurrences(of: "\n", with: "")

    private static let firefoxExtension = """
    UEsDBBQAAAAIADlImF2t99sAqQAAABABAAANAAAAbWFuaWZlc3QuanNvbmWPwQ6CMAyGX4X0SAxIjBePPoM3JWSMAkO2ka14WXh3O3bQ6K35+u
    X/2wBaGNWjp+aFzitr4JKdDhkYoZFHuI2PtULsgNnHgKo4RrKg08pH6JnewZN1YsC4ItF6qHkYLYf/ivmlLPMy34VWyOfg7Go6XgXw0qmFktYO
    xcQpG1tCUuoO0GEv1pkaUjTvR17jjeKsIYrSGkJDzVdO4C9JjvjfPSUkU029vQFQSwMEFAAAAAgAOUiYXW8W9SNoAAAAegAAAAUAAABiZy5qcy
    WLUQqDQAwFr5LPLEgusLQnaA+x1YcraGyT7IeId9e2XwPDTF9tXSDWNKaLqz7hXkZIGYbH5AGFMS8deUeG97wlut1pp/7/RXm5fBps4/1IEhXK
    8S1+LYfM0DFqSvky0UwprCHTkfIJUEsDBBQAAAAIADlImF0Ope6Q2QAAAHsBAAAEAAAAYy5qc41QvWoDMQze7ynU6WRSjkBH1906FgrpC7i2Lj
    EkMtgySSj37lXt7u1iWULfn2IO7UIsS/z9vJ5p9F58JVnoJsQ1ZQYHc+bZTujrnQOgAfcCXxPAmgvgmQSS7uytlmd4+qm7nekLACFzFX0bi+74
    q0/anUq+0FJ0lrRW4vhGtfoj4XybzRK8hBMiDR2IfzotRY04OEhJfFSchc3YLp9WwCH+4Bw0jrQmpmj+Qyv+syprh1soJK2wMnfeEYTpCu+aJV
    VCjJmHY8V+aK7cpM8e9SR70/1s02bQ2G9QSwECFAMUAAAACAA5SJhdrffbAKkAAAAQAQAADQAAAAAAAAAAAAAAgAEAAAAAbWFuaWZlc3QuanNv
    blBLAQIUAxQAAAAIADlImF1vFvUjaAAAAHoAAAAFAAAAAAAAAAAAAACAAdQAAABiZy5qc1BLAQIUAxQAAAAIADlImF0Ope6Q2QAAAHsBAAAEAA
    AAAAAAAAAAAACAAV8BAABjLmpzUEsFBgAAAAADAAMAoAAAAFoCAAAAAA==
    """.replacingOccurrences(of: "\n", with: "")

    // MARK: Trợ giúp

    private func pause(_ seconds: Double) async throws {
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    private func loadPage(_ html: String, in tab: BrowserTab) async throws {
        tab.webView.loadHTMLString("<!doctype html><title>t</title>" + html, baseURL: URL(string: "https://test.example/"))
        for _ in 0..<100 {
            try await pause(0.1)
            let title = try? await tab.webView.evaluateJavaScript("document.readyState + document.title") as? String
            if title == "completet" { return }
        }
        XCTFail("Trang thử không tải xong")
    }

    private func counters(of tab: BrowserTab) async throws -> [Int] {
        let values = try await tab.webView.evaluateJavaScript("[ticks, frames]") as? [Int]
        return try XCTUnwrap(values)
    }

    private func mediaStates() async throws -> String {
        var parts: [String] = []
        for tab in store.tabs {
            let state = try await tab.webView.evaluateJavaScript(
                "`${audio.paused ? 'paused' : 'playing'}/${audio.muted ? 'muted' : 'audible'}@${audio.currentTime.toFixed(1)}`"
            ) as? String
            parts.append(state ?? "?")
        }
        return parts.joined(separator: ", ")
    }
}
