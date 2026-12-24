import Combine
import UIKit
import WebKit

/// Một tab với WKWebView riêng. WebView sống từ lúc mở tới lúc đóng tab.
@MainActor
final class BrowserTab: NSObject, ObservableObject, Identifiable {
    struct Failure: Equatable {
        var message: String
    }

    let id: UUID
    let webView: WKWebView
    let profile: TabProfile
    /// Nhóm chứa tab, do `BrowserStore` đặt.
    var groupID = UUID()
    /// Hiện ngay trong lưới tab trong lúc chờ ảnh mới.
    private(set) var lastSnapshot: UIImage?
    /// Các tab lần lượt mang bốn màu.
    let colorIndex: Int
    private static var created = 0

    @Published private(set) var title: String
    @Published private(set) var url: URL?
    @Published private(set) var progress = 0.0
    @Published private(set) var isLoading = false
    @Published private(set) var canGoBack = false
    @Published private(set) var canGoForward = false
    @Published private(set) var failure: Failure?
    /// Chưa có nội dung trong bộ nhớ; sẽ tải lại khi được đưa ra màn hình.
    @Published private(set) var isAsleep = false
    @Published private(set) var isMuted = false
    @Published private(set) var isDesktop: Bool
    @Published var isMutedByUser: Bool

    var onTouch: () -> Void = {}
    var onChange: () -> Void = {}
    var onClose: () -> Void = {}
    /// Tham số thứ hai: trang xin mở cửa sổ có kích thước riêng, thường là khung đăng nhập.
    var onPopup: (WKWebViewConfiguration, Bool) -> WKWebView? = { _, _ in nil }
    var onOpenLink: (URL, LinkTarget) -> Void = { _, _ in }

    enum LinkTarget { case tab, float, incognito }

    private let controller = WKUserContentController()
    private let scripts: PageScripts
    private let isPopup: Bool
    private var isVisible = false
    private var lastTermination: Date?
    private var subscriptions: Set<AnyCancellable> = []
    private var settings = AppSettings.shared.values
    private var blockLists: [String: WKContentRuleList] = [:]
    private var appliedLists: [WKContentRuleList] = []
    private var pendingHistory: Task<Void, Never>?
    private var hasAskedForApp = false

    /// Popup có thể tự vẽ nội dung mà không có địa chỉ, nên không tính là trống.
    var isBlank: Bool { url == nil && !isLoading && !isPopup }

    var isPrivate: Bool { profile == .incognito }

    var displayTitle: String {
        if !title.isEmpty { return title }
        return url?.host ?? "Tab mới"
    }

    // MARK: Khởi tạo

    /// `url` chỉ để chọn cấu hình: trang của tiện ích cần cấu hình riêng. Việc tải gọi bằng `load`.
    convenience init(profile: TabProfile = .standard, for url: URL? = nil) {
        var configuration: WKWebViewConfiguration?
        if #available(iOS 18.4, *), let url, !url.isWebPage {
            configuration = ExtensionHost.shared.configuration(for: url)
        }
        self.init(id: UUID(), profile: profile, configuration: configuration, isPopup: false, saved: nil)
    }

    convenience init(saved: SavedSession.Tab) {
        self.init(
            id: saved.id, profile: TabProfile(containerID: saved.containerID),
            configuration: nil, isPopup: false, saved: saved
        )
        if let group = saved.groupID { groupID = group }
    }

    /// Tab do một trang khác mở ra; bắt buộc dùng đúng cấu hình WebKit đưa cho.
    convenience init(popup configuration: WKWebViewConfiguration, profile: TabProfile) {
        self.init(id: UUID(), profile: profile, configuration: configuration, isPopup: true, saved: nil)
    }

    private init(
        id: UUID, profile: TabProfile, configuration given: WKWebViewConfiguration?,
        isPopup: Bool, saved: SavedSession.Tab?
    ) {
        self.isPopup = isPopup
        self.id = id
        self.profile = profile
        colorIndex = BrowserTab.created
        BrowserTab.created += 1
        title = saved?.title ?? ""
        url = saved?.url
        isAsleep = saved?.url != nil
        isMutedByUser = saved?.isMuted ?? false
        isDesktop = saved?.isDesktop ?? false

        let configuration = given ?? WKWebViewConfiguration()
        if given == nil {
            configuration.websiteDataStore = profile.dataStore
            if #available(iOS 18.4, *), profile != .incognito {
                configuration.webExtensionController = ExtensionHost.shared.controller
            }
        }
        // Popup nhận bản sao cấu hình dùng chung controller với tab mẹ, nên phải thay cái mới.
        configuration.userContentController = controller
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = .audio
        configuration.preferences.isElementFullscreenEnabled = true
        if #available(iOS 17.0, *) {
            configuration.preferences.inactiveSchedulingPolicy = .none
        }
        // Mặc định WKWebView không tự nhận là Safari, nhiều trang sẽ trả về bản cũ.
        let system = UIDevice.current.systemVersion.split(separator: ".").prefix(2).joined(separator: ".")
        configuration.applicationNameForUserAgent = "Version/\(system) Mobile/15E148 Safari/604.1"

        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 600), configuration: configuration)
        scripts = PageScripts(webView: webView, controller: controller, settings: settings)
        super.init()

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = true
        webView.isFindInteractionEnabled = true
        observe()
        installGestures()
    }

    private func observe() {
        AppSettings.shared.$values.combineLatest(ContentBlocker.shared.$lists).sink { [weak self] values, lists in
            guard let self else { return }
            self.settings = values
            self.blockLists = lists
            self.scripts.apply(values)
            self.updateBlocking(for: self.url)
        }.store(in: &subscriptions)
        webView.publisher(for: \.title).sink { [weak self] value in
            guard let self, !self.isAsleep else { return }
            self.title = value ?? ""
            self.scheduleHistory()
            self.onChange()
        }.store(in: &subscriptions)
        webView.publisher(for: \.url).sink { [weak self] value in
            // Giữ địa chỉ cũ khi trang lỗi hoặc tiến trình bị dừng, để còn tải lại được.
            guard let self, let value, value.absoluteString != "about:blank" else { return }
            self.url = value
            self.scheduleHistory()
            self.onChange()
        }.store(in: &subscriptions)
        webView.publisher(for: \.estimatedProgress).sink { [weak self] in self?.progress = $0 }
            .store(in: &subscriptions)
        webView.publisher(for: \.isLoading).sink { [weak self] in self?.isLoading = $0 }
            .store(in: &subscriptions)
        webView.publisher(for: \.canGoBack).sink { [weak self] in self?.canGoBack = $0 }
            .store(in: &subscriptions)
        webView.publisher(for: \.canGoForward).sink { [weak self] in self?.canGoForward = $0 }
            .store(in: &subscriptions)
    }

    /// Trang một-trang đổi địa chỉ mà không tải lại, và tên tới sau địa chỉ, nên chờ mọi thứ yên rồi mới ghi.
    private func scheduleHistory() {
        guard !isPrivate, !isAsleep else { return }
        pendingHistory?.cancel()
        pendingHistory = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled, let self, self.failure == nil,
                  let url = self.url, url.isWebPage, self.webView.url == url else { return }
            Library.shared.add(url, title: self.title, to: .history)
        }
    }

    /// Đổi cài đặt có tác dụng ngay với những gì trang tải từ lúc này.
    private func updateBlocking(for url: URL?) {
        let wanted = settings.blocksAds(on: url) ? Array(blockLists.values) : []
        guard Set(wanted.map(ObjectIdentifier.init)) != Set(appliedLists.map(ObjectIdentifier.init)) else { return }
        // Không gọi removeAllContentRuleLists, vì có thể xoá cả luật của tiện ích.
        appliedLists.forEach(controller.remove)
        wanted.forEach(controller.add)
        appliedLists = wanted
    }

    private func installGestures() {
        // Chạm vào ô nào thì chọn ô đó, mà không cướp thao tác của trang web.
        let touch = UILongPressGestureRecognizer(target: self, action: #selector(touched))
        touch.minimumPressDuration = 0
        touch.cancelsTouchesInView = false
        touch.delegate = self
        webView.addGestureRecognizer(touch)

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pulledToRefresh), for: .valueChanged)
        webView.scrollView.refreshControl = refresh
    }

    @objc private func touched(_ recognizer: UIGestureRecognizer) {
        if recognizer.state == .began { onTouch() }
    }

    @objc private func pulledToRefresh(_ control: UIRefreshControl) {
        control.endRefreshing()
        reload()
    }

    // MARK: Điều khiển

    func load(_ url: URL) {
        self.url = url
        title = ""
        failure = nil
        isAsleep = false
        webView.load(URLRequest(url: url))
        onChange()
    }

    func reload() {
        if isAsleep && webView.backForwardList.currentItem != nil {
            isAsleep = false
            webView.reload()  // giữ được lịch sử quay lại/tiến tới
        } else if failure != nil || webView.url == nil {
            if let url { load(url) }
        } else {
            webView.reload()
        }
    }

    func stop() { webView.stopLoading() }
    func goBack() { failure = nil; webView.goBack() }
    func goForward() { failure = nil; webView.goForward() }

    func toggleDesktop() {
        isDesktop.toggle()
        reload()
        onChange()
    }

    func setVisible(_ visible: Bool) {
        if isVisible && !visible { webView.endEditing(true) }
        isVisible = visible
        if visible && isAsleep { reload() }
    }

    /// Chỉ đổi biểu tượng; tiếng thật đổi ở `applySound`.
    func showMuted(_ muted: Bool) {
        if isMuted != muted { isMuted = muted }
    }

    func applySound(mixesWithOthers: Bool) {
        scripts.apply(PageScripts.Sound(isMuted: isMuted, mixesWithOthers: mixesWithOthers))
    }

    func keepPlaying() { scripts.keepPlaying() }

    func togglePictureInPicture() {
        scripts.togglePictureInPicture { [weak self] found in
            guard let self, !found else { return }
            Dialogs.shared.alert(
                title: "Không có video", message: "Hãy phát video trước rồi thử lại.", from: self.webView
            ) {}
        }
    }

    /// Ảnh nhỏ của trang cho lưới tab.
    func snapshot(completion: @escaping (UIImage?) -> Void) {
        guard !isBlank, !isAsleep, failure == nil else { return completion(nil) }
        let configuration = WKSnapshotConfiguration()
        let size = webView.bounds.size
        configuration.rect = CGRect(x: 0, y: 0, width: size.width, height: min(size.height, size.width))
        configuration.snapshotWidth = 200
        webView.takeSnapshot(with: configuration) { [weak self] image, _ in
            if let image { self?.lastSnapshot = image }
            completion(image)
        }
    }

    func find() { webView.findInteraction?.presentFindNavigator(showingReplace: false) }

    func translate() {
        if let url = url?.translated(to: "vi") { load(url) }
    }

    func readArticle(completion: @escaping (ReaderArticle) -> Void) {
        ReaderArticle.extract(from: webView) { [weak self] article in
            if let article { return completion(article) }
            guard let self else { return }
            Dialogs.shared.alert(
                title: "Không đọc được", message: "Không tìm thấy bài viết trong trang này.", from: self.webView
            ) {}
        }
    }

    func shutDown() {
        subscriptions.removeAll()
        pendingHistory?.cancel()
        webView.stopLoading()
        webView.pauseAllMediaPlayback(completionHandler: nil)
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.removeFromSuperview()
    }

    var saved: SavedSession.Tab {
        // Trang của tiện ích có địa chỉ mới sau mỗi lần mở app, lưu lại cũng vô ích.
        let page = url?.isWebPage == true ? url : nil
        return SavedSession.Tab(
            id: id, url: page, title: page == nil ? "" : title, isMuted: isMutedByUser, isDesktop: isDesktop,
            groupID: groupID, containerID: profile.containerID
        )
    }

    private func fail(_ error: Error) {
        let error = error as NSError
        // Người dùng bấm dừng, hoặc trang chuyển thành lượt tải tệp: không phải lỗi.
        if error.domain == NSURLErrorDomain && error.code == NSURLErrorCancelled { return }
        if error.domain == "WebKitErrorDomain" && error.code == 102 { return }
        if let failed = error.userInfo[NSURLErrorFailingURLErrorKey] as? URL { url = failed }
        failure = Failure(message: error.localizedDescription)
    }
}

extension BrowserTab: UIGestureRecognizerDelegate {
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool { true }
}

// MARK: - Điều hướng

extension BrowserTab: WKNavigationDelegate {
    func webView(
        _ webView: WKWebView,
        decidePolicyFor action: WKNavigationAction,
        preferences: WKWebpagePreferences,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy, WKWebpagePreferences) -> Void
    ) {
        preferences.preferredContentMode = isDesktop ? .desktop : .recommended
        if action.shouldPerformDownload {
            decisionHandler(.download, preferences)
            return
        }
        guard let url = action.request.url else { return decisionHandler(.allow, preferences) }
        if belongsToOtherApp(url) {
            openOtherApp(url, isTap: action.navigationType == .linkActivated)
            return decisionHandler(.cancel, preferences)
        }
        if action.targetFrame?.isMainFrame == true {
            updateBlocking(for: url)
            preferences.allowsContentJavaScript = settings.site(for: url).allowsJavaScript
        }
        // Allow + 2 là "cho phép nhưng đừng chuyển sang app": iOS không có tên công khai cho giá trị này.
        let staysHere = WKNavigationActionPolicy(rawValue: WKNavigationActionPolicy.allow.rawValue + 2)
        decisionHandler(settings.opensOtherApps ? .allow : staysHere ?? .allow, preferences)
    }

    private func belongsToOtherApp(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return !["http", "https", "about", "data", "blob", "javascript", "file"].contains(scheme)
            && !scheme.hasSuffix("-extension")
    }

    /// Người dùng tự bấm thì mở luôn; trang tự đòi mở thì hỏi, mỗi trang một lần.
    private func openOtherApp(_ url: URL, isTap: Bool) {
        let isBasic = ["tel", "mailto", "sms", "facetime", "itms-apps"].contains(url.scheme?.lowercased())
        guard settings.opensOtherApps || (isBasic && isTap) else { return }
        if isTap { return UIApplication.shared.open(url) }
        guard isVisible, !hasAskedForApp else { return }
        hasAskedForApp = true
        Dialogs.shared.confirm(
            title: "Mở app khác?", message: "\(self.url?.siteName ?? "Trang này") muốn mở “\(url.scheme ?? "")”.",
            accept: "Mở", from: webView
        ) { if $0 { UIApplication.shared.open(url) } }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        hasAskedForApp = false
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor response: WKNavigationResponse,
        decisionHandler: @escaping @MainActor @Sendable (WKNavigationResponsePolicy) -> Void
    ) {
        decisionHandler(response.canShowMIMEType ? .allow : .download)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        failure = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        fail(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        fail(error)
    }

    /// iOS dừng tiến trình của trang, thường là vì thiếu bộ nhớ.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        let previous = lastTermination
        lastTermination = Date()
        guard isVisible else {
            isAsleep = url != nil
            return
        }
        if let previous, Date().timeIntervalSince(previous) < 10 {
            failure = Failure(message: "Trang này liên tục bị iOS dừng, thường là do thiếu bộ nhớ. Hãy đóng bớt tab rồi thử lại.")
        } else {
            webView.reload()
        }
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        Downloads.shared.start(download, from: webView)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        Downloads.shared.start(download, from: webView)
    }
}

// MARK: - Cửa sổ và hộp thoại do trang mở

extension BrowserTab: WKUIDelegate {
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        onPopup(configuration, windowFeatures.width != nil && windowFeatures.height != nil)
    }

    /// Giữ lâu trên một liên kết.
    func webView(
        _ webView: WKWebView,
        contextMenuConfigurationForElement element: WKContextMenuElementInfo,
        completionHandler: @escaping @MainActor @Sendable (UIContextMenuConfiguration?) -> Void
    ) {
        guard let url = element.linkURL, url.isWebPage else { return completionHandler(nil) }
        completionHandler(UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] suggested in
            func item(_ title: String, _ icon: String, _ target: LinkTarget) -> UIAction {
                UIAction(title: title, image: UIImage(systemName: icon)) { _ in
                    MainActor.assumeIsolated { self?.onOpenLink(url, target) }
                }
            }
            return UIMenu(children: [
                item("Mở trong tab mới", "plus.square.on.square", .tab),
                item("Mở trong cửa sổ nổi", "macwindow.on.rectangle", .float),
                item("Mở trong tab riêng tư", "eyeglasses", .incognito),
            ] + suggested)
        })
    }

    func webViewDidClose(_ webView: WKWebView) { onClose() }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor @Sendable () -> Void
    ) {
        Dialogs.shared.alert(title: host(of: frame), message: message, from: webView, completion: completionHandler)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor @Sendable (Bool) -> Void
    ) {
        Dialogs.shared.confirm(title: host(of: frame), message: message, from: webView, completion: completionHandler)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping @MainActor @Sendable (String?) -> Void
    ) {
        Dialogs.shared.prompt(
            title: host(of: frame), message: prompt, text: defaultText, from: webView, completion: completionHandler
        )
    }

    private func host(of frame: WKFrameInfo) -> String {
        let host = frame.securityOrigin.host
        return host.isEmpty ? "Trang web" : host
    }
}
