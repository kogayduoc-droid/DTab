import Combine
import Foundation

struct SavedPage: Codable, Equatable, Identifiable {
    var id = UUID()
    var url: URL
    var title: String
    var date = Date()

    var displayTitle: String { title.isEmpty ? url.absoluteString : title }
}

/// Dấu trang, danh sách đọc sau và lịch sử. Tất cả chỉ nằm trên máy.
@MainActor
final class Library: ObservableObject {
    enum Section: String, CaseIterable, Identifiable {
        case bookmarks = "Dấu trang", readingList = "Đọc sau", history = "Lịch sử"
        var id: String { rawValue }
    }

    static let shared = Library(file: URL.applicationSupportDirectory.appendingPathComponent("library.json"))
    private static let historyLimit = 2000

    @Published private var pages: [String: [SavedPage]]
    private let file: URL
    private var pendingSave: Task<Void, Never>?

    init(file: URL) {
        self.file = file
        pages = (try? Data(contentsOf: file))
            .flatMap { try? JSONDecoder().decode([String: [SavedPage]].self, from: $0) } ?? [:]
    }

    /// Mới nhất nằm trước.
    subscript(section: Section) -> [SavedPage] {
        pages[String(describing: section)] ?? []
    }

    func contains(_ url: URL?, in section: Section) -> Bool {
        self[section].contains { $0.url == url }
    }

    func add(_ url: URL, title: String, to section: Section) {
        var list = self[section]
        // Lịch sử chỉ gộp khi tải lại đúng trang vừa xem; hai mục kia không có trang trùng.
        if section == .history {
            if list.first?.url == url { list.removeFirst() }
        } else {
            list.removeAll { $0.url == url }
        }
        list.insert(SavedPage(url: url, title: title), at: 0)
        set(section == .history ? Array(list.prefix(Self.historyLimit)) : list, for: section)
    }

    func toggle(_ url: URL, title: String, in section: Section) {
        if contains(url, in: section) {
            set(self[section].filter { $0.url != url }, for: section)
        } else {
            add(url, title: title, to: section)
        }
    }

    func remove(_ page: SavedPage, from section: Section) {
        set(self[section].filter { $0.id != page.id }, for: section)
    }

    func removeAll(in section: Section) { set([], for: section) }

    /// Gợi ý khi gõ địa chỉ: dấu trang trước, rồi tới lịch sử.
    func suggestions(for text: String, limit: Int = 6) -> [SavedPage] {
        let words = text.lowercased().split(separator: " ")
        guard !words.isEmpty else { return [] }
        var seen = Set<URL>()
        var result: [SavedPage] = []
        for section in [Section.bookmarks, .readingList, .history] {
            for page in self[section] where !seen.contains(page.url) {
                let content = (page.title + " " + page.url.absoluteString).lowercased()
                guard words.allSatisfy({ content.contains($0) }) else { continue }
                seen.insert(page.url)
                result.append(page)
                if result.count == limit { return result }
            }
        }
        return result
    }

    private func set(_ list: [SavedPage], for section: Section) {
        pages[String(describing: section)] = list
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            if !Task.isCancelled { self?.saveNow() }
        }
    }

    func saveNow() {
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try? JSONEncoder().encode(pages).write(to: file, options: .atomic)
    }
}
