import SwiftUI

/// Mọi tab trong nhóm dưới dạng thẻ, thay chỗ trang web khi bấm "Các tab".
struct TabGrid: View {
    @EnvironmentObject private var store: BrowserStore
    let close: () -> Void
    let openList: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("\(store.groupTabs.count) tab đang mở")
                        .font(Theme.font(20, bold: true))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    groupMenu
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    ForEach(store.groupTabs) { tab in
                        TabCard(tab: tab, isFocused: tab.id == store.focusedTab.id) {
                            store.select(tab)
                            close()
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 20)
        }
        .foregroundStyle(Theme.ink)
        .background { Wallpaper() }
    }

    private var groupMenu: some View {
        Menu {
            Picker("Nhóm", selection: Binding(get: { store.groupID }, set: store.selectGroup)) {
                ForEach(store.groups) { Text($0.name).tag($0.id) }
            }
            Button(action: openList) { Label("Tìm tab, quản lý nhóm", systemImage: "list.bullet") }
        } label: {
            HStack(spacing: 6) {
                Text(store.group.name).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .semibold))
            }
            .font(Theme.font(13))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .glass(in: Capsule())
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Nhóm \(store.group.name)")
    }
}

private struct TabCard: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject var tab: BrowserTab
    let isFocused: Bool
    let open: () -> Void
    @State private var image: UIImage?

    private let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                TabBadges(tab: tab).font(.system(size: 11))
                Text(tab.displayTitle).font(Theme.font(13)).lineLimit(1)
                Spacer(minLength: 0)
                Button { store.close(tab) } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Đóng \(tab.displayTitle)")
            }
            .padding(.leading, 12)
            .background(Theme.color(tab.colorIndex))

            Button(action: open) {
                Color.clear
                    .frame(height: 120)
                    .overlay(alignment: .top) {
                        if let image { Image(uiImage: image).resizable().scaledToFill() }
                    }
                    .overlay {
                        if image == nil {
                            Text(tab.url?.siteName ?? "Mở tab này")
                                .font(Theme.font(13))
                                .foregroundStyle(Theme.secondary)
                                .lineLimit(1)
                                .padding(.horizontal, 8)
                        }
                    }
                    .clipped()
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Mở \(tab.displayTitle)")
            .accessibilityAddTraits(isFocused ? .isSelected : [])
        }
        .buttonStyle(.plain)
        .clipShape(shape)
        .glass(in: shape)
        .overlay {
            if isFocused { shape.strokeBorder(Theme.ink, lineWidth: 2).allowsHitTesting(false) }
        }
        .contentShape(.contextMenuPreview, shape)
        .contextMenu { TabActions(tab: tab) }
        .onAppear {
            image = tab.lastSnapshot
            tab.snapshot { if let new = $0 { image = new } }
        }
    }
}
