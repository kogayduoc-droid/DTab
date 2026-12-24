import Foundation

/// Một nhóm tab có bố cục ô và cửa sổ nổi riêng.
struct TabGroup: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var panes: PaneArrangement
    /// Từ dưới lên trên.
    var floats: [FloatingWindow] = []
    /// Cửa sổ nổi đang được thanh địa chỉ điều khiển; nil nghĩa là ô đang chọn.
    var activeFloat: UUID?

    var focused: UUID { activeFloat ?? panes.focused }

    func isFloating(_ id: UUID) -> Bool { floats.contains { $0.id == id } }

    func isOnScreen(_ id: UUID) -> Bool {
        panes.visible.contains(id) || floats.contains { $0.id == id && !$0.isMinimized }
    }

    /// `docked` là các tab còn lại không nổi, và không được rỗng.
    mutating func float(_ id: UUID, docked: [UUID]) {
        guard !isFloating(id) else { return }
        panes.remove(id, remaining: docked)
        floats.append(FloatingWindow(id: id, order: floats.count))
        activeFloat = id
    }

    mutating func dock(_ id: UUID) {
        dropFloat(id)
        panes.select(id)
    }

    mutating func dropFloat(_ id: UUID) {
        floats.removeAll { $0.id == id }
        if activeFloat == id { activeFloat = nil }
    }

    /// Đổi tab trong một ô hoặc cửa sổ nổi, giữ nguyên chỗ và cỡ.
    mutating func replace(_ id: UUID, with new: UUID) {
        guard let index = floats.firstIndex(where: { $0.id == id }) else {
            activeFloat = nil
            return panes.replace(id, with: new)
        }
        floats[index] = FloatingWindow(id: new, frame: floats[index].frame)
        activeFloat = new
    }

    mutating func minimize(_ id: UUID) {
        guard let index = floats.firstIndex(where: { $0.id == id }) else { return }
        floats[index].isMinimized = true
        // Nép vào mép phải (khung thật luôn được giữ trong màn hình) cho đỡ che trang.
        floats[index].frame.origin.x = 10_000
        if activeFloat == id { activeFloat = nil }
    }

    /// Chọn tab: cửa sổ nổi được mở lại và đưa lên trên cùng, tab thường vào ô.
    mutating func select(_ id: UUID) {
        if let index = floats.firstIndex(where: { $0.id == id }) {
            var window = floats.remove(at: index)
            window.isMinimized = false
            floats.append(window)
            activeFloat = id
        } else {
            activeFloat = nil
            panes.select(id)
        }
    }

    mutating func update(_ window: FloatingWindow) {
        guard let index = floats.firstIndex(where: { $0.id == window.id }) else { return }
        floats[index] = window
    }

    func isValid(for tabs: [UUID]) -> Bool {
        let floating = floats.map(\.id)
        return panes.isValid(for: tabs)
            && Set(floating).count == floating.count
            && floating.allSatisfy { tabs.contains($0) && !panes.visible.contains($0) }
            && activeFloat.map(floating.contains) ?? true
    }
}
