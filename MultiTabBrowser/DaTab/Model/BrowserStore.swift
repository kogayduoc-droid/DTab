import Combine
import Foundation
import WebKit

@MainActor
final class BrowserStore: ObservableObject {
    @Published private(set) var tabs: [BrowserTab]
    @Published private(set) var panes: PaneArrangement
    /// Chỉ tab đang chọn có tiếng; các tab khác vẫn chạy nhưng im lặng.
    @Published private(set) var focusedSoundOnly: Bool

    private let defaults: UserDefaults
    private var pendingSave: Task<Void, Never>?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let session = SavedSession.load(from: defaults) {
            tabs = session.tabs.map(BrowserTab.init(saved:))
            panes = session.panes
            focusedSoundOnly = session.focusedSoundOnly
        } else {
            let tab = BrowserTab()
            tabs = [tab]
            panes = PaneArrangement(first: tab.id)
            focusedSoundOnly = true
        }
        tabs.forEach(connect)
        refresh()
    }

    var focusedTab: BrowserTab {
        tabs.first { $0.id == panes.focused } ?? tabs[0]
    }

    func isVisible(_ tab: BrowserTab) -> Bool {
        panes.visible.contains(tab.id)
    }

    // MARK: Tab

    @discardableResult
    func newTab(url: URL? = nil) -> BrowserTab {
        let tab = BrowserTab()
        add(tab)
        if let url { tab.load(url) }
        return tab
    }

    func select(_ tab: BrowserTab) {
        guard panes.focused != tab.id else { return }
        panes.select(tab.id)
        refresh()
    }

    func close(_ tab: BrowserTab) {
        guard let index = tabs.firstIndex(where: { $0.id == tab.id }) else { return }
        if tabs.count == 1 {
            let blank = BrowserTab()
            connect(blank)
            tabs.append(blank)
        }
        tabs.remove(at: index)
        panes.remove(tab.id, remaining: tabs.map(\.id))
        tab.shutDown()
        refresh()
    }

    // MARK: Bố cục

    func setPaneCount(_ count: Int) {
        while tabs.count < count {
            let tab = BrowserTab()
            connect(tab)
            tabs.append(tab)
        }
        panes.setCapacity(count, tabs: tabs.map(\.id))

        // Bỏ các tab trống được tạo ra chỉ để lấp ô.
        let leftovers = tabs.filter { $0.isBlank && !isVisible($0) }
        tabs.removeAll { tab in leftovers.contains { $0.id == tab.id } }
        leftovers.forEach { $0.shutDown() }
        refresh()
    }

    // MARK: Âm thanh

    func setFocusedSoundOnly(_ enabled: Bool) {
        focusedSoundOnly = enabled
        refresh()
    }

    func toggleMute(_ tab: BrowserTab) {
        tab.isMutedByUser.toggle()
        refresh()
    }

    // MARK: Nội bộ

    private func add(_ tab: BrowserTab) {
        connect(tab)
        let index = tabs.firstIndex { $0.id == panes.focused }.map { $0 + 1 } ?? tabs.count
        tabs.insert(tab, at: index)
        panes.select(tab.id)
        refresh()
    }

    private func connect(_ tab: BrowserTab) {
        tab.onTouch = { [weak self, weak tab] in
            guard let self, let tab, self.isVisible(tab) else { return }
            self.select(tab)
        }
        tab.onChange = { [weak self] in self?.scheduleSave() }
        tab.onClose = { [weak self, weak tab] in
            guard let self, let tab else { return }
            self.close(tab)
        }
        tab.onPopup = { [weak self] configuration in
            guard let self else { return nil }
            let popup = BrowserTab(popup: configuration)
            self.add(popup)
            return popup.webView
        }
    }

    /// Đồng bộ trạng thái từng tab sau mỗi thay đổi.
    private func refresh() {
        for tab in tabs { tab.setVisible(isVisible(tab)) }

        // Tắt tiếng trước rồi mới bật, để không lúc nào có hai tab giành loa.
        let muted = tabs.filter { $0.isMutedByUser || (focusedSoundOnly && $0.id != panes.focused) }
        let audible = tabs.filter { tab in !muted.contains { $0.id == tab.id } }
        muted.forEach { $0.setMuted(true) }
        audible.forEach { $0.setMuted(false) }
        scheduleSave()
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    func saveNow() {
        SavedSession(
            tabs: tabs.map(\.saved),
            panes: panes,
            focusedSoundOnly: focusedSoundOnly
        ).save(to: defaults)
    }
}
