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
        for name in ["rectangle.inset.bottomright.filled", "pip", "rectangle.split.1x2", "square.on.square"] {
            print("REPORT symbol \(name) \(UIImage(systemName: name) != nil)")
        }
        show("")
        open("https://vi.wikipedia.org/wiki/H%C3%A0_N%E1%BB%99i")
        try await pause(10)
        store.newTab(url: URL(string: "https://vnexpress.net"))
        try await pause(12)
        store.newTab(url: URL(string: "https://example.com"))
        store.newTab(url: URL(string: "https://en.wikipedia.org/wiki/Hanoi"))
        try await pause(8)
        for tab in store.tabs {
            let start = Date()
            let ok = await withCheckedContinuation { done in tab.snapshot { done.resume(returning: $0 != nil) } }
            print("REPORT snapshot \(tab.displayTitle) \(ok) \(Date().timeIntervalSince(start))")
        }
        show("grid")
        try await shot("09-grid", wait: 5)
        store.setPaneCount(2)
        store.popUp()
        window.overrideUserInterfaceStyle = .dark
        show("more")
        try await shot("07-dark-pop", wait: 5)
        show("grid")
        try await shot("08-dark-grid", wait: 5)
        window.overrideUserInterfaceStyle = .light
        store.enlarge(store.focusedTab)
        show("search")
        try await shot("03-search", wait: 4)
        try await pause(2)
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
        for _ in 0..<480 where FileManager.default.fileExists(atPath: "/tmp/dtab-shot") {
            try await Task.sleep(nanoseconds: 250_000_000)
        }
    }
}
