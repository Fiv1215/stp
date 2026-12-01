import SwiftUI

// MARK: - 卡片

struct CardModifier: ViewModifier {
    var padding: CGFloat = 18

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                Squircle(radius: Theme.radius)
                    .fill(Theme.surface)
            )
            .overlay(
                Squircle(radius: Theme.radius)
                    .strokeBorder(Theme.hairline, lineWidth: 1)
            )
            .shadow(color: Theme.shadow, radius: 18, x: 0, y: 10)
    }
}

extension View {
    func card(padding: CGFloat = 18) -> some View {
        modifier(CardModifier(padding: padding))
    }
}

// MARK: - 小标签

struct StatPill: View {
    var icon: String
    var title: String
    var tint: Color = Theme.accent

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
            Text(title)
                .font(Theme.mono(11.5))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            Capsule(style: .continuous).fill(tint.opacity(0.10))
        )
    }
}

struct SectionHeader: View {
    var title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(Theme.headline(15))
                .foregroundStyle(Theme.ink)
            if let subtitle {
                Text(subtitle)
                    .font(Theme.body(12.5))
                    .foregroundStyle(Theme.inkSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 按钮

struct PrimaryButtonStyle: ButtonStyle {
    var height: CGFloat = 50

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.headline(15.5))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(
                Squircle(radius: Theme.radiusSmall)
                    .fill(Theme.accent)
                    .opacity(configuration.isPressed ? 0.82 : 1)
            )
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct GhostButtonStyle: ButtonStyle {
    var height: CGFloat = 50

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.headline(15))
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(
                Squircle(radius: Theme.radiusSmall)
                    .fill(Theme.surfaceAlt)
                    .overlay(Squircle(radius: Theme.radiusSmall).stroke(Theme.hairline, lineWidth: 1))
            )
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

// MARK: - 图标块

struct AppIconTile: View {
    var image: UIImage?
    var fallbackSymbol: String = "shippingbox.fill"
    var size: CGFloat = 56

    var body: some View {
        ZStack {
            Squircle(radius: size * 0.28)
                .fill(Theme.accentSoft)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .clipShape(Squircle(radius: size * 0.28))
            } else {
                Image(systemName: fallbackSymbol)
                    .font(.system(size: size * 0.4, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }
        }
        .frame(width: size, height: size)
        .overlay(
            Squircle(radius: size * 0.28)
                .stroke(Theme.hairline, lineWidth: 1)
        )
    }
}

// MARK: - 空状态

struct EmptyStateView: View {
    var symbol: String
    var title: String
    var message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Squircle(radius: 26)
                    .fill(Theme.surface)
                    .frame(width: 92, height: 92)
                    .shadow(color: Theme.shadow, radius: 16, x: 0, y: 8)
                Image(systemName: symbol)
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(Theme.accent)
            }
            .padding(.bottom, 4)

            Text(title)
                .font(Theme.headline(17))
                .foregroundStyle(Theme.ink)

            Text(message)
                .font(Theme.body(13.5))
                .foregroundStyle(Theme.inkSecondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)

            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(PrimaryButtonStyle(height: 46))
                    .frame(maxWidth: 220)
                    .padding(.top, 6)
            }
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
