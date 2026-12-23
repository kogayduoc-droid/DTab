import SwiftUI
import XCTest
@testable import DaTab

@MainActor
final class TempShots: XCTestCase {
    func testShots() async throws {
        let d = UserDefaults(suiteName: "shots")!
        d.removePersistentDomain(forName: "shots")
        let store = BrowserStore(defaults: d)
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first!
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: BrowserView().environmentObject(store))
        window.makeKeyAndVisible()
        store.setPaneCount(4)
        let urls = ["https://vi.wikipedia.org", "https://vnexpress.net", "https://m.youtube.com"]
        for (t, u) in zip(store.tabs, urls) { t.load(URL(string: u)!) }
        window.overrideUserInterfaceStyle = .dark
        try await Task.sleep(nanoseconds: 15_000_000_000)
        shot(window, "dark")
        window.overrideUserInterfaceStyle = .unspecified
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { print("REPORT geo \($0)") }
        store.setPaneCount(2)
        try await Task.sleep(nanoseconds: 5_000_000_000)
        shot(window, "land2")
        store.setPaneCount(6)
        try await Task.sleep(nanoseconds: 3_000_000_000)
        shot(window, "land6")
        scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))
        try await Task.sleep(nanoseconds: 2_000_000_000)
        window.isHidden = true
    }
    func shot(_ w: UIWindow, _ n: String) {
        let img = UIGraphicsImageRenderer(bounds: w.bounds).image { _ in w.drawHierarchy(in: w.bounds, afterScreenUpdates: true) }
        do { try img.pngData()!.write(to: URL(fileURLWithPath: "/tmp/\(n).png")) } catch { print("REPORT \(error)") }
    }
}
