import SwiftUI
import WebKit

/// Vùng chứa tất cả các tab.
///
/// WebKit đóng băng webview bị gỡ khỏi cửa sổ, nên tab ẩn vẫn nằm trong cây giao diện,
/// phía sau một tấm nền. Nhờ `ForEach` theo id, đổi bố cục chỉ dời khung chứ không tạo lại webview.
struct PaneStage: View {
    @EnvironmentObject private var store: BrowserStore
    /// Cửa sổ đang được kéo. Giữ riêng ở đây để không vẽ lại cả app theo từng nhịp ngón tay.
    @State private var dragged: FloatingWindow?

    private enum Place {
        case pane(CGRect), window(CGRect, order: Int), hidden(CGRect)

        var frame: CGRect {
            switch self {
            case .pane(let frame), .window(let frame, _), .hidden(let frame): return frame
            }
        }

        var zIndex: Double {
            switch self {
            case .hidden: return 0
            case .pane: return 2
            case .window(_, let order): return 3 + Double(order)
            }
        }

        var isHidden: Bool { if case .hidden = self { return true } else { return false } }
        var isWindow: Bool { if case .window = self { return true } else { return false } }
    }

    var body: some View {
        GeometryReader { proxy in
            let stage = proxy.size
            let frames = PaneGrid.frames(count: store.panes.visible.count, in: stage)
            let windows = store.group.floats.map { $0.id == dragged?.id ? dragged ?? $0 : $0 }
            ZStack(alignment: .topLeading) {
                ForEach(store.tabs) { tab in
                    let place = place(of: tab, frames: frames, windows: windows, stage: stage)
                    Pane(
                        tab: tab,
                        isFocused: tab.id == store.focusedTab.id,
                        isWindow: place.isWindow,
                        showsHeader: place.isWindow || store.panes.visible.count > 1 || !store.group.floats.isEmpty,
                        move: { drag(tab, by: $0, isDone: $1, stage: stage) { $0.moved(by: $1) } },
                        resize: { drag(tab, by: $0, isDone: $1, stage: stage) { $0.resized(by: $1) } }
                    )
                    .frame(width: place.frame.width, height: place.frame.height)
                    .offset(x: place.frame.minX, y: place.frame.minY)
                    .allowsHitTesting(!place.isHidden)
                    .accessibilityHidden(place.isHidden)
                    .zIndex(place.zIndex)
                }
                Color(.systemGroupedBackground)
                    .accessibilityHidden(true)
                    .zIndex(1)
                ForEach(windows.filter(\.isMinimized)) { window in
                    if let tab = store.tabs.first(where: { $0.id == window.id }) {
                        let frame = window.frame(in: stage)
                        Bubble(tab: tab) { drag(tab, by: $0, isDone: $1, stage: stage) { $0.moved(by: $1) } }
                            .offset(x: frame.minX, y: frame.minY)
                            .zIndex(1000)
                    }
                }
            }
            .frame(width: stage.width, height: stage.height, alignment: .topLeading)
            .clipped()
        }
    }

    private func place(
        of tab: BrowserTab, frames: [CGRect], windows: [FloatingWindow], stage: CGSize
    ) -> Place {
        if let order = windows.firstIndex(where: { $0.id == tab.id }) {
            let window = windows[order]
            guard window.isMinimized else { return .window(window.frame(in: stage), order: order) }
            // Vẫn chạy phía sau, giữ nguyên cỡ để trang không phải dàn lại khi mở ra.
            var full = window
            full.isMinimized = false
            return .hidden(full.frame(in: stage))
        }
        if let slot = store.panes.visible.firstIndex(of: tab.id), frames.indices.contains(slot) {
            return .pane(frames[slot])
        }
        return .hidden(frames.first ?? .zero)
    }

    private func drag(
        _ tab: BrowserTab, by translation: CGSize, isDone: Bool, stage: CGSize,
        change: (FloatingWindow, CGSize) -> FloatingWindow
    ) {
        guard let start = store.group.floats.first(where: { $0.id == tab.id })?.settled(in: stage) else { return }
        let window = change(start, translation)
        if isDone {
            store.moveWindow(window.settled(in: stage))
            dragged = nil
        } else {
            dragged = window
        }
    }
}

private struct Pane: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject var tab: BrowserTab
    let isFocused: Bool
    let isWindow: Bool
    let showsHeader: Bool
    let move: (CGSize, Bool) -> Void
    let resize: (CGSize, Bool) -> Void

    var body: some View {
        VStack(spacing: 0) {
            if showsHeader { header }
            ZStack {
                WebViewHost(webView: tab.webView)
                if let failure = tab.failure {
                    FailureView(message: failure.message, retry: tab.reload)
                } else if tab.isBlank {
                    StartPage(isPrivate: tab.isPrivate) { store.select(tab); tab.load($0) }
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
        .overlay(alignment: .bottomTrailing) {
            if isWindow { resizeHandle }
        }
        .shadow(color: .black.opacity(isWindow ? 0.3 : 0), radius: isWindow ? 12 : 0, y: isWindow ? 4 : 0)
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
                .gesture(dragging(move), including: isWindow ? .all : .subviews)
            if isWindow {
                headerButton("Thu thành bong bóng", icon: "minus") { store.minimize(tab) }
                headerButton("Gắn vào ô", icon: "rectangle.inset.filled") { store.dock(tab) }
            } else {
                Menu {
                    Button { store.float(tab) } label: {
                        Label("Tách thành cửa sổ nổi", systemImage: "macwindow.on.rectangle")
                    }
                    Button { store.maximize(tab) } label: {
                        Label("Phóng to ô này", systemImage: "arrow.up.left.and.arrow.down.right")
                    }
                } label: {
                    headerIcon("ellipsis")
                }
                .foregroundStyle(.secondary)
                .accessibilityLabel("Tuỳ chọn ô \(tab.displayTitle)")
            }
            headerButton("Đóng \(tab.displayTitle)", icon: "xmark") { store.close(tab) }
        }
        .frame(height: 34)
        .background(isFocused ? Color.accentColor.opacity(0.15) : Color(.secondarySystemBackground))
    }

    private var resizeHandle: some View {
        Image(systemName: "arrow.up.left.and.arrow.down.right")
            .font(.caption2.weight(.bold))
            .foregroundStyle(.secondary)
            .frame(width: 26, height: 26)
            .background(.regularMaterial, in: Circle())
            .padding(5)
            .contentShape(Rectangle())
            .highPriorityGesture(dragging(resize))
            .accessibilityLabel("Kéo để đổi cỡ cửa sổ")
    }

    private func headerButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { headerIcon(icon) }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel(title)
    }

    private func headerIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.caption.weight(.semibold))
            .frame(width: 34, height: 34)
            .contentShape(Rectangle())
    }
}

/// Toạ độ toàn màn hình, vì view được kéo tự di chuyển theo ngón tay.
private func dragging(_ change: @escaping (CGSize, Bool) -> Void) -> some Gesture {
    DragGesture(minimumDistance: 4, coordinateSpace: .global)
        .onChanged { change($0.translation, false) }
        .onEnded { change($0.translation, true) }
}

/// Cửa sổ nổi đã thu nhỏ; trang vẫn chạy.
private struct Bubble: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject var tab: BrowserTab
    let move: (CGSize, Bool) -> Void

    var body: some View {
        Text(tab.displayTitle.prefix(1).uppercased())
            .font(.title2.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: FloatingWindow.bubbleSize, height: FloatingWindow.bubbleSize)
            .background(Color.accentColor, in: Circle())
            .shadow(color: .black.opacity(0.3), radius: 6, y: 2)
            .contentShape(Circle())
            .onTapGesture { store.select(tab) }
            .gesture(dragging(move))
            .contextMenu {
                Button { store.dock(tab) } label: { Label("Gắn vào ô", systemImage: "rectangle.inset.filled") }
                Button(role: .destructive) { store.close(tab) } label: { Label("Đóng", systemImage: "xmark") }
            }
            .accessibilityElement()
            .accessibilityLabel("Mở lại cửa sổ \(tab.displayTitle)")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { store.select(tab) }
    }
}

/// Webview nằm trong một view đệm, vì WebKit tạm mượn nó đi khi xem video toàn màn hình.
private struct WebViewHost: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> Holder { Holder(webView: webView) }
    func updateUIView(_ holder: Holder, context: Context) {}

    final class Holder: UIView {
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
    @ObservedObject private var library = Library.shared
    let isPrivate: Bool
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
            VStack(alignment: .leading, spacing: 16) {
                if isPrivate {
                    Label("Tab riêng tư: không lưu lịch sử, cookie bị xoá khi đóng tab riêng tư cuối cùng.",
                          systemImage: "eyeglasses")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                grid(Self.sites.compactMap { site in URL(string: site.address).map { (site.name, $0) } })
                let bookmarks = library[.bookmarks].prefix(12)
                if !bookmarks.isEmpty {
                    Text("Dấu trang").font(.headline)
                    grid(bookmarks.map { ($0.displayTitle, $0.url) })
                }
            }
            .padding(12)
        }
        .background(Color(.systemBackground))
    }

    private func grid(_ pages: [(name: String, url: URL)]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) {
            ForEach(pages, id: \.url) { page in
                Button { open(page.url) } label: {
                    Text(page.name)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }
        }
    }
}
