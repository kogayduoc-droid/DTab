import SwiftUI
import XCTest
@testable import dtab

@MainActor
final class TemporaryShots: XCTestCase {
    private var store: BrowserStore!
    private var window: UIWindow!

    override func setUp() async throws {
        let defaults = UserDefaults(suiteName: "shots")!
        defaults.removePersistentDomain(forName: "shots")
        AppSettings.shared.values = AppSettings.Values()
        store = BrowserStore(defaults: defaults)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        window = UIWindow(windowScene: scene)
    }

    private func show(_ panel: String) {
        UserDefaults.standard.set(panel, forKey: "TEMP-panel")
        show(BrowserView())
    }

    private func show<V: View>(_ view: V) {
        window.rootViewController = UIHostingController(rootView: view.environmentObject(store))
        window.makeKeyAndVisible()
    }

    private func open(_ address: String) { store.focusedTab.load(URL(string: address)!) }

    func testPhone() async throws {
        show("")
        try await shot("01-start", wait: 2)
        open("https://vi.wikipedia.org/wiki/H%C3%A0_N%E1%BB%99i")
        try await shot("02-page", wait: 10)
        show("search")
        try await shot("03-search", wait: 3)
        show("more")
        try await shot("04-more", wait: 3)
        store.newTab(url: URL(string: "https://vnexpress.net"))
        try await pause(10)
        store.newTab(url: URL(string: "https://example.com"))
        store.newTab(url: URL(string: "https://en.wikipedia.org/wiki/Hanoi"))
        store.setPaneCount(2)
        show("")
        try await shot("05-split", wait: 8)
        store.popUp()
        try await shot("06-pop", wait: 5)
        window.overrideUserInterfaceStyle = .dark
        try await shot("07-dark-pop", wait: 2)
        show("grid")
        try await shot("08-dark-grid", wait: 4)
        window.overrideUserInterfaceStyle = .light
        store.enlarge(store.focusedTab)
        show("grid")
        try await shot("09-grid", wait: 4)
        store.setPaneCount(4)
        store.popUp()
        store.minimize(store.focusedTab)
        show("")
        try await shot("10-four", wait: 4)
        show(NavigationStack { TabList(close: {}).closable() })
        try await shot("11-list", wait: 2)
        show(SettingsView())
        try await shot("12-settings", wait: 2)
        store.setPaneCount(1)
        window.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { print("REPORT rotate \($0)") }
        show("more")
        try await shot("13-land", wait: 4)
        window.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))
        try await pause(2)
        finish()
    }

    func testPad() async throws {
        show("more")
        open("https://vi.wikipedia.org/wiki/H%C3%A0_N%E1%BB%99i")
        store.newTab(url: URL(string: "https://example.com"))
        store.setPaneCount(2)
        store.newTab(floating: true)
        try await shot("20-pad", wait: 12)
        store.closeWindow(store.focusedTab)
        show("grid")
        try await shot("21-pad-grid", wait: 4)
        finish()
    }

    private func finish() {
        UserDefaults.standard.removeObject(forKey: "TEMP-panel")
        window.isHidden = true
        store.tabs.forEach { $0.shutDown() }
    }

    private func pause(_ seconds: UInt64) async throws { try await Task.sleep(nanoseconds: seconds * 1_000_000_000) }

    private func shot(_ name: String, wait: UInt64) async throws {
        try await pause(wait)
        try name.write(toFile: "/tmp/dtab-shot", atomically: true, encoding: .utf8)
        for _ in 0..<160 where FileManager.default.fileExists(atPath: "/tmp/dtab-shot") {
            try await Task.sleep(nanoseconds: 250_000_000)
        }
    }
}
