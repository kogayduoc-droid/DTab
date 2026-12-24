import SwiftUI
import WebKit

struct ReaderView: View {
    let article: ReaderArticle
    let url: URL?
    @AppStorage("reader.textSize") private var textSize = 19

    var body: some View {
        NavigationStack {
            ReaderPage(html: article.html(textSize: textSize), url: url)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(article.siteName ?? url?.siteName ?? "Chế độ đọc")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItemGroup(placement: .navigationBarLeading) {
                        Button { textSize = max(13, textSize - 2) } label: { Image(systemName: "textformat.size.smaller") }
                            .accessibilityLabel("Chữ nhỏ hơn")
                        Button { textSize = min(33, textSize + 2) } label: { Image(systemName: "textformat.size.larger") }
                            .accessibilityLabel("Chữ to hơn")
                    }
                }
                .closable()
        }
    }
}

private struct ReaderPage: UIViewRepresentable {
    let html: String
    let url: URL?

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        // Bài viết lấy từ trang lạ, nên không cho chạy script và không đụng tới cookie.
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        guard context.coordinator.html != html else { return }
        context.coordinator.html = html
        webView.loadHTMLString(html, baseURL: url)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var html = "" }
}
