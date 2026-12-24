import SwiftUI

struct TabStrip: View {
    @EnvironmentObject private var store: BrowserStore
    let openTabList: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            BarButton(title: "Danh sách tab, nhóm \(store.group.name)", icon: "square.stack", action: openTabList)
                .padding(.leading, 4)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(store.groupTabs) { tab in
                            TabChip(
                                tab: tab,
                                isFocused: tab.id == store.focusedTab.id,
                                isVisible: store.isVisible(tab)
                            )
                            .id(tab.id)
                        }
                    }
                }
                .onChange(of: store.focusedTab.id) { id in
                    withAnimation { proxy.scrollTo(id, anchor: .center) }
                }
            }
            NewTabButton().padding(.trailing, 4)
        }
        .frame(height: 44)
    }
}

/// Bấm để mở tab thường, giữ lâu để chọn loại khác.
struct NewTabButton: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        Menu {
            Button { store.newTab(floating: true) } label: {
                Label("Tab nổi", systemImage: "macwindow.on.rectangle")
            }
            Button { store.newTab(profile: .incognito) } label: {
                Label("Tab riêng tư", systemImage: "eyeglasses")
            }
            if #available(iOS 17.0, *) {
                Section("Đăng nhập tách biệt") {
                    ForEach(settings.values.containers) { container in
                        Button { store.newTab(profile: .container(container.id)) } label: {
                            Label(container.name, systemImage: "person.crop.circle")
                        }
                    }
                }
            }
            if !store.recentlyClosed.isEmpty {
                Section {
                    Button(action: store.reopenClosedTab) {
                        Label("Mở lại tab vừa đóng", systemImage: "arrow.uturn.backward")
                    }
                }
            }
        } label: {
            BarIcon(name: "plus")
        } primaryAction: {
            store.newTab()
        }
        .accessibilityLabel("Mở tab mới")
        .accessibilityHint("Giữ lâu để mở tab nổi, tab riêng tư hoặc tab đăng nhập tách biệt")
    }
}

/// Các dấu hiệu nhỏ trước tên tab.
struct TabBadges: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject var tab: BrowserTab

    var body: some View {
        if tab.isPrivate {
            Image(systemName: "eyeglasses").accessibilityLabel("Riêng tư")
        } else if let name = AppSettings.shared.values.containerName(tab.profile.containerID) {
            Image(systemName: "person.crop.circle").accessibilityLabel("Vùng \(name)")
        }
        if store.group.isFloating(tab.id) {
            Image(systemName: "macwindow.on.rectangle").accessibilityLabel("Đang nổi")
        }
        if tab.isAsleep {
            Image(systemName: "moon.zzz").accessibilityLabel("Chưa tải")
        } else if tab.isMutedByUser {
            Image(systemName: "speaker.slash.fill").accessibilityLabel("Đã tắt tiếng")
        }
    }
}

private struct TabChip: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject var tab: BrowserTab
    let isFocused: Bool
    let isVisible: Bool

    var body: some View {
        HStack(spacing: 0) {
            Button { store.select(tab) } label: {
                HStack(spacing: 6) {
                    TabBadges(tab: tab)
                    Text(tab.displayTitle).lineLimit(1)
                }
                .font(.footnote.weight(isFocused ? .semibold : .regular))
                .frame(maxWidth: 150)
                .padding(.leading, 12)
                .frame(height: 34)
                .contentShape(Rectangle())
            }
            .accessibilityAddTraits(isFocused ? .isSelected : [])

            Button { store.close(tab) } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 32, height: 34)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Đóng \(tab.displayTitle)")
        }
        .buttonStyle(.plain)
        .fixedSize()
        .background(
            isFocused ? Color.accentColor.opacity(0.2) : Color(.tertiarySystemFill),
            in: RoundedRectangle(cornerRadius: 10)
        )
        .opacity(isVisible ? 1 : 0.65)
    }
}
