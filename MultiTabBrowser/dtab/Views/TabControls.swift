import SwiftUI

/// Bấm để mở tab thường, giữ lâu để chọn loại khác.
struct NewTabButton: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var settings = AppSettings.shared
    let didOpen: () -> Void

    var body: some View {
        Menu {
            Button { open { store.newTab(floating: true) } } label: {
                Label("Tab nổi", systemImage: "macwindow.on.rectangle")
            }
            Button { open { store.newTab(profile: .incognito) } } label: {
                Label("Tab riêng tư", systemImage: "eyeglasses")
            }
            if #available(iOS 17.0, *) {
                Section("Đăng nhập tách biệt") {
                    ForEach(settings.values.containers) { container in
                        Button { open { store.newTab(profile: .container(container.id)) } } label: {
                            Label(container.name, systemImage: "person.crop.circle")
                        }
                    }
                }
            }
            if !store.recentlyClosed.isEmpty {
                Section {
                    Button { open(store.reopenClosedTab) } label: {
                        Label("Mở lại tab vừa đóng", systemImage: "arrow.uturn.backward")
                    }
                }
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(Theme.ink)
                .frame(width: 44, height: 44)
                .glass(in: Circle())
                .contentShape(Circle())
        } primaryAction: {
            open { store.newTab() }
        }
        .accessibilityLabel("Mở tab mới")
        .accessibilityHint("Giữ lâu để mở tab nổi, tab riêng tư hoặc tab đăng nhập tách biệt")
    }

    private func open(_ action: () -> Void) {
        action()
        didOpen()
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
        if tab.isAsleep {
            Image(systemName: "moon.zzz").accessibilityLabel("Chưa tải")
        } else if tab.isMutedByUser {
            Image(systemName: "speaker.slash.fill").accessibilityLabel("Đã tắt tiếng")
        }
    }
}

/// Các mục khi giữ lâu trên một tab, ở bất cứ đâu tab đó xuất hiện.
struct TabActions: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject var tab: BrowserTab

    var body: some View {
        Button { store.toggleMute(tab) } label: {
            Label(
                tab.isMutedByUser ? "Bật tiếng" : "Tắt tiếng",
                systemImage: tab.isMutedByUser ? "speaker.wave.2" : "speaker.slash"
            )
        }
        if store.group.isFloating(tab.id) {
            Button { store.dock(tab) } label: { Label("Gắn vào ô", systemImage: "rectangle.inset.filled") }
        } else {
            Button { store.float(tab) } label: {
                Label("Tách thành cửa sổ nổi", systemImage: "macwindow.on.rectangle")
            }
        }
        if store.groups.count > 1 {
            Menu("Chuyển sang nhóm") {
                ForEach(store.groups.filter { $0.id != tab.groupID }) { group in
                    Button(group.name) { store.move(tab, to: group.id) }
                }
            }
        }
        Button(role: .destructive) { store.close(tab) } label: { Label("Đóng tab", systemImage: "xmark") }
    }
}
