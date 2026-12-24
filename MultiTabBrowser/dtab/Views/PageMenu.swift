import SwiftUI

/// Menu ⋯: việc làm với trang đang mở, rồi tới các mục chung của app.
struct PageMenu: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var library = Library.shared
    @ObservedObject var tab: BrowserTab
    @Binding var sheet: BrowserView.Sheet?

    var body: some View {
        Menu {
            if let url = tab.url, url.isWebPage {
                Section {
                    save(url, to: .bookmarks, icon: "bookmark", add: "Thêm dấu trang", remove: "Bỏ dấu trang")
                    save(url, to: .readingList, icon: "text.badge.plus", add: "Đọc sau", remove: "Bỏ khỏi Đọc sau")
                    ShareLink(item: url) { Label("Chia sẻ trang", systemImage: "square.and.arrow.up") }
                }
                Section {
                    item("Chế độ đọc", "doc.plaintext") { tab.readArticle { sheet = .reader($0) } }
                    item("Tìm trong trang", "magnifyingglass", action: tab.find)
                    item("Dịch sang tiếng Việt", "character.bubble", action: tab.translate)
                    item("Hình trong hình", "pip.enter", action: tab.togglePictureInPicture)
                    item(
                        tab.isDesktop ? "Xem bản điện thoại" : "Xem bản máy tính",
                        tab.isDesktop ? "iphone" : "desktopcomputer", action: tab.toggleDesktop
                    )
                    item("Cài đặt cho trang này", "slider.horizontal.3") { sheet = .site }
                }
            }
            Section {
                Toggle(isOn: Binding(
                    get: { !store.focusedSoundOnly }, set: { store.setFocusedSoundOnly(!$0) }
                )) {
                    Label("Nghe tất cả tab cùng lúc", systemImage: "speaker.wave.2")
                }
                item(
                    tab.isMutedByUser ? "Bật tiếng tab này" : "Tắt tiếng tab này",
                    tab.isMutedByUser ? "speaker" : "speaker.slash"
                ) { store.toggleMute(tab) }
            }
            if #available(iOS 18.4, *) { ExtensionMenu(tab: tab) }
            Section {
                item("Dấu trang và lịch sử", "book") { sheet = .library }
                item("Tệp đã tải", "arrow.down.circle") { sheet = .downloads }
                item("Cài đặt", "gearshape") { sheet = .settings }
            }
        } label: {
            BarIcon(name: "ellipsis.circle")
        }
        .accessibilityLabel("Tuỳ chọn")
    }

    private func item(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Label(title, systemImage: icon) }
    }

    private func save(
        _ url: URL, to section: Library.Section, icon: String, add: String, remove: String
    ) -> some View {
        let isSaved = library.contains(url, in: section)
        return item(isSaved ? remove : add, isSaved ? "checkmark" : icon) {
            library.toggle(url, title: tab.title, in: section)
        }
    }
}

@available(iOS 18.4, *)
private struct ExtensionMenu: View {
    @ObservedObject private var host = ExtensionHost.shared
    @ObservedObject var tab: BrowserTab

    var body: some View {
        Section {
            if let package = ExtensionPackage.downloadURL(forStorePage: tab.url) {
                Button { Task { await host.install(from: package, over: tab.webView) } } label: {
                    Label("Cài tiện ích trên trang này", systemImage: "puzzlepiece.extension")
                }
            }
            if !tab.isPrivate {
                ForEach(host.actions(for: tab), id: \.id) { item in
                    Button { host.performAction(item.id, in: tab) } label: {
                        Label(item.name, systemImage: "puzzlepiece.extension")
                    }
                }
            }
        }
    }
}
