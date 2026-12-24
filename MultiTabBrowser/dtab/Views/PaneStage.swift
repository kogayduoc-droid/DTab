import SwiftUI
import WebKit

/// Vùng chứa tất cả các tab.
///
/// WebKit đóng băng webview bị gỡ khỏi cửa sổ, nên tab ẩn vẫn nằm trong cây giao diện,
/// phía sau một tấm nền. Nhờ `ForEach` theo id, đổi bố cục chỉ dời khung chứ không tạo lại webview.
struct PaneStage: View {
    @EnvironmentObject private var store: BrowserStore
    let isFullScreen: Bool
    /// Lưới tab đang che hết; không vẽ bóng, kẻo bóng lòi ra quanh mép.
    let isCovered: Bool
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
                        look: look(of: place),
                        move: { drag(tab, by: $0, isDone: $1, stage: stage) { $0.moved(by: $1) } },
                        resize: { drag(tab, by: $0, isDone: $1, stage: stage) { $0.resized(by: $1) } }
                    )
                    .frame(width: place.frame.width, height: place.frame.height)
                    .offset(x: place.frame.minX, y: place.frame.minY)
                    .allowsHitTesting(!place.isHidden)
                    .accessibilityHidden(place.isHidden)
                    .zIndex(place.zIndex)
                }
                Wallpaper().zIndex(1)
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
        }
    }

    private func look(of place: Place) -> Pane.Look {
        let count = store.panes.visible.count
        return Pane.Look(
            isWindow: place.isWindow,
            isHidden: place.isHidden || isCovered,
            showsHeader: place.isWindow || count > 1,
            isNarrow: place.frame.width < 260,
            cornerRadius: place.isWindow || count > 1 ? 18 : isFullScreen ? 0 : 28
        )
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
    struct Look {
        var isWindow: Bool
        var isHidden: Bool
        var showsHeader: Bool
        var isNarrow: Bool
        var cornerRadius: CGFloat
    }

    @EnvironmentObject private var store: BrowserStore
    @ObservedObject var tab: BrowserTab
    let isFocused: Bool
    let look: Look
    let move: (CGSize, Bool) -> Void
    let resize: (CGSize, Bool) -> Void

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: look.cornerRadius, style: .continuous) }

    var body: some View {
        VStack(spacing: 0) {
            if look.showsHeader { header }
            ZStack {
                WebViewHost(webView: tab.webView).opacity(tab.isBlank ? 0 : 1)
                if let failure = tab.failure {
                    FailureView(message: failure.message, retry: tab.reload)
                } else if tab.isBlank {
                    StartPage(isPrivate: tab.isPrivate, isNarrow: look.isNarrow) { store.select(tab); tab.load($0) }
                }
            }
            if look.isWindow { footer }
        }
        .foregroundStyle(Theme.ink)
        .clipShape(shape)
        .background {
            if !look.isHidden {
                Color.clear.glass(in: shape, blurs: look.isWindow)
            }
        }
        .overlay {
            if look.showsHeader && isFocused {
                shape.strokeBorder(Theme.ink, lineWidth: 2).allowsHitTesting(false)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            HStack(spacing: 5) {
                TabBadges(tab: tab).font(.system(size: 11))
                Text(tab.displayTitle).font(Theme.font(look.isNarrow ? 13 : 14, bold: false)).lineLimit(1)
            }
            .padding(.leading, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture { store.select(tab) }
            .gesture(dragging(move), including: look.isWindow ? .all : .subviews)
            .contextMenu { TabActions(tab: tab) }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isFocused ? [.isButton, .isSelected] : .isButton)

            if look.isWindow {
                iconButton("Thu thành bong bóng", icon: "minus") { store.minimize(tab) }
                iconButton("Đóng cửa sổ nổi", icon: "xmark") { store.closeWindow(tab) }
            } else if look.isNarrow {
                iconButton("Đổi tab", icon: "arrow.left.arrow.right") { store.swap(tab) }
                    .disabled(!store.canSwap(tab))
            } else {
                Button { store.swap(tab) } label: {
                    Text("Đổi tab")
                        .font(Theme.font(13, bold: true))
                        .padding(.horizontal, 14)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!store.canSwap(tab))
                .opacity(store.canSwap(tab) ? 1 : 0.35)
            }
        }
        .frame(height: 44)
        .background(Theme.color(tab.colorIndex))
    }

    /// Hàng nút dưới cửa sổ nổi. Góc phải để kéo đổi cỡ.
    private var footer: some View {
        HStack(spacing: 0) {
            footerButton("Đổi tab") { store.swap(tab) }.disabled(!store.canSwap(tab))
            footerButton("Mở lớn") { store.enlarge(tab) }.background(Theme.glass)
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 40, height: 44)
                .contentShape(Rectangle())
                .gesture(dragging(resize))
                .accessibilityLabel("Kéo để đổi cỡ cửa sổ")
        }
        .frame(height: 44)
    }

    private func footerButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Theme.font(13))
                .lineLimit(1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func iconButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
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
            .font(Theme.font(22, bold: true))
            .foregroundStyle(Theme.ink)
            .frame(width: FloatingWindow.bubbleSize, height: FloatingWindow.bubbleSize)
            .background(Theme.color(tab.colorIndex), in: Circle())
            .glass(in: Circle())
            .contentShape(Circle())
            .onTapGesture { store.select(tab) }
            .gesture(dragging(move))
            .contextMenu { TabActions(tab: tab) }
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
            let scale = min(1, max(0.55, bounds.width / 340))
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
                Image(systemName: "wifi.exclamationmark").font(.system(size: 34)).foregroundStyle(Theme.secondary)
                Text("Không mở được trang").font(Theme.font(20, bold: true))
                Text(message).font(Theme.font(14)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
                Button(action: retry) {
                    Text("Thử lại")
                        .font(Theme.font(15, bold: true))
                        .padding(.horizontal, 22)
                        .frame(height: 44)
                        .glass(in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemBackground))
    }
}

/// Tab mới: vài trang hay dùng và dấu trang, ngay trên mặt kính.
private struct StartPage: View {
    @ObservedObject private var library = Library.shared
    let isPrivate: Bool
    let isNarrow: Bool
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
            VStack(alignment: .leading, spacing: isNarrow ? 12 : 18) {
                if !isNarrow {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(isPrivate ? "Tab riêng tư" : "Tab mới").font(Theme.font(28, bold: true))
                        Text(isPrivate
                             ? "Không lưu lịch sử. Cookie bị xoá khi đóng tab riêng tư cuối cùng."
                             : "Bấm nút tìm kiếm để nhập địa chỉ, hoặc mở nhanh:")
                            .font(Theme.font(14))
                            .foregroundStyle(Theme.secondary)
                    }
                }
                grid(Self.sites.compactMap { site in URL(string: site.address).map { (site.name, $0) } })
                let bookmarks = library[.bookmarks].prefix(12)
                if !bookmarks.isEmpty {
                    Text("Dấu trang").font(Theme.font(isNarrow ? 14 : 17, bold: true))
                    grid(bookmarks.map { ($0.displayTitle, $0.url) })
                }
            }
            .padding(isNarrow ? 12 : 24)
        }
    }

    private func grid(_ pages: [(name: String, url: URL)]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: isNarrow ? 86 : 104), spacing: 10)], spacing: 10) {
            ForEach(Array(pages.enumerated()), id: \.element.url) { index, page in
                Button { open(page.url) } label: {
                    Text(page.name)
                        .font(Theme.font(isNarrow ? 12 : 14))
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, minHeight: isNarrow ? 44 : 52)
                        .background(Theme.color(index), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }
}
