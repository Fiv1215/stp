import SwiftUI

struct IPADetailView: View {
    var item: SideloadItem

    @EnvironmentObject private var library: AppLibrary
    @Environment(\.dismiss) private var dismiss
    @State private var exportedURL: URL?
    @State private var isWorking = false
    @State private var localError: String?
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    header
                    infoCard
                    actionCard
                    guideCard
                }
                .padding(.horizontal, Theme.gutter)
                .padding(.top, 8)
                .padding(.bottom, 26)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                        .font(Theme.headline(14))
                        .foregroundStyle(Theme.accent)
                }
            }
            .confirmationDialog("删除这个安装包？", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("删除", role: .destructive) {
                    library.delete(item)
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("会同时删除本机解包出来的 Payload 副本。")
            }
            .alert("出错了", isPresented: Binding(
                get: { localError != nil },
                set: { if !$0 { localError = nil } }
            )) {
                Button("好") { localError = nil }
            } message: {
                Text(localError ?? "")
            }
        }
    }

    private var header: some View {
        VStack(spacing: 12) {
            AppIconTile(image: item.iconImage, size: 84)
                .shadow(color: Theme.shadow, radius: 16, x: 0, y: 8)
            VStack(spacing: 4) {
                Text(item.displayName)
                    .font(Theme.title(20))
                    .foregroundStyle(Theme.ink)
                Text(item.bundleID)
                    .font(Theme.mono(11.5))
                    .foregroundStyle(Theme.inkTertiary)
            }
            HStack(spacing: 8) {
                StatPill(icon: "number", title: "v\(item.version) (\(item.build))")
                StatPill(icon: "iphone", title: "iOS \(item.minimumOS)", tint: Theme.inkSecondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 6)
    }

    private var infoCard: some View {
        VStack(spacing: 0) {
            row("可执行包", item.appBundleName)
            divider
            row("原始体积", item.sizeText)
            divider
            row("签名状态", "未签名（待你自签）")
            divider
            row("导入时间", item.addedAt.formatted(date: .numeric, time: .shortened))
        }
        .card(padding: 4)
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .font(Theme.body(13.5))
                .foregroundStyle(Theme.inkSecondary)
            Spacer(minLength: 12)
            Text(value)
                .font(Theme.mono(12))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private var divider: some View {
        Rectangle()
            .fill(Theme.hairline)
            .frame(height: 1)
            .padding(.leading, 16)
    }

    private var actionCard: some View {
        VStack(spacing: 10) {
            if let exportedURL {
                ShareLink(item: exportedURL) {
                    HStack(spacing: 8) {
                        Image(systemName: "square.and.arrow.up")
                        Text("分享未签名 IPA")
                    }
                    .font(Theme.headline(15.5))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(Squircle(radius: Theme.radiusSmall).fill(Theme.mint))
                }

                Text(exportedURL.lastPathComponent)
                    .font(Theme.mono(11))
                    .foregroundStyle(Theme.inkTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else {
                Button {
                    prepare()
                } label: {
                    HStack(spacing: 8) {
                        if isWorking {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "shippingbox.and.arrow.backward")
                        }
                        Text(isWorking ? "正在打包…" : "打包成可自签 IPA")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(isWorking)
            }

            Button("删除安装包", role: .destructive) {
                confirmDelete = true
            }
            .buttonStyle(GhostButtonStyle(height: 46))
            .foregroundStyle(Color.red.opacity(0.8))
        }
        .card(padding: 14)
    }

    private var guideCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "接下来怎么签", subtitle: "任选一种，签名过程完全在你手上")
            ForEach(Array(Self.signingSteps.enumerated()), id: \.offset) { index, text in
                HStack(alignment: .top, spacing: 10) {
                    Text("\(index + 1)")
                        .font(Theme.mono(11))
                        .foregroundStyle(Theme.accent)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Theme.accentSoft))
                    Text(text)
                        .font(Theme.body(12.5))
                        .foregroundStyle(Theme.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .card(padding: 16)
    }

    private static let signingSteps: [String] = [
        "在「分享」里把 IPA 存到「文件」，或直接通过数据线把 IPA 拷到电脑。",
        "Windows / macOS 用 Sideloadly 载入 IPA，登录你的 Apple ID 即可自签安装（免费账号 7 天有效期）。",
        "也可以导入 ESign / Feather 这类设备端签名工具，用你自己的证书或描述文件签好后直接安装。",
        "想长期使用，建议用付费开发者证书（1 年）自签，或走 TrollStore 类永久签名方案。"
    ]

    private func prepare() {
        isWorking = true
        Task {
            do {
                let url = try await library.exportUnsigned(item)
                await MainActor.run {
                    exportedURL = url
                    isWorking = false
                }
            } catch {
                await MainActor.run {
                    localError = error.localizedDescription
                    isWorking = false
                }
            }
        }
    }
}
