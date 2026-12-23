import SwiftUI
import WebKit
import XCTest
@testable import DaTab

/// Chạy webview thật trong cửa sổ thật để kiểm tra lời hứa chính của app: mọi tab đều chạy.
@MainActor
final class LiveTabTests: XCTestCase {
    private var window: UIWindow!
    private var store: BrowserStore!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: "tests")
        defaults.removePersistentDomain(forName: "tests")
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
