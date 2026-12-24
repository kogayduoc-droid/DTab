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
    var onPopup: (WKWebViewConfiguration) -> WKWebView? = { _ in nil }

    private let sound: TabSound
    private let isPopup: Bool
    private var isVisible = false
    private var lastTermination: Date?
    private var subscriptions: Set<AnyCancellable> = []
    private var downloads: [ObjectIdentifier: URL] = [:]

    /// Popup có thể tự vẽ nội dung mà không có địa chỉ, nên không tính là trống.
    var isBlank: Bool { url == nil && !isLoading && !isPopup }

    var displayTitle: String {
        if !title.isEmpty { return title }
        return url?.host ?? "Tab mới"
    }

    // MARK: Khởi tạo

    convenience override init() {
        self.init(id: UUID(), configuration: WKWebViewConfiguration(), isPopup: false, saved: nil)
    }

    convenience init(saved: SavedSession.Tab) {
        self.init(id: saved.id, configuration: WKWebViewConfiguration(), isPopup: false, saved: saved)
    }

    /// Tab do một trang khác mở ra; bắt buộc dùng đúng cấu hình WebKit đưa cho.
    convenience init(popup configuration: WKWebViewConfiguration) {
        self.init(id: UUID(), configuration: configuration, isPopup: true, saved: nil)
    }

    private init(id: UUID, configuration: WKWebViewConfiguration, isPopup: Bool, saved: SavedSession.Tab?) {
        self.isPopup = isPopup
        self.id = id
        title = saved?.title ?? ""
        url = saved?.url
        isAsleep = saved?.url != nil
        isMutedByUser = saved?.isMuted ?? false
        isDesktop = saved?.isDesktop ?? false

        // Popup nhận bản sao cấu hình dùng chung controller với tab mẹ, nên phải thay cái mới.
        let controller = WKUserContentController()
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
        sound = TabSound(webView: webView, controller: controller)
        super.init()

        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = true
        observe()
        installGestures()
    }

    private func observe() {
        webView.publisher(for: \.title).sink { [weak self] value in
            guard let self, !self.isAsleep else { return }
            self.title = value ?? ""
            self.onChange()
        }.store(in: &subscriptions)
        webView.publisher(for: \.url).sink { [weak self] value in
            // Giữ địa chỉ cũ khi trang lỗi hoặc tiến trình bị dừng, để còn tải lại được.
            guard let self, let value, value.absoluteString != "about:blank" else { return }
            self.url = value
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
        sound.apply(.init(isMuted: isMuted, mixesWithOthers: mixesWithOthers))
    }

    func shutDown() {
        subscriptions.removeAll()
        webView.stopLoading()
        webView.pauseAllMediaPlayback(completionHandler: nil)
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.removeFromSuperview()
    }

    var saved: SavedSession.Tab {
        SavedSession.Tab(id: id, url: url, title: title, isMuted: isMutedByUser, isDesktop: isDesktop)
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
        if let url = action.request.url, let scheme = url.scheme?.lowercased(),
           ["tel", "mailto", "sms", "facetime", "itms-apps"].contains(scheme) {
            // Chỉ mở app khác khi người dùng tự bấm, không cho trang tự bật.
            if action.navigationType == .linkActivated { UIApplication.shared.open(url) }
            decisionHandler(.cancel, preferences)
            return
        }
        decisionHandler(.allow, preferences)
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
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }
}

// MARK: - Tải tệp

extension BrowserTab: WKDownloadDelegate {
    func download(
        _ download: WKDownload,
        decideDestinationUsing response: URLResponse,
        suggestedFilename: String,
        completionHandler: @escaping @MainActor @Sendable (URL?) -> Void
    ) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent((suggestedFilename as NSString).lastPathComponent)
        downloads[ObjectIdentifier(download)] = file
        completionHandler(file)
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let file = downloads.removeValue(forKey: ObjectIdentifier(download)) else { return }
        Dialogs.shared.share(file, from: webView)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloads.removeValue(forKey: ObjectIdentifier(download))
        Dialogs.shared.alert(title: "Không tải được tệp", message: error.localizedDescription, from: webView) {}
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
        onPopup(configuration)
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
