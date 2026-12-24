import SwiftUI

struct TabStrip: View {
    @EnvironmentObject private var store: BrowserStore

    var body: some View {
        HStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(store.tabs) { tab in
                            TabChip(
                                tab: tab,
                                isFocused: tab.id == store.panes.focused,
                                isVisible: store.isVisible(tab)
                            )
                            .id(tab.id)
                        }
                    }
                    .padding(.horizontal, 12)
                }
                .onChange(of: store.panes.focused) { id in
                    withAnimation { proxy.scrollTo(id, anchor: .center) }
                }
            }
            BarButton(title: "Mở tab mới", icon: "plus") { store.newTab() }
                .padding(.trailing, 4)
        }
        .frame(height: 44)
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
                    if tab.isAsleep {
                        Image(systemName: "moon.zzz").accessibilityLabel("Chưa tải")
                    } else if tab.isMutedByUser {
                        Image(systemName: "speaker.slash.fill").accessibilityLabel("Đã tắt tiếng")
                    }
                    Text(tab.displayTitle).lineLimit(1)
                }
                .font(.footnote.weight(isFocused ? .semibold : .regular))
                .frame(maxWidth: 130)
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
