import SwiftUI
import UIKit

struct SettingsView: View {
    @AppStorage("frameRateUnlocked") private var frameRateUnlocked: Bool = true
    @AppStorage("includeCurvedFaces") private var includeCurved: Bool = false
    @State private var maxFPS: Int = UIScreen.main.maximumFramesPerSecond

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    identityCard
                    animationCard
                    performanceCard
                    aboutCard
                }
                .padding(.horizontal, Theme.gutter)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("设置")
        }
    }

    private var identityCard: some View {
        HStack(spacing: 14) {
            AppIconTile(image: nil, fallbackSymbol: "aperture", size: 62)
            VStack(alignment: .leading, spacing: 4) {
                Text("Lumen")
                    .font(Theme.title(20))
                    .foregroundStyle(Theme.ink)
                Text("IPA 侧载工作台 · STP 三维预览")
                    .font(Theme.body(12.5))
                    .foregroundStyle(Theme.inkSecondary)
            }
            Spacer(minLength: 0)
        }
        .card(padding: 16)
    }

    private var animationCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "过渡动画", subtitle: "打开 / 关闭 App 使用 Genie 收拢效果")
            HStack {
                Text("时长")
                    .font(Theme.body(13.5))
                    .foregroundStyle(Theme.inkSecondary)
                Spacer()
                Text("160 ms · easeOut")
                    .font(Theme.mono(12))
                    .foregroundStyle(Theme.ink)
            }
            HStack {
                Text("实现")
                    .font(Theme.body(13.5))
                    .foregroundStyle(Theme.inkSecondary)
                Spacer()
                Text("逐行漏斗遮罩 + 等比收拢")
                    .font(Theme.mono(11.5))
                    .foregroundStyle(Theme.inkTertiary)
            }
            Text("系统接管 App 关闭的最后一帧，Lumen 在 scenePhase 变为 inactive 时先播放 160ms 的 Genie 收拢，再交还给 SpringBoard。")
                .font(Theme.body(11.5))
                .foregroundStyle(Theme.inkTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card(padding: 16)
    }

    private var performanceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "渲染", subtitle: "三维转速按时间积分，与刷新率解耦")
            Toggle(isOn: Binding(
                get: { frameRateUnlocked },
                set: { newValue in
                    frameRateUnlocked = newValue
                    NotificationCenter.default.post(name: .lumenFrameRateChanged, object: newValue)
                }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("跟随屏幕刷新率")
                        .font(Theme.body(13.5))
                        .foregroundStyle(Theme.ink)
                    Text("本机上限 \(maxFPS)Hz")
                        .font(Theme.mono(11))
                        .foregroundStyle(Theme.inkTertiary)
                }
            }
            .tint(Theme.accent)

            Toggle(isOn: $includeCurved) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("曲面近似")
                        .font(Theme.body(13.5))
                        .foregroundStyle(Theme.ink)
                    Text("把圆柱 / 圆锥面按边界三角化，复杂件会比较慢")
                        .font(Theme.mono(11))
                        .foregroundStyle(Theme.inkTertiary)
                }
            }
            .tint(Theme.accent)
        }
        .card(padding: 16)
    }

    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "关于自签", subtitle: "本 App 不保存任何证书，也不做联网校验")
            bullet("解包 IPA、读取 Info.plist、导出未签名 IPA 全部在本机完成。")
            bullet("签名步骤请用 Sideloadly / AltStore / ESign 等工具，配合你自己的 Apple ID 或证书。")
            bullet("免费开发者账号签出的 App 有效期 7 天，到期后重新签一次即可。")
        }
        .card(padding: 16)
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Circle()
                .fill(Theme.accent.opacity(0.5))
                .frame(width: 4, height: 4)
                .padding(.top, 7)
            Text(text)
                .font(Theme.body(12.5))
                .foregroundStyle(Theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension Notification.Name {
    static let lumenFrameRateChanged = Notification.Name("lumen.frameRate.changed")
}
