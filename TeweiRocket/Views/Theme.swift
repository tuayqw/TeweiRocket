import SwiftUI

/// Material You 式柔和配色：浅色背景 + 主题色点缀、大圆角卡片。
/// 布局借鉴 FlClash 安卓版的形态，代码与素材均为原创。
enum AppTheme {
    static let accent = Color(red: 0.20, green: 0.45, blue: 0.95)
    static let accentSoft = Color(red: 0.20, green: 0.45, blue: 0.95).opacity(0.12)
    static let cardCornerRadius: CGFloat = 20

    static func latencyColor(_ ms: Int?) -> Color {
        guard let ms, ms >= 0 else { return .secondary }
        if ms < 200 { return .green }
        if ms < 500 { return .orange }
        return .red
    }
}

struct CardBackground: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous)
                    .fill(colorScheme == .dark
                          ? Color(.secondarySystemBackground)
                          : Color(.systemBackground))
                    .shadow(color: Color.black.opacity(colorScheme == .dark ? 0 : 0.05),
                            radius: 10, x: 0, y: 2)
            )
    }
}

extension View {
    func cardStyle() -> some View {
        modifier(CardBackground())
    }

    /// 页面底色：浅灰蓝（深色模式自动适配）
    func pageBackground() -> some View {
        background(Color(.systemGroupedBackground).ignoresSafeArea())
    }
}

/// 外观模式：跟随系统 / 浅色 / 深色
enum AppearanceMode: String, CaseIterable {
    case system
    case light
    case dark

    var displayName: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}
