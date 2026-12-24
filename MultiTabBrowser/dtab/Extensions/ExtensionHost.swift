import Combine
import UIKit
import WebKit

/// Cài và chạy tiện ích Chrome/Firefox bằng bộ máy tiện ích có sẵn của WebKit.
@available(iOS 18.4, *)
@MainActor
final class ExtensionHost: NSObject, ObservableObject {
    struct Installed: Codable, Identifiable {
        var id: String
        var name: String
        var version: String
        var isEnabled = true
    }

    /// Đối tượng lỗi của WebKit cho tiện ích bị hỏng trên iOS 18: chỉ đọc nội dung là app văng.
    /// Vì vậy không bao giờ chuyển tiếp nó, mà dùng lỗi này.
    struct Unsupported: LocalizedError {
        var errorDescription: String? { "Tiện ích này không hợp lệ hoặc dùng tính năng iOS chưa hỗ trợ." }
    }

    static let shared = ExtensionHost(folder: URL.applicationSupportDirectory.appendingPathComponent("Extensions"))

    let controller = WKWebExtensionController()
    @Published private(set) var installed: [Installed] = []
    private(set) weak var store: BrowserStore?
    private(set) lazy var window = ExtensionWindow(host: self)

    private weak var lastActive: BrowserTab?
    private let folder: URL
    private var contexts: [String: WKWebExtensionContext] = [:]
    private var index: URL { folder.appendingPathComponent("index.json") }

    init(folder: URL) {
        self.folder = folder
        super.init()
        controller.delegate = self
        installed = (try? Data(contentsOf: index))
            .flatMap { try? JSONDecoder().decode([Installed].self, from: $0) } ?? []
    }

    /// Gọi một lần khi app mở: báo cho WebKit các tab đang có rồi nạp tiện ích.
    func attach(to store: BrowserStore) async {
        self.store = store
        controller.didOpenWindow(window)
        controller.didFocusWindow(window)
        openTabs.forEach { controller.didOpenTab($0) }
        for item in installed where item.isEnabled {
            guard let package = try? await load(folder.appendingPathComponent(item.id, isDirectory: true)) else { continue }
            try? activate(package, id: item.id)
        }
    }

    // MARK: Theo dõi tab

    /// Tiện ích không được biết tới tab riêng tư.
    var openTabs: [BrowserTab] { store?.tabs.filter { !$0.isPrivate } ?? [] }

    /// Khi người dùng ở tab riêng tư thì là tab thường dùng gần nhất. Không được để trống,
    /// vì iOS 18 khi đó coi như cửa sổ không có tab nào.
    var activeTab: BrowserTab? {
        if let tab = store?.focusedTab, !tab.isPrivate { return tab }
        return openTabs.first { $0 === lastActive } ?? openTabs.first
    }

    func didOpen(_ tab: BrowserTab) {
        if !tab.isPrivate { controller.didOpenTab(tab) }
    }

    func didClose(_ tab: BrowserTab) {
        if !tab.isPrivate { controller.__didClose(tab, windowIsClosing: false) }
    }

    func didActivate(_ tab: BrowserTab, previous: BrowserTab?) {
        guard !tab.isPrivate else { return }
        lastActive = tab
        controller.__didActivate(tab, previousActiveTab: previous?.isPrivate == true ? nil : previous)
    }

    func didChange(_ tab: BrowserTab) {
        if !tab.isPrivate { controller.didChangeTabProperties([.title, .URL, .loading], for: tab) }
    }

    // MARK: Cài đặt

    /// Hỏi người dùng rồi cài. Lỗi được hiện thành hộp thoại.
    func install(from source: URL, over webView: WKWebView) async {
        do {
            let data: Data
            if source.isFileURL {
                let isScoped = source.startAccessingSecurityScopedResource()
                defer { if isScoped { source.stopAccessingSecurityScopedResource() } }
                data = try Data(contentsOf: source)
            } else {
                data = try await URLSession.shared.data(from: source).0
            }
            let temporary = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
            defer { try? FileManager.default.removeItem(at: temporary) }
            try ExtensionPackage.unpack(data, to: temporary)
            let package = try await load(temporary)

            let name = package.displayName ?? "Tiện ích"
            let isAccepted = await withCheckedContinuation { continuation in
                Dialogs.shared.confirm(
                    title: "Cài “\(name)”?", message: Self.summary(of: package), accept: "Cài", from: webView
                ) { continuation.resume(returning: $0) }
            }
            guard isAccepted else { return }

            let previous = installed.first { $0.name == name }
            let id = previous?.id ?? UUID().uuidString
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let home = folder.appendingPathComponent(id, isDirectory: true)
            deactivate(id)
            try? FileManager.default.removeItem(at: home)
            try FileManager.default.moveItem(at: temporary, to: home)
            try activate(try await load(home), id: id)
            let item = Installed(id: id, name: name, version: package.displayVersion ?? "")
            installed = installed.filter { $0.id != id } + [item]
            saveIndex()
            Dialogs.shared.alert(
                title: "Đã cài “\(name)”", message: "Tải lại trang đang mở để tiện ích có tác dụng.", from: webView
            ) {}
        } catch {
            Dialogs.shared.alert(
                title: "Không cài được tiện ích", message: error.localizedDescription, from: webView
            ) {}
        }
    }

    func setEnabled(_ isEnabled: Bool, _ item: Installed) async {
        guard let position = installed.firstIndex(where: { $0.id == item.id }) else { return }
        installed[position].isEnabled = isEnabled
        saveIndex()
        if !isEnabled {
            deactivate(item.id)
        } else if let package = try? await load(folder.appendingPathComponent(item.id, isDirectory: true)) {
            try? activate(package, id: item.id)
        }
    }

    func uninstall(_ item: Installed) {
        deactivate(item.id)
        installed.removeAll { $0.id == item.id }
        saveIndex()
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(item.id, isDirectory: true))
    }

    /// Chỉ các tiện ích có nút bấm.
    func actions(for tab: BrowserTab) -> [(id: String, name: String, action: WKWebExtension.Action)] {
        installed.compactMap { item in
            guard let action = contexts[item.id]?.action(for: tab), action.isEnabled else { return nil }
            return (item.id, action.label.isEmpty ? item.name : action.label, action)
        }
    }

    func performAction(_ id: String, in tab: BrowserTab) {
        contexts[id]?.performAction(for: tab)
    }

    func options(for item: Installed) -> URL? { contexts[item.id]?.optionsPageURL }

    /// Trang của chính tiện ích cần cấu hình webview riêng.
    func configuration(for url: URL) -> WKWebViewConfiguration? {
        controller.extensionContext(for: url)?.webViewConfiguration
    }

    // MARK: Nội bộ

    func load(_ package: URL) async throws -> WKWebExtension {
        // Hàm gốc, vì cùng lý do với `PageScripts.runInAllFrames`.
        try await withCheckedThrowingContinuation { continuation in
            WKWebExtension.__extension(withResourceBaseURL: package) { result, _ in
                if let result {
                    continuation.resume(returning: result)
                } else {
                    continuation.resume(throwing: Unsupported())
                }
            }
        }
    }

    /// Người dùng đã đồng ý các quyền này lúc cài.
    func activate(_ package: WKWebExtension, id: String) throws {
        let context = WKWebExtensionContext(for: package)
        context.uniqueIdentifier = id
        for permission in package.requestedPermissions {
            context.setPermissionStatus(.grantedExplicitly, for: permission)
        }
        for pattern in package.allRequestedMatchPatterns {
            context.setPermissionStatus(.grantedExplicitly, for: pattern)
        }
        do { try controller.load(context) } catch { throw Unsupported() }
        contexts[id] = context
        if package.hasBackgroundContent { context.loadBackgroundContent { _ in } }
    }

    private func deactivate(_ id: String) {
        guard let context = contexts.removeValue(forKey: id) else { return }
        try? controller.unload(context)
    }

    private func saveIndex() {
        try? JSONEncoder().encode(installed).write(to: index, options: .atomic)
    }

    private static func summary(of package: WKWebExtension) -> String {
        var lines = [package.displayDescription ?? ""]
        let patterns = package.allRequestedMatchPatterns
        if patterns.contains(where: { $0.matchesAllHosts || $0.matchesAllURLs }) {
            lines.append("Tiện ích này đọc và sửa được nội dung của MỌI trang web bạn mở, kể cả trang đã đăng nhập.")
        } else if !patterns.isEmpty {
            let hosts = Set(patterns.compactMap(\.host)).sorted().prefix(6).joined(separator: ", ")
            lines.append("Đọc và sửa được nội dung ở: \(hosts)")
        }
        let permissions = package.requestedPermissions.map(\.rawValue).sorted().joined(separator: ", ")
        if !permissions.isEmpty { lines.append("Quyền khác: \(permissions)") }
        lines.append("Chỉ cài tiện ích bạn tin tưởng.")
        return lines.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}

// MARK: - Yêu cầu từ tiện ích

@available(iOS 18.4, *)
extension ExtensionHost: WKWebExtensionControllerDelegate {
    func webExtensionController(
        _ controller: WKWebExtensionController, openWindowsFor context: WKWebExtensionContext
    ) -> [any WKWebExtensionWindow] { [window] }

    func webExtensionController(
        _ controller: WKWebExtensionController, focusedWindowFor context: WKWebExtensionContext
    ) -> (any WKWebExtensionWindow)? { window }

    func webExtensionController(
        _ controller: WKWebExtensionController,
        openNewTabUsing configuration: WKWebExtension.TabConfiguration,
        for context: WKWebExtensionContext,
        completionHandler: @escaping ((any WKWebExtensionTab)?, (any Error)?) -> Void
    ) {
        completionHandler(store?.newTab(url: configuration.url, inBackground: !configuration.shouldBeActive), nil)
    }

    func webExtensionController(
        _ controller: WKWebExtensionController,
        openOptionsPageFor context: WKWebExtensionContext,
        completionHandler: @escaping ((any Error)?) -> Void
    ) {
        if let url = context.optionsPageURL { store?.newTab(url: url) }
        completionHandler(nil)
    }

    func webExtensionController(
        _ controller: WKWebExtensionController,
        promptForPermissions permissions: Set<WKWebExtension.Permission>,
        in tab: (any WKWebExtensionTab)?,
        for context: WKWebExtensionContext,
        completionHandler: @escaping (Set<WKWebExtension.Permission>, Date?) -> Void
    ) {
        ask(context, "Quyền: " + permissions.map(\.rawValue).sorted().joined(separator: ", ")) {
            completionHandler($0 ? permissions : [], nil)
        }
    }

    func webExtensionController(
        _ controller: WKWebExtensionController,
        promptForPermissionToAccess urls: Set<URL>,
        in tab: (any WKWebExtensionTab)?,
        for context: WKWebExtensionContext,
        completionHandler: @escaping (Set<URL>, Date?) -> Void
    ) {
        ask(context, "Đọc và sửa: " + Set(urls.compactMap(\.host)).sorted().joined(separator: ", ")) {
            completionHandler($0 ? urls : [], nil)
        }
    }

    func webExtensionController(
        _ controller: WKWebExtensionController,
        promptForPermissionMatchPatterns patterns: Set<WKWebExtension.MatchPattern>,
        in tab: (any WKWebExtensionTab)?,
        for context: WKWebExtensionContext,
        completionHandler: @escaping (Set<WKWebExtension.MatchPattern>, Date?) -> Void
    ) {
        ask(context, "Đọc và sửa: " + patterns.map(\.string).sorted().joined(separator: ", ")) {
            completionHandler($0 ? patterns : [], nil)
        }
    }

    func webExtensionController(
        _ controller: WKWebExtensionController,
        presentActionPopup action: WKWebExtension.Action,
        for context: WKWebExtensionContext,
        completionHandler: @escaping ((any Error)?) -> Void
    ) {
        if let popup = action.popupViewController, let webView = store?.focusedTab.webView {
            Dialogs.shared.present(popup, from: webView)
        }
        completionHandler(nil)
    }

    private func ask(_ context: WKWebExtensionContext, _ message: String, answer: @escaping (Bool) -> Void) {
        guard let webView = store?.focusedTab.webView else { return answer(false) }
        let name = context.webExtension.displayName ?? "Tiện ích"
        Dialogs.shared.confirm(
            title: "“\(name)” xin thêm quyền", message: message, accept: "Cho phép", from: webView, completion: answer
        )
    }
}

// MARK: - Cửa sổ và tab dưới góc nhìn của tiện ích

@available(iOS 18.4, *)
@MainActor
final class ExtensionWindow: NSObject, WKWebExtensionWindow {
    private weak var host: ExtensionHost?
    init(host: ExtensionHost) { self.host = host }

    func tabs(for context: WKWebExtensionContext) -> [any WKWebExtensionTab] { host?.openTabs ?? [] }
    func activeTab(for context: WKWebExtensionContext) -> (any WKWebExtensionTab)? { host?.activeTab }
    func isPrivate(for context: WKWebExtensionContext) -> Bool { false }
}

@available(iOS 18.4, *)
extension BrowserTab: WKWebExtensionTab {
    private var store: BrowserStore? { ExtensionHost.shared.store }

    func window(for context: WKWebExtensionContext) -> (any WKWebExtensionWindow)? { ExtensionHost.shared.window }
    func indexInWindow(for context: WKWebExtensionContext) -> Int {
        ExtensionHost.shared.openTabs.firstIndex { $0 === self } ?? NSNotFound
    }
    func webView(for context: WKWebExtensionContext) -> WKWebView? { webView }
    func title(for context: WKWebExtensionContext) -> String? { displayTitle }
    func url(for context: WKWebExtensionContext) -> URL? { url }
    func isLoadingComplete(for context: WKWebExtensionContext) -> Bool { !isLoading }
    func isSelected(for context: WKWebExtensionContext) -> Bool { ExtensionHost.shared.activeTab === self }
    func isMuted(for context: WKWebExtensionContext) -> Bool { isMutedByUser }
    func shouldGrantPermissionsOnUserGesture(for context: WKWebExtensionContext) -> Bool { true }

    func setMuted(
        _ muted: Bool, for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void
    ) {
        if muted != isMutedByUser { store?.toggleMute(self) }
        completionHandler(nil)
    }

    func loadURL(_ url: URL, for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        load(url)
        completionHandler(nil)
    }

    func reload(
        fromOrigin: Bool, for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void
    ) {
        reload()
        completionHandler(nil)
    }

    func activate(for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        store?.select(self)
        completionHandler(nil)
    }

    func close(for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        store?.close(self)
        completionHandler(nil)
    }
}
