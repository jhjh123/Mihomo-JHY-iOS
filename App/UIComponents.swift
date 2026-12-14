// 通用小部件：卡片、按钮、标签行。五个页面都用这几个，保证观感一致
import SwiftUI

/// 圆角卡片
struct Card<Content: View>: View {
    let theme: AppTheme
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.card))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(theme == .night ? Color.white.opacity(0.08) : Color.black.opacity(0.06), lineWidth: 1)
        )
    }
}

/// 卡片小标题
struct CardTitle: View {
    let theme: AppTheme
    let text: String

    var body: some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .foregroundColor(theme.subtext)
    }
}

/// 主按钮
struct PrimaryButton: View {
    let theme: AppTheme
    let title: String
    var enabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(enabled ? theme.accent : theme.subtext.opacity(0.35)))
                .foregroundColor(.white)
        }
        .disabled(!enabled)
    }
}

/// 次要按钮（描边）
struct GhostButton: View {
    let theme: AppTheme
    let title: String
    var enabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(theme.accent.opacity(enabled ? 0.9 : 0.3), lineWidth: 1))
                .foregroundColor(enabled ? theme.accent : theme.subtext)
        }
        .disabled(!enabled)
    }
}

/// 左标题右数值的一行
struct InfoRow: View {
    let theme: AppTheme
    let key: String
    let value: String

    var body: some View {
        HStack(alignment: .top) {
            Text(key).font(.subheadline).foregroundColor(theme.subtext)
            Spacer(minLength: 12)
            Text(value)
                .font(.subheadline.weight(.medium))
                .foregroundColor(theme.text)
                .multilineTextAlignment(.trailing)
        }
    }
}

/// 页面外壳：统一底色 + 标题 + 滚动内容
struct PageShell<Content: View>: View {
    let theme: AppTheme
    let title: String
    let subtitle: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack {
            theme.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let subtitle = subtitle {
                        Text(subtitle)
                            .font(.footnote)
                            .foregroundColor(theme.subtext)
                    }
                    content()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.large)
    }
}
