import SwiftUI

struct BrowserView: View {
    @EnvironmentObject private var store: BrowserStore
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var isFullScreen = false

    /// iPhone nằm ngang: gộp hết nút vào một hàng để nhường chỗ cho trang web.
    private var isShort: Bool { verticalSizeClass == .compact }

    var body: some View {
        VStack(spacing: 0) {
            if !isFullScreen {
                HStack(spacing: 8) {
                    if isShort { NavigationButtons(tab: store.focusedTab) }
                    AddressBar(tab: store.focusedTab)
                    if isShort { ActionButtons(tab: store.focusedTab, isFullScreen: $isFullScreen) }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, isShort ? 2 : 6)
                TabStrip()
            }

            PaneStage()

            if !isFullScreen && !isShort {
                HStack {
                    NavigationButtons(tab: store.focusedTab)
                    Spacer()
                    ActionButtons(tab: store.focusedTab, isFullScreen: $isFullScreen)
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
    }
}

struct BarButton: View {
    let title: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .medium))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
    }
}

struct NavigationButtons: View {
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

struct ActionButtons: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject var tab: BrowserTab
    @Binding var isFullScreen: Bool

    var body: some View {
        HStack(spacing: 0) {
            Menu {
                Picker("Số ô hiển thị", selection: Binding(
                    get: { store.panes.capacity }, set: store.setPaneCount
                )) {
                    ForEach(PaneArrangement.capacities, id: \.self) { count in
                        Label("\(count) ô", systemImage: Self.icon(for: count)).tag(count)
                    }
                }
            } label: {
                barIcon(Self.icon(for: store.panes.capacity))
            }
            .accessibilityLabel("Chia màn hình")
            .accessibilityValue("\(store.panes.capacity) ô")

            BarButton(title: "Toàn màn hình", icon: "arrow.up.left.and.arrow.down.right") {
                isFullScreen = true
            }

            Menu {
                Toggle(isOn: Binding(
                    get: { !store.focusedSoundOnly }, set: { store.setFocusedSoundOnly(!$0) }
                )) {
                    Label("Nghe tất cả tab cùng lúc", systemImage: "speaker.wave.2")
                }
                Button { store.toggleMute(tab) } label: {
                    Label(
                        tab.isMutedByUser ? "Bật tiếng tab này" : "Tắt tiếng tab này",
                        systemImage: tab.isMutedByUser ? "speaker" : "speaker.slash"
                    )
                }
                Divider()
                Button(action: tab.toggleDesktop) {
                    Label(
                        tab.isDesktop ? "Xem bản điện thoại" : "Xem bản máy tính",
                        systemImage: tab.isDesktop ? "iphone" : "desktopcomputer"
                    )
                }
                if let url = tab.url {
                    ShareLink(item: url) { Label("Chia sẻ trang", systemImage: "square.and.arrow.up") }
                }
            } label: {
                barIcon("ellipsis.circle")
            }
            .accessibilityLabel("Tuỳ chọn")
        }
    }

    private func barIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 18, weight: .medium))
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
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
