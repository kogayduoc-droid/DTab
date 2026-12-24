import SwiftUI

/// Màu, chữ và mặt kính dùng chung cho cả app.
enum Theme {
    static let ink = Color(light: 0x17181C, dark: 0xF3F4F8)
    static let secondary = Color(light: 0x33364A, dark: 0xB9BDD0)
    static let glass = Color(UIColor { UIColor(white: 1, alpha: $0.userInterfaceStyle == .dark ? 0.12 : 0.42) })
    static let edge = Color(UIColor { UIColor(white: 1, alpha: $0.userInterfaceStyle == .dark ? 0.24 : 0.85) })
    static let shadow = Color(red: 0.12, green: 0.12, blue: 0.27).opacity(0.18)

    private static let tabColors = [
        Color(light: 0xFFD9C7, dark: 0x6B3A27),
        Color(light: 0xC9E7D8, dark: 0x28533F),
        Color(light: 0xFFE79A, dark: 0x5F4D12),
        Color(light: 0xD6DCFF, dark: 0x343C73),
    ]

    static func color(_ index: Int) -> Color { tabColors[index % tabColors.count] }

    /// Tự to nhỏ theo cỡ chữ người dùng đặt trong iOS.
    static func font(_ size: CGFloat, bold: Bool = false) -> Font {
        .custom(bold ? "Lexend-Bold" : "Lexend-Regular", size: size)
    }
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(UIColor { UIColor(rgb: $0.userInterfaceStyle == .dark ? dark : light) })
    }
}

private extension UIColor {
    convenience init(rgb: UInt32) {
        func part(_ shift: UInt32) -> CGFloat { CGFloat((rgb >> shift) & 0xFF) / 255 }
        self.init(red: part(16), green: part(8), blue: part(0), alpha: 1)
    }
}

// MARK: - Hình nền

private struct CanvasSizeKey: EnvironmentKey { static let defaultValue = CGSize(width: 390, height: 844) }

extension EnvironmentValues {
    /// Cỡ của cả cửa sổ app, tính luôn vùng tai thỏ.
    var canvasSize: CGSize {
        get { self[CanvasSizeKey.self] }
        set { self[CanvasSizeKey.self] = newValue }
    }
}

/// Bốn vệt màu loang. Vẽ theo toạ độ của cửa sổ, nên nhiều mảnh nền đặt ở các chỗ khác nhau vẫn
/// khớp liền thành một tấm.
struct Wallpaper: View {
    @Environment(\.canvasSize) private var canvas

    private static let base = Color(light: 0xE9ECF5, dark: 0x14151C)
    /// Vẽ từ dưới lên. `reach` là tỉ lệ so với khoảng cách tới góc xa nhất.
    private static let spots: [(color: Color, center: UnitPoint, reach: CGFloat)] = [
        (Color(light: 0x7FE0C4, dark: 0x1C5E4D), UnitPoint(x: 0.85, y: 0.92), 0.42),
        (Color(light: 0xC79BFF, dark: 0x4E2D80), UnitPoint(x: 0.25, y: 0.88), 0.45),
        (Color(light: 0x8FB8FF, dark: 0x234277), UnitPoint(x: 0.92, y: 0.34), 0.48),
        (Color(light: 0xFFB38A, dark: 0x6E3A20), UnitPoint(x: 0.12, y: 0.18), 0.42),
    ]

    var body: some View {
        GeometryReader { proxy in
            let origin = proxy.frame(in: .global).origin
            Canvas { context, size in
                let area = Path(CGRect(origin: .zero, size: size))
                context.fill(area, with: .color(Self.base))
                for spot in Self.spots {
                    let x = canvas.width * spot.center.x, y = canvas.height * spot.center.y
                    let farthest = hypot(max(x, canvas.width - x), max(y, canvas.height - y))
                    context.fill(area, with: .radialGradient(
                        Gradient(colors: [spot.color, spot.color.opacity(0)]),
                        center: CGPoint(x: x - origin.x, y: y - origin.y),
                        startRadius: 0, endRadius: farthest * spot.reach
                    ))
                }
            }
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

// MARK: - Mặt kính

/// Bóng đổ chỉ ở phía ngoài hình, để không làm đục mặt kính trong suốt.
struct OuterShadow<S: Shape>: View {
    let shape: S

    var body: some View {
        ZStack {
            shape.fill(.black).shadow(color: Theme.shadow, radius: 14, y: 10)
            shape.fill(.black).blendMode(.destinationOut)
        }
        .compositingGroup()
        .allowsHitTesting(false)
    }
}

extension View {
    /// `blurs`: bật khi mặt kính nằm trên trang web. Trên hình nền thì không cần làm mờ.
    func glass<S: InsettableShape>(in shape: S, blurs: Bool = false) -> some View {
        background {
            ZStack {
                OuterShadow(shape: shape)
                if blurs { shape.fill(.ultraThinMaterial) }
                shape.fill(Theme.glass)
                shape.strokeBorder(
                    LinearGradient(colors: [Theme.edge, Theme.edge.opacity(0.5)], startPoint: .top, endPoint: .bottom)
                )
            }
        }
    }

    /// Nền và chữ của các bảng: cài đặt, dấu trang, danh sách tab.
    func themedList() -> some View {
        scrollContentBackground(.hidden)
            .background { Wallpaper().ignoresSafeArea() }
            .environment(\.font, Theme.font(16))
    }
}

/// Biểu tượng có chữ nhỏ bên dưới, như trên thanh công cụ.
struct ToolLabel: View {
    let title: String
    let icon: String
    var showsTitle = true

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .frame(height: 22)
            if showsTitle { Text(title).font(Theme.font(11)).lineLimit(1).minimumScaleFactor(0.8) }
        }
        .foregroundStyle(Theme.ink)
        .frame(minWidth: 44, minHeight: showsTitle ? 48 : 40)
        .contentShape(Rectangle())
        .accessibilityElement()
        .accessibilityLabel(title)
    }
}
