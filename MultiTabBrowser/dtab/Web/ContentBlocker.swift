import Combine
import Foundation
import WebKit

/// Tải các danh sách chặn quảng cáo, biên dịch cho WebKit và tự cập nhật.
@MainActor
final class ContentBlocker: ObservableObject {
    struct Source: Identifiable {
        let id: String
        let name: String
        let address: String
    }

    enum Status: Equatable {
        case waiting, updating
        case ready(rules: Int, updated: Date)
        case failed(String)
    }

    static let shared = ContentBlocker()
    static let sources = [
        Source(id: "easylist", name: "EasyList (quảng cáo)", address: "https://easylist.to/easylist/easylist.txt"),
        Source(id: "easyprivacy", name: "EasyPrivacy (theo dõi)", address: "https://easylist.to/easylist/easyprivacy.txt"),
        Source(
            id: "abpvn", name: "ABPVN (trang Việt Nam)",
            address: "https://raw.githubusercontent.com/abpvn/abpvn/master/filter/abpvn.txt"
        ),
    ]
    private static let refreshInterval: TimeInterval = 4 * 24 * 3600

    @Published private(set) var lists: [String: WKContentRuleList] = [:]
    @Published private(set) var status: [String: Status] = [:]

    private struct Record: Codable {
        var rules: Int
        var updated: Date
    }
    private var hasStarted = false

    /// Dùng ngay bản đã biên dịch, rồi cập nhật ngầm nếu đã cũ.
    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        Task {
            for source in Self.sources {
                guard let record = record(for: source),
                      let list = try? await WKContentRuleListStore.default()?.contentRuleList(forIdentifier: source.id)
                else { continue }
                lists[source.id] = list
                status[source.id] = .ready(rules: record.rules, updated: record.updated)
            }
            await update(onlyIfStale: true)
        }
    }

    func update(onlyIfStale: Bool = false) async {
        for source in Self.sources {
            if onlyIfStale, lists[source.id] != nil, let record = record(for: source),
               Date().timeIntervalSince(record.updated) < Self.refreshInterval { continue }
            if status[source.id] == .updating { continue }
            status[source.id] = .updating
            do {
                try await update(source)
            } catch {
                // Bản cũ vẫn dùng được thì giữ nguyên.
                if let record = record(for: source), lists[source.id] != nil {
                    status[source.id] = .ready(rules: record.rules, updated: record.updated)
                } else {
                    status[source.id] = .failed(error.localizedDescription)
                }
            }
        }
    }

    /// Test dùng một danh sách nhỏ thay cho bản tải từ mạng.
    func useForTesting(_ list: WKContentRuleList) { lists = ["test": list] }

    private func update(_ source: Source) async throws {
        guard let url = URL(string: source.address) else { return }
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let converted = await Task.detached(priority: .utility) {
            FilterList.webKitRules(from: String(decoding: data, as: UTF8.self))
        }.value
        guard let converted,
              let list = try await WKContentRuleListStore.default()?.compileContentRuleList(
                  forIdentifier: source.id, encodedContentRuleList: converted.json
              ) else { throw URLError(.cannotParseResponse) }
        lists[source.id] = list
        let record = Record(rules: converted.count, updated: Date())
        UserDefaults.standard.set(try? JSONEncoder().encode(record), forKey: "blocklist." + source.id)
        status[source.id] = .ready(rules: record.rules, updated: record.updated)
    }

    private func record(for source: Source) -> Record? {
        UserDefaults.standard.data(forKey: "blocklist." + source.id)
            .flatMap { try? JSONDecoder().decode(Record.self, from: $0) }
    }
}
