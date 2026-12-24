import SwiftUI
import WebKit

/// Vùng chứa tất cả các tab.
///
/// WebKit đóng băng webview bị gỡ khỏi cửa sổ, nên tab ẩn vẫn nằm trong cây giao diện,
/// phía sau một tấm nền. Nhờ `ForEach` theo id, đổi bố cục chỉ dời khung chứ không tạo lại webview.
struct PaneStage: View {
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        GeometryReader { proxy in
            let frames = PaneGrid.frames(count: store.panes.visible.count, in: proxy.size)
            ZStack(alignment: .topLeading) {
                ForEach(store.tabs) { tab in
                    let slot = store.panes.visible.firstIndex(of: tab.id)
                    let frame = slot.flatMap { frames.indices.contains($0) ? frames[$0] : nil }
                        ?? frames.first ?? .zero
                    Pane(
                        tab: tab,
                        isFocused: tab.id == store.panes.focused,
                        showsHeader: store.panes.visible.count > 1
                    )
                    .frame(width: frame.width, height: frame.height)
                    .offset(x: frame.minX, y: frame.minY)
                    .allowsHitTesting(slot != nil)
                    .accessibilityHidden(slot == nil)
                    .zIndex(slot == nil ? 0 : 2)
                }
                Color(.systemGroupedBackground)
                    .accessibilityHidden(true)
                    .zIndex(1)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .clipped()
        }
    }
}

private struct Pane: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject var tab: BrowserTab
    let isFocused: Bool
    let showsHeader: Bool

    var body: some View {
        VStack(spacing: 0) {
            if showsHeader { header }
            ZStack {
                WebViewHost(webView: tab.webView)
                if let failure = tab.failure {
                    FailureView(message: failure.message, retry: tab.reload)
                } else if tab.isBlank {
                    StartPage { store.select(tab); tab.load($0) }
                }
            }
        }
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: showsHeader ? 10 : 0))
        .overlay {
            if showsHeader {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(isFocused ? Color.accentColor : Color(.separator), lineWidth: isFocused ? 2 : 1)
                    .allowsHitTesting(false)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            headerButton(
                tab.isMutedByUser ? "Bật tiếng" : "Tắt tiếng",
                icon: tab.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill"
            ) {
                // Tab im chỉ vì không được chọn: bấm loa nghĩa là muốn nghe nó.
                if tab.isMuted && !tab.isMutedByUser {
                    store.select(tab)
                } else {
                    store.toggleMute(tab)
                }
            }
            Text(tab.displayTitle)
                .font(.caption.weight(isFocused ? .semibold : .regular))
                .lineLimit(1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { store.select(tab) }
            headerButton("Phóng to ô này", icon: "arrow.up.left.and.arrow.down.right") {
                store.select(tab)
                store.setPaneCount(1)
            }
            headerButton("Đóng \(tab.displayTitle)", icon: "xmark") { store.close(tab) }
        }
        .frame(height: 34)
        .background(isFocused ? Color.accentColor.opacity(0.15) : Color(.secondarySystemBackground))
    }

    private func headerButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .frame(width: 34, height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .accessibilityLabel(title)
    }
}

/// Webview nằm trong một view đệm, vì WebKit tạm mượn nó đi khi xem video toàn màn hình.
private struct WebViewHost: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> Container { Container(webView: webView) }
    func updateUIView(_ container: Container, context: Context) {}

    final class Container: UIView {
        private weak var webView: WKWebView?

        init(webView: WKWebView) {
            self.webView = webView
            super.init(frame: .zero)
            clipsToBounds = true
            addSubview(webView)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) không được dùng") }

        /// Trang di động cần rộng cỡ 340pt. Ở ô hẹp hơn, webview được dàn trang rộng hơn ô rồi
        /// thu nhỏ lại cho vừa, nhưng không nhỏ quá mức đọc được. (`pageZoom` không làm được việc
        /// này: nó co nội dung mà không nới bề rộng trang, để trống một bên.)
        override func layoutSubviews() {
            super.layoutSubviews()
            // Khi xem video toàn màn hình, WebKit đang giữ webview ở cửa sổ khác.
            guard bounds.width > 0, bounds.height > 0, let webView, webView.superview === self else { return }
            let scale = min(1, max(0.6, bounds.width / 340))
            webView.transform = CGAffineTransform(scaleX: scale, y: scale)
            webView.bounds.size = CGSize(width: bounds.width / scale, height: bounds.height / scale)
            webView.center = CGPoint(x: bounds.midX, y: bounds.midY)
        }
    }
}

private struct FailureView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                Image(systemName: "wifi.exclamationmark").font(.largeTitle).foregroundStyle(.secondary)
                Text("Không mở được trang").font(.headline)
                Text(message).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Thử lại", action: retry).buttonStyle(.borderedProminent)
            }
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemBackground))
    }
}

private struct StartPage: View {
    let open: (URL) -> Void

    private static let sites: [(name: String, address: String)] = [
        ("Google", "https://www.google.com"),
        ("YouTube", "https://m.youtube.com"),
        ("Facebook", "https://m.facebook.com"),
        ("TikTok", "https://www.tiktok.com"),
        ("VnExpress", "https://vnexpress.net"),
        ("Wikipedia", "https://vi.wikipedia.org"),
    ]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) {
                ForEach(Self.sites, id: \.address) { site in
                    Button {
                        if let url = URL(string: site.address) { open(url) }
                    } label: {
                        Text(site.name)
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
        }
        .background(Color(.systemBackground))
    }
}
