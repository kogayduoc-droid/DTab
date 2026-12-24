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

    func testRealExtensions() async throws {
        guard #available(iOS 18.4, *) else { return }
        let defaults = UserDefaults(suiteName: "shots")!
        defaults.removePersistentDomain(forName: "shots")
        let store = BrowserStore(defaults: defaults)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: BrowserView().environmentObject(store))
        window.makeKeyAndVisible()
        let host = ExtensionHost.shared
        await host.attach(to: store)
        for page in [
            "https://chromewebstore.google.com/detail/dark-reader/eimadpbcbfnmbkopoojfekhnkhdbieeh",
            "https://chromewebstore.google.com/detail/ubol/ddkjiahejlhfcafbddmgiahcphecmpfh",
            "https://addons.mozilla.org/vi/firefox/addon/darkreader/",
            "https://addons.mozilla.org/vi/firefox/addon/ublock-origin/",
            "https://addons.mozilla.org/vi/firefox/addon/sponsorblock/",
        ] {
            do {
                let url = try XCTUnwrap(ExtensionPackage.downloadURL(forStorePage: URL(string: page)))
                let data = try await URLSession.shared.data(from: url).0
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
                try ExtensionPackage.unpack(data, to: folder)
                let package = try await host.load(folder)
                try host.activate(package, id: UUID().uuidString)
                try await Task.sleep(nanoseconds: 6_000_000_000)
                let tab = store.newTab(url: URL(string: "https://example.com"))
                try await Task.sleep(nanoseconds: 8_000_000_000)
                let look = try await tab.webView.evaluateJavaScript("getComputedStyle(document.body).backgroundColor + document.documentElement.outerHTML.slice(0, 200)") as? String
                let context = try XCTUnwrap(host.controller.extensionContexts.first)
                print("REPORT real \(page.suffix(40)): \(package.displayName ?? "") \(data.count)b look=\((look ?? "").replacingOccurrences(of: "\n", with: " ")) errors=\((context.errors + package.errors).map(\.localizedDescription))")
                try host.controller.unload(context)
            } catch {
                print("REPORT real \(page.suffix(40)) THROWS \(error)")
            }
        }
        window.isHidden = true
        store.tabs.forEach { $0.shutDown() }
    }

    private func shot(_ name: String, wait: UInt64) async throws {
        try await Task.sleep(nanoseconds: wait * 1_000_000_000)
        try name.write(toFile: "/tmp/dtab-shot", atomically: true, encoding: .utf8)
        for _ in 0..<160 where FileManager.default.fileExists(atPath: "/tmp/dtab-shot") {
            try await Task.sleep(nanoseconds: 250_000_000)
        }
    }
}
