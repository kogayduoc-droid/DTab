import SwiftUI
import UIKit

struct BrowserView: View {
    enum Sheet: Identifiable {
        case tabs, library, downloads, settings, site
        case reader(ReaderArticle)

        var id: String {
            switch self {
            case .tabs: return "tabs"
            case .library: return "library"
            case .downloads: return "downloads"
            case .settings: return "settings"
            case .site: return "site"
            case .reader: return "reader"
            }
        }
    }

    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var settings = AppSettings.shared
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isFullScreen = false
    @State private var isSearching = false
    @State private var showsGrid = false
    @State private var showsMore = false
    @State private var sheet: Sheet?
    @State private var note: String?
    @State private var pendingNote: Task<Void, Never>?

    init() {  // TEMP
        let panel = UserDefaults.standard.string(forKey: "TEMP-panel")
        _showsGrid = State(initialValue: panel == "grid")
        _showsMore = State(initialValue: panel == "more")
        _isSearching = State(initialValue: panel == "search")
    }

    /// iPhone nằm ngang: gộp hết nút vào một hàng để nhường chỗ cho trang web.
    private var isShort: Bool { verticalSizeClass == .compact }
    private var isWide: Bool { horizontalSizeClass == .regular && !isShort }
    private var showsSidebar: Bool { isWide && settings.values.showsSidebar && !isFullScreen }

    var body: some View {
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            chrome(bottomInset: insets.bottom)
                .background { Wallpaper().ignoresSafeArea() }
                .environment(\.canvasSize, CGSize(
                    width: proxy.size.width + insets.leading + insets.trailing,
                    height: proxy.size.height + insets.top + insets.bottom
                ))
        }
        .statusBarHidden(isFullScreen)
        // WKWebView tự né bàn phím; để SwiftUI né nữa thì trang bị đẩy hai lần.
        .ignoresSafeArea(.keyboard)
        .onChange(of: store.focusedTab.id) { _ in isSearching = false }
        .onChange(of: store.group.activeFloat) { if $0 != nil { showsGrid = false } }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .tabs:
                NavigationStack {
                    TabList { showPage(); self.sheet = nil }.closable()
                }
            case .library: LibraryView()
            case .downloads: DownloadsView()
            case .settings: SettingsView()
            case .site: SiteSettingsView(tab: store.focusedTab)
            case .reader(let article): ReaderView(article: article, url: store.focusedTab.url)
            }
        }
    }

    private func chrome(bottomInset: CGFloat) -> some View {
        VStack(spacing: 0) {
            if !isFullScreen {
                header
                    .padding(.horizontal, 14)
                    .padding(.top, 4)
                    .padding(.bottom, isShort ? 4 : 10)
                    .zIndex(2)  // gợi ý địa chỉ xổ xuống, đè lên trang web
            }

            HStack(spacing: 0) {
                if showsSidebar {
                    TabList(close: showPage)
                        .frame(width: 260)
                        .overlay(alignment: .bottomTrailing) {
                            Button { settings.values.showsSidebar = false } label: {
                                ToolLabel(title: "Ẩn thanh bên", icon: "sidebar.leading", showsTitle: false)
                            }
                            .padding(8)
                        }
                }
                stage
            }

            if !isFullScreen && !isShort {
                if showsMore { moreBar(blurs: false).padding(.horizontal, 14).padding(.bottom, 8).zIndex(1) }
                ToolBar(tab: store.focusedTab, showsTitles: true, showsGrid: $showsGrid, showsMore: $showsMore)
                    .padding(6)
                    .glass(in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .frame(maxWidth: 560)
                    .padding(.horizontal, 10)
                    // Cách mép dưới màn hình 22pt, lấn một phần vùng vạch Home.
                    .padding(.bottom, bottomInset > 22 ? 22 - bottomInset : 10)
                    .zIndex(1)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .tint(Theme.ink)
    }

    // MARK: Hàng trên

    private var header: some View {
        HStack(spacing: 8) {
            NewTabButton(didOpen: showPage)
            if isShort {
                ToolBar(tab: store.focusedTab, showsTitles: false, showsGrid: $showsGrid, showsMore: $showsMore)
                    .frame(maxWidth: 260)
                    .padding(.vertical, 2)
                    .glass(in: Capsule())
            }
            if !isSearching {
                SiteLabel(tab: store.focusedTab, note: note) { setSearching(true) }
            }
            HStack(spacing: 0) {
                if isSearching {
                    // Mỗi tab một ô riêng, để không bao giờ còn sót địa chỉ của tab trước.
                    AddressField(tab: store.focusedTab, didOpen: showPage) { setSearching(false) }
                        .id(store.focusedTab.id)
                }
                Button { setSearching(!isSearching) } label: {
                    Image(systemName: isSearching ? "xmark" : "magnifyingglass")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 40, height: 40)
                        .background(Theme.glass, in: Circle())
                        .contentShape(Circle())
                }
                .padding(2)
                .accessibilityLabel(isSearching ? "Đóng tìm kiếm" : "Mở tìm kiếm")
            }
            .frame(maxWidth: isSearching ? .infinity : 44)
            .glass(in: Capsule())
        }
        .frame(height: 44)
    }

    private func setSearching(_ value: Bool) {
        guard value != isSearching else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) { isSearching = value }
    }

    // MARK: Phần giữa

    private var stage: some View {
        ZStack {
            PaneStage(isFullScreen: isFullScreen, isCovered: showsGrid && !isFullScreen)
                .padding(.horizontal, isFullScreen ? 0 : 14)
                .padding(.top, isFullScreen ? 0 : 4)
                .padding(.bottom, isFullScreen ? 0 : 14)
                .allowsHitTesting(!showsGrid || isFullScreen)
                .accessibilityHidden(showsGrid && !isFullScreen)
            if showsGrid && !isFullScreen {
                TabGrid(close: showPage) { sheet = .tabs }
            }
        }
        .overlay(alignment: .topTrailing) {
            if isShort && showsMore && !isFullScreen { moreBar(blurs: true).padding(.horizontal, 14) }
        }
        .overlay(alignment: .bottomTrailing) {
            if isFullScreen {
                Button { isFullScreen = false } label: {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 44, height: 44)
                        .glass(in: Circle(), blurs: true)
                }
                .padding(12)
                .accessibilityLabel("Thoát toàn màn hình")
            }
        }
    }

    private func moreBar(blurs: Bool) -> some View {
        MoreBar(
            tab: store.focusedTab, sheet: $sheet, isFullScreen: $isFullScreen,
            canShowSidebar: isWide && !showsSidebar, done: showPage, notify: notify
        )
        .padding(6)
        .glass(in: RoundedRectangle(cornerRadius: 16, style: .continuous), blurs: blurs)
        .frame(maxWidth: isWide ? 560 : .infinity, alignment: .trailing)
    }

    /// Đóng lưới tab và bảng "Thêm", trở về trang web.
    private func showPage() {
        showsGrid = false
        showsMore = false
    }

    /// Báo ngắn ở hàng trên, tự biến mất.
    private func notify(_ text: String) {
        note = text
        UIAccessibility.post(notification: .announcement, argument: text)
        pendingNote?.cancel()
        pendingNote = Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if !Task.isCancelled { note = nil }
        }
    }
}

/// Đang ở trang nào. Bấm vào để gõ địa chỉ khác.
private struct SiteLabel: View {
    @ObservedObject var tab: BrowserTab
    let note: String?
    let edit: () -> Void

    var body: some View {
        Button(action: edit) {
            HStack(spacing: 6) {
                if note == nil, let icon {
                    Image(systemName: icon.name)
                        .font(.system(size: 11, weight: .semibold))
                        .accessibilityLabel(icon.label)
                }
                Text(note ?? tab.url?.siteName ?? tab.displayTitle).font(Theme.font(14)).lineLimit(1)
            }
            .foregroundStyle(Theme.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                if tab.isLoading {
                    Capsule().fill(Theme.edge)
                        .overlay(alignment: .leading) {
                            Capsule().fill(Theme.ink).frame(width: 90 * tab.progress)
                        }
                        .frame(width: 90, height: 3)
                        .padding(.bottom, 3)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Bấm để tìm hoặc nhập địa chỉ")
    }

    private var icon: (name: String, label: String)? {
        if tab.isPrivate { return ("eyeglasses", "Riêng tư") }
        switch tab.url?.scheme {
        case "https": return ("lock.fill", "Kết nối an toàn")
        case "http": return ("exclamationmark.triangle.fill", "Kết nối không an toàn")
        default: return nil
        }
    }
}

/// Lùi, tiến, tải lại, các tab, thêm.
private struct ToolBar: View {
    @ObservedObject var tab: BrowserTab
    let showsTitles: Bool
    @Binding var showsGrid: Bool
    @Binding var showsMore: Bool

    var body: some View {
        HStack(spacing: 0) {
            button("Lùi", "chevron.left", isEnabled: tab.canGoBack) { showPage(); tab.goBack() }
            button("Tiến", "chevron.right", isEnabled: tab.canGoForward) { showPage(); tab.goForward() }
            if tab.isLoading {
                button("Dừng", "xmark", action: tab.stop)
            } else {
                button("Tải lại", "arrow.clockwise", isEnabled: tab.url != nil) { showPage(); tab.reload() }
            }
            button("Các tab", "square.on.square", isOn: showsGrid) {
                showsMore = false
                showsGrid.toggle()
            }
            button("Thêm", "ellipsis", isOn: showsMore) { showsMore.toggle() }
        }
    }

    private func showPage() {
        showsGrid = false
        showsMore = false
    }

    private func button(
        _ title: String, _ icon: String, isEnabled: Bool = true, isOn: Bool = false, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            ToolLabel(title: title, icon: icon, showsTitle: showsTitles)
                .frame(maxWidth: .infinity)
                .background(isOn ? Theme.glass : .clear, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.35)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Hàng nút mở ra khi bấm "Thêm".
private struct MoreBar: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var library = Library.shared
    @ObservedObject var tab: BrowserTab
    @Binding var sheet: BrowserView.Sheet?
    @Binding var isFullScreen: Bool
    let canShowSidebar: Bool
    let done: () -> Void
    let notify: (String) -> Void

    private var isSplit: Bool { store.panes.capacity > 1 }
    private var page: URL? { tab.url.flatMap { $0.isWebPage ? $0 : nil } }

    var body: some View {
        HStack(spacing: 4) {
            Button { store.setPaneCount(isSplit ? 1 : 2); done() } label: {
                ToolLabel(title: isSplit ? "Bỏ chia" : "Chia đôi", icon: isSplit ? "rectangle" : "rectangle.split.1x2")
                    .frame(minWidth: 52)
            }
            Button { store.popUp(); done() } label: {
                ToolLabel(title: "Tab nổi", icon: "rectangle.inset.bottomright.filled").frame(minWidth: 52)
            }
            if let page {
                ShareLink(item: page) { ToolLabel(title: "Chia sẻ", icon: "square.and.arrow.up") }
                let isSaved = library.contains(page, in: .bookmarks)
                Button {
                    library.toggle(page, title: tab.title, in: .bookmarks)
                    notify(isSaved ? "Đã bỏ khỏi dấu trang" : "Đã lưu vào dấu trang")
                    done()
                } label: {
                    ToolLabel(title: isSaved ? "Đã lưu" : "Lưu", icon: isSaved ? "bookmark.fill" : "bookmark")
                }
            }
            PageMenu(tab: tab, sheet: $sheet, isFullScreen: $isFullScreen, canShowSidebar: canShowSidebar)
        }
        .buttonStyle(.plain)
    }
}
