import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var store: BrowserStore
    @ObservedObject private var library = Library.shared
    @Environment(\.dismiss) private var dismiss
    @State private var section = Library.Section.bookmarks
    @State private var filter = ""
    @State private var asksToClear = false

    private var pages: [SavedPage] {
        guard !filter.isEmpty else { return library[section] }
        return library[section].filter {
            ($0.title + " " + $0.url.absoluteString).localizedCaseInsensitiveContains(filter)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Picker("Mục", selection: $section) {
                    ForEach(Library.Section.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)

                if pages.isEmpty {
                    Text(filter.isEmpty ? "Chưa có gì ở đây." : "Không tìm thấy.").foregroundStyle(.secondary)
                }
                ForEach(pages) { page in
                    Button { open(page) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(page.displayTitle).lineLimit(1)
                            HStack {
                                Text(page.url.siteName ?? "").lineLimit(1)
                                Spacer()
                                Text(page.date, format: .relative(presentation: .named))
                            }
                            .font(Theme.font(12))
                            .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Mở trong tab mới") { store.newTab(url: page.url); dismiss() }
                        Button("Mở trong cửa sổ nổi") { store.newTab(url: page.url, floating: true); dismiss() }
                        ShareLink("Chia sẻ", item: page.url)
                    }
                }
                .onDelete { offsets in
                    let removed = offsets.map { pages[$0] }
                    removed.forEach { library.remove($0, from: section) }
                }
                if section == .history && !library[.history].isEmpty {
                    Button("Xoá toàn bộ lịch sử", role: .destructive) { asksToClear = true }
                }
            }
            .searchable(text: $filter, prompt: "Tìm")
            .navigationTitle(section.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .closable()
            .themedList()
            .confirmationDialog("Xoá toàn bộ lịch sử?", isPresented: $asksToClear, titleVisibility: .visible) {
                Button("Xoá lịch sử", role: .destructive) { library.removeAll(in: .history) }
            }
        }
    }

    private func open(_ page: SavedPage) {
        store.focusedTab.load(page.url)
        dismiss()
    }
}

struct DownloadsView: View {
    @ObservedObject private var downloads = Downloads.shared

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if downloads.items.isEmpty {
                        Text("Chưa tải tệp nào từ lúc mở app.").foregroundStyle(.secondary)
                    }
                    ForEach(downloads.items, content: row)
                } footer: {
                    Text("Tệp nằm trong app Tệp, mục “Trên iPhone”, thư mục dtab.")
                }
            }
            .navigationTitle("Tệp đã tải")
            .navigationBarTitleDisplayMode(.inline)
            .closable()
            .themedList()
        }
    }

    private func row(_ item: Downloads.Item) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.name).lineLimit(1)
                switch item.state {
                case .running: ProgressView(value: item.progress)
                case .finished: Text("Đã tải xong").font(Theme.font(12)).foregroundStyle(.secondary)
                case .failed(let reason): Text(reason).font(Theme.font(12)).foregroundStyle(.red)
                }
            }
            Spacer()
            switch item.state {
            case .running:
                Button { downloads.cancel(item) } label: { Image(systemName: "xmark.circle") }
                    .accessibilityLabel("Huỷ tải \(item.name)")
            case .finished:
                ShareLink(item: item.file) { Image(systemName: "square.and.arrow.up") }
                    .accessibilityLabel("Chia sẻ \(item.name)")
            case .failed:
                EmptyView()
            }
        }
        .buttonStyle(.borderless)
        .swipeActions {
            Button("Xoá", role: .destructive) { downloads.remove(item) }
        }
    }
}
