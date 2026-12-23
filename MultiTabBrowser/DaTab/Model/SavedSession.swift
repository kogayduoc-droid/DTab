import Foundation

/// Những gì được giữ lại giữa hai lần mở app.
struct SavedSession: Codable {
    struct Tab: Codable {
        var id: UUID
        var url: URL?
        var title: String
        var isMuted: Bool
        var isDesktop: Bool
    }

    static let key = "session.v1"

    var tabs: [Tab]
    var panes: PaneArrangement
    var focusedSoundOnly: Bool

    static func load(from defaults: UserDefaults) -> SavedSession? {
        guard let text = defaults.string(forKey: key),
              let session = try? JSONDecoder().decode(SavedSession.self, from: Data(text.utf8)),
              session.panes.isValid(for: session.tabs.map(\.id)) else { return nil }
        return session
    }

    func save(to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(String(decoding: data, as: UTF8.self), forKey: Self.key)
    }
}
