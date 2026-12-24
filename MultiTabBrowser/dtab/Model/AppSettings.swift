import Combine
import Foundation

/// Vùng riêng có cookie tách biệt.
struct Container: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
}

/// Cài đặt riêng cho một trang web.
struct SiteSettings: Codable, Equatable {
    var blocksAds = true
    var allowsJavaScript = true
    /// nil nghĩa là theo cài đặt chung.
    var darkens: Bool?
    var textSize = 100
    var css = ""
}

@MainActor
final class AppSettings: ObservableObject {
    struct Values: Codable, Equatable {
        var searchEngine = SearchEngine.google
        var blocksAds = true
        var opensOtherApps = true
        var playsInBackground = true
        var darkensPages = false
        var showsSidebar = true
        var containers = [
            // Mã cố định, để dữ liệu của hai vùng có sẵn không bị lạc giữa các lần mở app.
            Container(id: UUID(uuidString: "6E0F5A52-3C1D-4B7E-9A64-0D1B7C5E2A01")!, name: "Công việc"),
            Container(id: UUID(uuidString: "6E0F5A52-3C1D-4B7E-9A64-0D1B7C5E2A02")!, name: "Mua sắm"),
        ]
        var sites: [String: SiteSettings] = [:]

        init() {}

        /// Thiếu khoá nào thì dùng mặc định, để bản app sau thêm cài đặt mà không mất cái cũ.
        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            func read<T: Decodable>(_ key: CodingKeys, _ target: inout T) {
                if let value = try? values.decode(T.self, forKey: key) { target = value }
            }
            read(.searchEngine, &searchEngine)
            read(.blocksAds, &blocksAds)
            read(.opensOtherApps, &opensOtherApps)
            read(.playsInBackground, &playsInBackground)
            read(.darkensPages, &darkensPages)
            read(.showsSidebar, &showsSidebar)
            read(.containers, &containers)
            read(.sites, &sites)
        }

        func site(for url: URL?) -> SiteSettings {
            url?.siteName.flatMap { sites[$0] } ?? SiteSettings()
        }

        mutating func setSite(_ site: SiteSettings, for url: URL?) {
            guard let name = url?.siteName else { return }
            sites[name] = site == SiteSettings() ? nil : site
        }

        func blocksAds(on url: URL?) -> Bool {
            blocksAds && site(for: url).blocksAds
        }

        func containerName(_ id: UUID?) -> String? {
            containers.first { $0.id == id }?.name
        }
    }

    static let shared = AppSettings(defaults: .standard)
    private static let key = "settings.v1"

    @Published var values: Values {
        didSet {
            guard values != oldValue, let data = try? JSONEncoder().encode(values) else { return }
            defaults.set(data, forKey: Self.key)
        }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        values = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(Values.self, from: $0) } ?? Values()
    }
}
