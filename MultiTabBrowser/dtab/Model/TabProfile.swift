import Foundation
import WebKit

/// Nơi tab cất cookie và đăng nhập.
enum TabProfile: Equatable {
    case standard
    case incognito
    /// Vùng riêng: đăng nhập nhiều tài khoản của cùng một trang cùng lúc.
    case container(UUID)

    init(containerID: UUID?) {
        self = containerID.map(TabProfile.container) ?? .standard
    }

    var containerID: UUID? {
        if case .container(let id) = self { return id }
        return nil
    }

    @MainActor private static var incognitoStore: WKWebsiteDataStore?

    @MainActor var dataStore: WKWebsiteDataStore {
        switch self {
        case .standard:
            return .default()
        case .incognito:
            // Các tab riêng tư dùng chung một kho trong bộ nhớ, mất hẳn khi đóng tab riêng tư cuối cùng.
            let store = Self.incognitoStore ?? .nonPersistent()
            Self.incognitoStore = store
            return store
        case .container(let id):
            if #available(iOS 17.0, *) { return WKWebsiteDataStore(forIdentifier: id) }
            return .default()
        }
    }

    @MainActor static func forgetIncognito() { incognitoStore = nil }
}
