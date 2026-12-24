import CoreGraphics
import Foundation

/// Tab nào đang nằm ở ô nào. Chỉ là dữ liệu thuần, không dính tới giao diện.
struct PaneArrangement: Equatable, Codable {
    static let capacities = [1, 2, 4, 6]

    /// Số ô tối đa của bố cục đang chọn.
    private(set) var capacity: Int
    /// Các tab đang hiện trên màn hình, theo thứ tự ô.
    private(set) var visible: [UUID]
    /// Tab đang được điều khiển bởi thanh địa chỉ. Luôn nằm trong `visible`.
    private(set) var focused: UUID

    init(first: UUID) {
        capacity = 1
        visible = [first]
        focused = first
    }

    /// Đưa tab ra màn hình: dùng ô trống nếu còn, nếu không thì thay ô đang chọn.
    mutating func select(_ id: UUID) {
        if !visible.contains(id) {
            if visible.count < capacity {
                visible.append(id)
            } else if let index = visible.firstIndex(of: focused) {
                visible[index] = id
            }
        }
        focused = id
    }

    /// Cho tab khác vào đúng ô này.
    mutating func replace(_ id: UUID, with new: UUID) {
        guard let index = visible.firstIndex(of: id), !visible.contains(new) else { return }
        visible[index] = new
        focused = new
    }

    /// Gỡ tab vừa đóng. `remaining` là các tab còn lại và không được rỗng.
    mutating func remove(_ id: UUID, remaining: [UUID]) {
        guard let index = visible.firstIndex(of: id) else { return }
        if let replacement = remaining.last(where: { !visible.contains($0) }) {
            visible[index] = replacement
        } else {
            visible.remove(at: index)
        }
        if focused == id {
            focused = visible[min(index, visible.count - 1)]
        }
    }

    mutating func setCapacity(_ newValue: Int, tabs: [UUID]) {
        capacity = newValue
        if visible.count > newValue {
            var kept = Array(visible.prefix(newValue))
            if !kept.contains(focused) { kept[newValue - 1] = focused }
            visible = kept
        } else {
            let hidden = tabs.filter { !visible.contains($0) }
            visible += hidden.prefix(newValue - visible.count)
        }
    }

    /// Phiên đã lưu có thể hỏng; chỉ dùng khi mọi thứ khớp với danh sách tab.
    func isValid(for tabs: [UUID]) -> Bool {
        Self.capacities.contains(capacity)
            && (1...capacity).contains(visible.count)
            && Set(visible).count == visible.count
            && visible.allSatisfy(tabs.contains)
            && visible.contains(focused)
    }
}

enum PaneGrid {
    static let spacing: CGFloat = 6

    /// Chia đều vùng hiển thị. Hàng cuối thiếu ô thì các ô trong hàng đó giãn ra.
    static func frames(count: Int, in size: CGSize) -> [CGRect] {
        guard count > 0, size.width > 0, size.height > 0 else { return [] }
        let landscape = size.width > size.height
        let columns: Int
        switch count {
        case 1: columns = 1
        case 2: columns = landscape ? 2 : 1
        case 3, 4: columns = 2
        default: columns = landscape ? 3 : 2
        }
        let rows = (count + columns - 1) / columns
        let height = (size.height - spacing * CGFloat(rows - 1)) / CGFloat(rows)

        return (0..<count).map { index in
            let row = index / columns
            let inRow = min(columns, count - row * columns)
            let width = (size.width - spacing * CGFloat(inRow - 1)) / CGFloat(inRow)
            return CGRect(
                x: CGFloat(index % columns) * (width + spacing),
                y: CGFloat(row) * (height + spacing),
                width: width,
                height: height
            )
        }
    }
}
