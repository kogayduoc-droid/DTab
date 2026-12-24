import SwiftUI
import XCTest
@testable import dtab

@MainActor
final class TemporaryShots: XCTestCase {
    func testShots() async throws {
        let defaults = UserDefaults(suiteName: "shots")!
        defaults.removePersistentDomain(forName: "shots")
        AppSettings.shared.values = AppSettings.Values()
        let store = BrowserStore(defaults: defaults)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        func show<V: View>(_ view: V) {
            window.rootViewController = UIHostingController(rootView: view.environmentObject(store))
            window.makeKeyAndVisible()
        }
        show(BrowserView())
        store.setPaneCount(2)
        let pages = ["https://vi.wikipedia.org/wiki/H%C3%A0_N%E1%BB%99i", "https://en.wikipedia.org/wiki/Hanoi"]
        for (tab, page) in zip(store.tabs, pages) { tab.load(URL(string: page)!) }
        store.newTab(url: URL(string: "https://vnexpress.net"), floating: true)
        try await shot("float", wait: 15)
        store.newTab(url: URL(string: "https://example.com"), profile: .incognito, floating: true)
        try await Task.sleep(nanoseconds: 5_000_000_000)
        store.minimize(store.focusedTab)
        store.setPaneCount(1)
        try await shot("bubble", wait: 4)
        store.newGroup(named: "Học tập")
        try await shot("start", wait: 3)
        show(NavigationStack { TabList(close: {}) })
        try await shot("tabs", wait: 2)
        show(SettingsView())
        try await shot("settings", wait: 2)
        show(SiteSettingsView(tab: store.tabs[0]))
        try await shot("site", wait: 2)
        show(LibraryView())
        try await shot("library", wait: 2)
        window.isHidden = true
        store.tabs.forEach { $0.shutDown() }
    }

    private func shot(_ name: String, wait: UInt64) async throws {
        try await Task.sleep(nanoseconds: wait * 1_000_000_000)
        try name.write(toFile: "/tmp/dtab-shot", atomically: true, encoding: .utf8)
        for _ in 0..<400 where FileManager.default.fileExists(atPath: "/tmp/dtab-shot") {
            try await Task.sleep(nanoseconds: 250_000_000)
        }
    }
}
