import SwiftUI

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
    @State private var isFullScreen = false
    @State private var sheet: Sheet?

    /// iPhone nằm ngang: gộp hết nút vào một hàng để nhường chỗ cho trang web.
    private var isShort: Bool { verticalSizeClass == .compact }
    private var isWide: Bool { horizontalSizeClass == .regular && !isShort }
    private var showsSidebar: Bool { isWide && settings.values.showsSidebar }

    var body: some View {
        VStack(spacing: 0) {
            if !isFullScreen {
                HStack(spacing: 8) {
                    if isShort || isWide { NavigationButtons(tab: store.focusedTab) }
                    // Mỗi tab một thanh riêng, để không bao giờ còn sót địa chỉ của tab trước.
                    AddressBar(tab: store.focusedTab).id(store.focusedTab.id)
                    if isShort || isWide {
                        ActionButtons(tab: store.focusedTab, isFullScreen: $isFullScreen, sheet: $sheet)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, isShort ? 2 : 6)
                .zIndex(1)  // gợi ý địa chỉ xổ xuống, đè lên trang web
                if !showsSidebar { TabStrip(openTabList: openTabList) }
            }

            HStack(spacing: 0) {
                if showsSidebar && !isFullScreen {
                    TabList(close: nil)
                        .frame(width: 260)
                        .overlay(alignment: .bottomTrailing) {
                            BarButton(title: "Ẩn thanh bên", icon: "sidebar.leading", action: openTabList)
                        }
                    Divider()
                }
                PaneStage()
            }

            if !isFullScreen && !isShort && !isWide {
                HStack {
                    NavigationButtons(tab: store.focusedTab)
                    Spacer()
                    ActionButtons(tab: store.focusedTab, isFullScreen: $isFullScreen, sheet: $sheet)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 2)
            }
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .overlay(alignment: .bottomTrailing) {
            if isFullScreen {
                Button { isFullScreen = false } label: {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .background(.regularMaterial, in: Circle())
                }
                .padding(12)
                .accessibilityLabel("Thoát toàn màn hình")
            }
        }
        .statusBarHidden(isFullScreen)
        // WKWebView tự né bàn phím; để SwiftUI né nữa thì trang bị đẩy hai lần.
        .ignoresSafeArea(.keyboard)
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .tabs:
                NavigationStack {
                    TabList { self.sheet = nil }.closable()
                }
            case .library: LibraryView()
            case .downloads: DownloadsView()
            case .settings: SettingsView()
            case .site: SiteSettingsView(tab: store.focusedTab)
            case .reader(let article): ReaderView(article: article, url: store.focusedTab.url)
            }
        }
    }

    /// iPad có chỗ cho thanh bên; iPhone thì mở thành bảng.
    private func openTabList() {
        if isWide { settings.values.showsSidebar.toggle() } else { sheet = .tabs }
    }
}

struct BarButton: View {
    let title: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) { BarIcon(name: icon) }
            .accessibilityLabel(title)
    }
}

struct BarIcon: View {
    let name: String

    var body: some View {
        Image(systemName: name)
            .font(.system(size: 18, weight: .medium))
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }
}

private struct NavigationButtons: View {
    @ObservedObject var tab: BrowserTab

    var body: some View {
        HStack(spacing: 0) {
            BarButton(title: "Quay lại", icon: "chevron.backward", action: tab.goBack)
                .disabled(!tab.canGoBack)
            BarButton(title: "Tiến tới", icon: "chevron.forward", action: tab.goForward)
                .disabled(!tab.canGoForward)
        }
    }
}

private struct ActionButtons: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject var tab: BrowserTab
    @Binding var isFullScreen: Bool
    @Binding var sheet: BrowserView.Sheet?

    private var isFloating: Bool { store.group.isFloating(tab.id) }

    var body: some View {
        HStack(spacing: 0) {
            BarButton(
                title: isFloating ? "Gắn cửa sổ nổi vào ô" : "Tách thành cửa sổ nổi",
                icon: isFloating ? "rectangle.inset.filled" : "macwindow.on.rectangle"
            ) {
                if isFloating { store.dock(tab) } else { store.float(tab) }
            }

            Menu {
                Picker("Số ô hiển thị", selection: Binding(
                    get: { store.panes.capacity }, set: store.setPaneCount
                )) {
                    ForEach(PaneArrangement.capacities, id: \.self) { count in
                        Label("\(count) ô", systemImage: Self.icon(for: count)).tag(count)
                    }
                }
            } label: {
                BarIcon(name: Self.icon(for: store.panes.capacity))
            }
            .accessibilityLabel("Chia màn hình")
            .accessibilityValue("\(store.panes.capacity) ô")

            BarButton(title: "Toàn màn hình", icon: "arrow.up.left.and.arrow.down.right") {
                isFullScreen = true
            }

            PageMenu(tab: tab, sheet: $sheet)
        }
    }

    private static func icon(for count: Int) -> String {
        switch count {
        case 1: return "rectangle"
        case 2: return "rectangle.split.1x2"
        case 4: return "rectangle.split.2x2"
        default: return "rectangle.split.3x3"
        }
    }
}
