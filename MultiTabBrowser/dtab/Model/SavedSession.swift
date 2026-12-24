import Foundation

/// Những gì được giữ lại giữa hai lần mở app. Tab riêng tư không bao giờ nằm trong đây.
struct SavedSession: Codable {
    struct Tab: Codable, Equatable, Identifiable {
        var id: UUID
        var url: URL?
        var title: String
        var isMuted: Bool
        var isDesktop: Bool
        var groupID: UUID?
        var containerID: UUID?
    }

    static let key = "session.v2"

    var tabs: [Tab]
    var groups: [TabGroup]
    var groupID: UUID
    var focusedSoundOnly: Bool

    static func load(from defaults: UserDefaults) -> SavedSession? {
        guard let session = decode(SavedSession.self, key, defaults) ?? migrated(from: defaults) else { return nil }
        let isValid = session.groups.contains { $0.id == session.groupID }
            && session.groups.allSatisfy { group in
                group.isValid(for: session.tabs.filter { $0.groupID == group.id }.map(\.id))
            }
        return isValid ? session : nil
    }

    /// Bỏ hẳn các tab riêng tư mà bố cục còn lại vẫn hợp lệ.
    func removing(_ ids: Set<UUID>) -> SavedSession {
        var copy = self
        copy.tabs.removeAll { ids.contains($0.id) }
        for index in copy.groups.indices {
            var group = copy.groups[index]
            for id in ids { group.dropFloat(id) }
            var docked = copy.tabs.filter { $0.groupID == group.id && !group.isFloating($0.id) }.map(\.id)
            if docked.isEmpty {
                let blank = Tab(id: UUID(), url: nil, title: "", isMuted: false, isDesktop: false, groupID: group.id)
                copy.tabs.append(blank)
                docked = [blank.id]
            }
            for id in ids { group.panes.remove(id, remaining: docked) }
            copy.groups[index] = group
        }
        return copy
    }

    func save(to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(String(decoding: data, as: UTF8.self), forKey: Self.key)
    }

    /// Bản đầu tiên của app chưa có nhóm tab.
    private struct Version1: Codable {
        var tabs: [Tab]
        var panes: PaneArrangement
        var focusedSoundOnly: Bool
    }

    private static func migrated(from defaults: UserDefaults) -> SavedSession? {
        guard var old = decode(Version1.self, "session.v1", defaults) else { return nil }
        let group = TabGroup(name: "Chính", panes: old.panes)
        for index in old.tabs.indices { old.tabs[index].groupID = group.id }
        return SavedSession(
            tabs: old.tabs, groups: [group], groupID: group.id, focusedSoundOnly: old.focusedSoundOnly
        )
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ key: String, _ defaults: UserDefaults) -> T? {
        defaults.string(forKey: key).flatMap { try? JSONDecoder().decode(type, from: Data($0.utf8)) }
    }
}
