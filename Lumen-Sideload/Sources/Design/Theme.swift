import SwiftUI

/// 全局视觉规范：浅色主题 + 苹果简约 R 角。
enum Theme {

    // MARK: - 动效
    /// 打开 / 关闭 App 的 Genie 过渡时长（毫秒级精度，160ms）。
    static let genieDuration: Double = 0.16

    // MARK: - 色彩
    static let background = Color(red: 0.957, green: 0.961, blue: 0.969)
    static let surface = Color.white
    static let surfaceAlt = Color(red: 0.976, green: 0.980, blue: 0.988)
    static let ink = Color(red: 0.076, green: 0.082, blue: 0.098)
    static let inkSecondary = Color(red: 0.447, green: 0.463, blue: 0.502)
    static let inkTertiary = Color(red: 0.663, green: 0.678, blue: 0.706)
    static let accent = Color(red: 0.118, green: 0.427, blue: 0.976)
    static let accentSoft = Color(red: 0.906, green: 0.933, blue: 1.000)
    static let hairline = Color.black.opacity(0.055)
    static let shadow = Color.black.opacity(0.055)
    static let mint = Color(red: 0.129, green: 0.702, blue: 0.518)
    static let amber = Color(red: 0.949, green: 0.604, blue: 0.161)

    // MARK: - 尺寸
    static let radius: CGFloat = 24
    static let radiusSmall: CGFloat = 16
    static let radiusTiny: CGFloat = 12
    static let gutter: CGFloat = 18

    // MARK: - 字体
    static func title(_ size: CGFloat = 28) -> Font { .system(size: size, weight: .bold, design: .default) }
    static func headline(_ size: CGFloat = 16) -> Font { .system(size: size, weight: .semibold) }
    static func body(_ size: CGFloat = 14) -> Font { .system(size: size, weight: .regular) }
    static func mono(_ size: CGFloat = 12) -> Font { .system(size: size, weight: .medium, design: .monospaced) }
}

/// R 角（连续曲率）圆角矩形，用于统一视觉。
struct Squircle: InsettableShape {
    var radius: CGFloat = Theme.radius
    var insetAmount: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        RoundedRectangle(cornerRadius: max(0, radius - insetAmount), style: .continuous)
            .path(in: rect.insetBy(dx: insetAmount, dy: insetAmount))
    }

    func inset(by amount: CGFloat) -> Squircle {
        var copy = self
        copy.insetAmount += amount
        return copy
    }
}
