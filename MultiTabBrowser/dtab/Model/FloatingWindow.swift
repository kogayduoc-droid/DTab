import CoreGraphics
import Foundation

/// Một tab tách ra thành cửa sổ nổi, có thể kéo, đổi cỡ và thu thành bong bóng.
struct FloatingWindow: Codable, Equatable, Identifiable {
    static let minimumSize = CGSize(width: 200, height: 220)
    static let bubbleSize: CGFloat = 56

    let id: UUID
    var frame: CGRect
    var isMinimized = false

    init(id: UUID, frame: CGRect) {
        self.id = id
        self.frame = frame
    }

    /// Cửa sổ mới nằm góc dưới bên phải màn hình iPhone, lệch dần để không đè khít lên nhau.
    init(id: UUID, order: Int) {
        self.id = id
        let step = CGFloat(order % 5) * 28
        frame = CGRect(x: 130 - step, y: 280 - step, width: 232, height: 320)
    }

    func moved(by translation: CGSize) -> FloatingWindow {
        var copy = self
        copy.frame.origin.x += translation.width
        copy.frame.origin.y += translation.height
        return copy
    }

    func resized(by translation: CGSize) -> FloatingWindow {
        var copy = self
        copy.frame.size.width = max(Self.minimumSize.width, frame.width + translation.width)
        copy.frame.size.height = max(Self.minimumSize.height, frame.height + translation.height)
        return copy
    }

    /// Khung thật trên màn hình: luôn nằm trọn trong vùng hiển thị, kể cả sau khi xoay máy.
    func frame(in stage: CGSize) -> CGRect {
        var size = CGSize(width: min(frame.width, stage.width), height: min(frame.height, stage.height))
        if isMinimized { size = CGSize(width: Self.bubbleSize, height: Self.bubbleSize) }
        return CGRect(
            x: min(max(0, frame.minX), max(0, stage.width - size.width)),
            y: min(max(0, frame.minY), max(0, stage.height - size.height)),
            width: size.width,
            height: size.height
        )
    }

    /// Ghi lại chỗ đứng thật, để lần kéo sau không bắt đầu từ một điểm ngoài màn hình.
    func settled(in stage: CGSize) -> FloatingWindow {
        let shown = frame(in: stage)
        var copy = self
        copy.frame.origin = shown.origin
        if !isMinimized { copy.frame.size = shown.size }
        return copy
    }
}
