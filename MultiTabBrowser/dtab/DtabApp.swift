import SwiftUI

@main
struct DtabApp: App {
    @StateObject private var store = BrowserStore()
    @Environment(\.scenePhase) private var scenePhase

    /// Khi chạy test, từng test tự bật phần nó cần.
    private let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    var body: some Scene {
        WindowGroup {
            BrowserView()
                .environmentObject(store)
                .task {
                    guard !isTesting else { return }
                    ContentBlocker.shared.start()
                    if #available(iOS 18.4, *) { await ExtensionHost.shared.attach(to: store) }
                }
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active {
                store.saveNow()
                Library.shared.saveNow()
            }
            if phase == .background { store.keepPlaying() }
        }
    }
}
