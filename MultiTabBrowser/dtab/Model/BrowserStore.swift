import Combine
import Foundation
import WebKit

@MainActor
final class BrowserStore: ObservableObject {
    /// Tab của mọi nhóm. Nhóm không hiện trên màn hình vẫn chạy.
    @Published private(set) var tabs: [BrowserTab]
    @Published private(set) var groups: [TabGroup]
    @Published private(set) var groupID: UUID
    /// Bật: chỉ tab đang chọn có tiếng, các tab khác vẫn chạy nhưng im. Tắt: mọi tab cùng có tiếng.
    @Published private(set) var focusedSoundOnly: Bool
    @Published private(set) var recentlyClosed: [SavedSession.Tab] = []

    private let defaults: UserDefaults
    private var pendingSave: Task<Void, Never>?
    private var soundChange: Task<Void, Never>?
    private weak var lastFocused: BrowserTab?
    /// Các tab đã báo cho tiện ích.
    private var announced: Set<UUID> = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let session = SavedSession.load(from: defaults) {
            tabs = session.tabs.map(BrowserTab.init(saved:))
            groups = session.groups
            groupID = session.groupID
            focusedSoundOnly = session.focusedSoundOnly
        } else {
            let tab = BrowserTab()
            let group = TabGroup(name: "Chính", panes: PaneArrangement(first: tab.id))
            tab.groupID = group.id
            tabs = [tab]
            groups = [group]
            groupID = group.id
            focusedSoundOnly = true
        }
        tabs.forEach(connect)
        refresh()
    }

    // MARK: Đang hiện gì

    private(set) var group: TabGroup {
        get { groups.first { $0.id == groupID } ?? groups[0] }
        set {
            guard let index = groups.firstIndex(where: { $0.id == newValue.id }) else { return }
            groups[index] = newValue
        }
    }

    var panes: PaneArrangement { group.panes }
    var groupTabs: [BrowserTab] { tabs(in: groupID) }

    var focusedTab: BrowserTab {
        let id = group.focused
        return tabs.first { $0.id == id } ?? tabs[0]
    }

    func isVisible(_ tab: BrowserTab) -> Bool { group.isOnScreen(tab.id) }

    func tabs(in group: UUID) -> [BrowserTab] { tabs.filter { $0.groupID == group } }

    private func docked(in group: TabGroup) -> [UUID] {
        tabs(in: group.id).map(\.id).filter { !group.isFloating($0) }
    }

    // MARK: Tab

    @discardableResult
    func newTab(
        url: URL? = nil, profile: TabProfile = .standard, floating: Bool = false, inBackground: Bool = false
    ) -> BrowserTab {
        let tab = BrowserTab(profile: profile, for: url)
        add(tab, floating: floating, inBackground: inBackground)
        if let url { tab.load(url) }
        return tab
    }

    func select(_ tab: BrowserTab) {
        guard tabs.contains(where: { $0 === tab }), focusedTab !== tab else { return }
        groupID = tab.groupID
        group.select(tab.id)
        refresh()
    }

    func close(_ tab: BrowserTab) {
        guard let index = tabs.firstIndex(where: { $0 === tab }),
              var home = groups.first(where: { $0.id == tab.groupID }) else { return }
        if !tab.isPrivate, tab.saved.url != nil {
            recentlyClosed = Array((recentlyClosed + [tab.saved]).suffix(20))
        }
        tabs.remove(at: index)
        home.dropFloat(tab.id)
        if docked(in: home).isEmpty { addBlank(to: home.id) }
        home.panes.remove(tab.id, remaining: docked(in: home))
        update(home)
        dispose(of: tab)
        refresh()
    }

    func reopenClosedTab() {
        guard let saved = recentlyClosed.popLast() else { return }
        let tab = BrowserTab(saved: saved)
        add(tab)
    }

    /// Dọn sạch: đóng mọi tab, xoá cookie, dữ liệu trang và lịch sử. Dấu trang vẫn còn.
    func closeAllAndClearData() async {
        let old = tabs
        let blank = BrowserTab()
        let group = TabGroup(name: "Chính", panes: PaneArrangement(first: blank.id))
        blank.groupID = group.id
        connect(blank)
        tabs = [blank]
        groups = [group]
        groupID = group.id
        old.forEach(dispose)
        recentlyClosed = []
        refresh()

        Library.shared.removeAll(in: .history)
        var stores = [WKWebsiteDataStore.default()]
        if #available(iOS 17.0, *) {
            stores += AppSettings.shared.values.containers.map { WKWebsiteDataStore(forIdentifier: $0.id) }
        }
        for store in stores {
            await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        }
    }

    func deleteContainer(_ container: Container) async {
        tabs.filter { $0.profile == .container(container.id) }.forEach(close)
        recentlyClosed.removeAll { $0.containerID == container.id }
        AppSettings.shared.values.containers.removeAll { $0.id == container.id }
        if #available(iOS 17.0, *) {
            await WKWebsiteDataStore(forIdentifier: container.id)
                .removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        }
    }

    // MARK: Bố cục

    func setPaneCount(_ count: Int) {
        while docked(in: group).count < count { addBlank(to: groupID) }
        group.panes.setCapacity(count, tabs: docked(in: group))
        removeHiddenBlanks()
        refresh()
    }

    /// Chỉ còn một ô, và ô đó là tab này.
    func maximize(_ tab: BrowserTab) {
        select(tab)
        setPaneCount(1)
    }

    func canSwap(_ tab: BrowserTab) -> Bool { !tab.isBlank || nextHidden(after: tab) != nil }

    /// Thay tab trong một ô hoặc cửa sổ bằng tab đang ẩn kế tiếp; hết tab ẩn thì mở tab mới.
    func swap(_ tab: BrowserTab) {
        guard canSwap(tab) else { return }
        let next = nextHidden(after: tab) ?? addBlank(to: groupID)
        group.replace(tab.id, with: next.id)
        removeHiddenBlanks()
        refresh()
    }

    /// Đi vòng theo thứ tự tab trong nhóm.
    private func nextHidden(after tab: BrowserTab) -> BrowserTab? {
        let list = groupTabs
        let start = list.firstIndex { $0 === tab } ?? 0
        return (list[start...] + list[..<start]).dropFirst().first { !isVisible($0) && !group.isFloating($0.id) }
    }

    // MARK: Cửa sổ nổi

    func float(_ tab: BrowserTab) {
        groupID = tab.groupID
        if docked(in: group).allSatisfy({ $0 == tab.id }) { addBlank(to: groupID) }
        group.float(tab.id, docked: docked(in: group).filter { $0 != tab.id })
        refresh()
    }

    func dock(_ tab: BrowserTab) {
        guard group.isFloating(tab.id) else { return }
        group.dock(tab.id)
        removeHiddenBlanks()
        refresh()
    }

    /// Mở cửa sổ nổi với tab đang ẩn kế tiếp, để xem mà không rời trang hiện tại.
    func popUp() {
        guard let next = nextHidden(after: focusedTab) else {
            newTab(floating: true)
            return
        }
        group.float(next.id, docked: docked(in: group).filter { $0 != next.id })
        refresh()
    }

    /// Cất cửa sổ nổi; tab vẫn còn trong danh sách.
    func closeWindow(_ tab: BrowserTab) {
        guard !tab.isBlank else { return close(tab) }
        group.dropFloat(tab.id)
        refresh()
    }

    /// Đưa cửa sổ nổi ra thành trang chính, chiếm cả màn hình.
    func enlarge(_ tab: BrowserTab) {
        dock(tab)
        maximize(tab)
    }

    func minimize(_ tab: BrowserTab) {
        group.minimize(tab.id)
        refresh()
    }

    func moveWindow(_ window: FloatingWindow) {
        group.update(window)
        scheduleSave()
    }

    // MARK: Nhóm

    func newGroup(named name: String) {
        let tab = BrowserTab()
        let group = TabGroup(name: name, panes: PaneArrangement(first: tab.id))
        tab.groupID = group.id
        connect(tab)
        tabs.append(tab)
        groups.append(group)
        groupID = group.id
        refresh()
    }

    func selectGroup(_ id: UUID) {
        guard id != groupID, groups.contains(where: { $0.id == id }) else { return }
        groupID = id
        refresh()
    }

    func renameGroup(_ id: UUID, to name: String) {
        guard let index = groups.firstIndex(where: { $0.id == id }), !name.isEmpty else { return }
        groups[index].name = name
        scheduleSave()
    }

    /// Đóng nhóm cùng mọi tab trong đó. Nhóm cuối cùng thì chỉ dọn tab.
    func closeGroup(_ id: UUID) {
        guard groups.count > 1 else { return tabs(in: id).forEach(close) }
        let old = tabs(in: id)
        tabs.removeAll { $0.groupID == id }
        groups.removeAll { $0.id == id }
        if groupID == id { groupID = groups[0].id }
        old.forEach(dispose)
        refresh()
    }

    func move(_ tab: BrowserTab, to id: UUID) {
        guard tab.groupID != id, var old = groups.first(where: { $0.id == tab.groupID }),
              var new = groups.first(where: { $0.id == id }) else { return }
        tab.groupID = id
        old.dropFloat(tab.id)
        if docked(in: old).isEmpty { addBlank(to: old.id) }
        old.panes.remove(tab.id, remaining: docked(in: old))
        new.activeFloat = nil
        new.panes.select(tab.id)
        update(old)
        update(new)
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

    /// App ra nền: iOS dừng video, còn ta cho phát tiếp phần tiếng.
    func keepPlaying() { tabs.forEach { $0.keepPlaying() } }

    // MARK: Nội bộ

    private func update(_ group: TabGroup) {
        if let index = groups.firstIndex(where: { $0.id == group.id }) { groups[index] = group }
    }

    private func add(_ tab: BrowserTab, floating: Bool = false, inBackground: Bool = false) {
        tab.groupID = groupID
        connect(tab)
        let index = tabs.firstIndex { $0 === focusedTab }.map { $0 + 1 } ?? tabs.count
        tabs.insert(tab, at: index)
        if floating {
            group.float(tab.id, docked: docked(in: group).filter { $0 != tab.id })
        } else if !inBackground {
            group.select(tab.id)
        }
        refresh()
    }

    @discardableResult
    private func addBlank(to group: UUID) -> BrowserTab {
        let tab = BrowserTab()
        tab.groupID = group
        connect(tab)
        tabs.append(tab)
        return tab
    }

    /// Bỏ các tab trống được tạo ra chỉ để lấp ô.
    private func removeHiddenBlanks() {
        let leftovers = groupTabs.filter { $0.isBlank && !group.isFloating($0.id) && !isVisible($0) }
        tabs.removeAll { tab in leftovers.contains { $0 === tab } }
        leftovers.forEach(dispose)
    }

    private func dispose(of tab: BrowserTab) {
        if #available(iOS 18.4, *) { extensions?.didClose(tab) }
        announced.remove(tab.id)
        tab.shutDown()
        if tab.isPrivate, !tabs.contains(where: \.isPrivate) { TabProfile.forgetIncognito() }
    }

    private func connect(_ tab: BrowserTab) {
        tab.onTouch = { [weak self, weak tab] in
            guard let self, let tab, self.isVisible(tab) else { return }
            self.select(tab)
        }
        tab.onChange = { [weak self, weak tab] in
            self?.scheduleSave()
            if #available(iOS 18.4, *), let tab { self?.extensions?.didChange(tab) }
        }
        tab.onClose = { [weak self, weak tab] in
            guard let self, let tab else { return }
            self.close(tab)
        }
        tab.onPopup = { [weak self, weak tab] configuration, isWindow in
            guard let self, let tab else { return nil }
            let popup = BrowserTab(popup: configuration, profile: tab.profile)
            self.add(popup, floating: isWindow)
            return popup.webView
        }
        tab.onOpenLink = { [weak self, weak tab] url, target in
            guard let self, let tab else { return }
            self.newTab(
                url: url, profile: target == .incognito ? .incognito : tab.profile, floating: target == .float
            )
        }
    }

    /// Đồng bộ trạng thái từng tab sau mỗi thay đổi.
    private func refresh() {
        let focused = focusedTab
        for tab in tabs { tab.setVisible(isVisible(tab)) }
        for tab in tabs { tab.showMuted(tab.isMutedByUser || (focusedSoundOnly && tab !== focused)) }
        applySound()
        scheduleSave()
        let opened = tabs.filter { !announced.contains($0.id) }
        announced.formUnion(opened.map(\.id))
        if #available(iOS 18.4, *) {
            opened.forEach { extensions?.didOpen($0) }
            if lastFocused !== focused { extensions?.didActivate(focused, previous: lastFocused) }
        }
        lastFocused = focused
    }

    @available(iOS 18.4, *)
    private var extensions: ExtensionHost? {
        ExtensionHost.shared.store === self ? .shared : nil
    }

    /// Tắt tiếng các tab cần im trước, chờ một nhịp rồi mới bật, để không có hai tab giành loa.
    private func applySound() {
        soundChange?.cancel()
        let mixes = !focusedSoundOnly
        for tab in tabs where tab.isMuted { tab.applySound(mixesWithOthers: mixes) }
        soundChange = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled, let self else { return }
            for tab in self.tabs { tab.applySound(mixesWithOthers: mixes) }
        }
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
            tabs: tabs.map(\.saved), groups: groups, groupID: groupID, focusedSoundOnly: focusedSoundOnly
        )
        .removing(Set(tabs.filter(\.isPrivate).map(\.id)))
        .save(to: defaults)
    }
}
