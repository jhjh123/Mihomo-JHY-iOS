// 主题：和 Windows 版一样给几套能直接选的配色，不改布局只换颜色
// 用最朴素的 Color(red:green:blue:) 构造，避免依赖 Assets 资源（巨魔包里没带 Assets.car 也能显示）
import SwiftUI

enum AppTheme: String, CaseIterable, Identifiable {
    case ink = "浅灰"
    case night = "夜幕"
    case teal = "青绿"
    case amber = "暖橙"
    case navy = "藏蓝"
    case rose = "玫瑰"

    var id: String { rawValue }
    var title: String { rawValue }

    /// 页面底色
    var background: Color {
        switch self {
        case .ink:   return Color(red: 0.960, green: 0.965, blue: 0.972)
        case .night: return Color(red: 0.086, green: 0.094, blue: 0.110)
        case .teal:  return Color(red: 0.933, green: 0.976, blue: 0.969)
        case .amber: return Color(red: 0.996, green: 0.969, blue: 0.933)
        case .navy:  return Color(red: 0.933, green: 0.945, blue: 0.976)
        case .rose:  return Color(red: 0.980, green: 0.945, blue: 0.953)
        }
    }

    /// 卡片底色
    var card: Color {
        switch self {
        case .night: return Color(red: 0.129, green: 0.141, blue: 0.161)
        default:     return Color.white
        }
    }

    /// 点缀色（按钮、选中项、状态点）
    var accent: Color {
        switch self {
        case .ink:   return Color(red: 0.129, green: 0.451, blue: 0.435)
        case .night: return Color(red: 0.290, green: 0.784, blue: 0.716)
        case .teal:  return Color(red: 0.055, green: 0.545, blue: 0.482)
        case .amber: return Color(red: 0.831, green: 0.478, blue: 0.129)
        case .navy:  return Color(red: 0.180, green: 0.337, blue: 0.678)
        case .rose:  return Color(red: 0.729, green: 0.278, blue: 0.400)
        }
    }

    /// 正文字色
    var text: Color {
        self == .night ? Color(red: 0.902, green: 0.914, blue: 0.929) : Color(red: 0.129, green: 0.141, blue: 0.161)
    }

    /// 次要文字
    var subtext: Color {
        self == .night ? Color(red: 0.612, green: 0.639, blue: 0.678) : Color(red: 0.451, green: 0.467, blue: 0.502)
    }

    /// 主题存储键：用 UserDefaults，跟主 App 与扩展都不冲突
    static let storageKey = "MihomoJHY.theme"

    static func load() -> AppTheme {
        let raw = UserDefaults.standard.string(forKey: storageKey) ?? ""
        return AppTheme(rawValue: raw) ?? .teal
    }

    func save() {
        UserDefaults.standard.set(rawValue, forKey: AppTheme.storageKey)
    }
}
