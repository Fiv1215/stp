import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject private var library: AppLibrary
    @State private var showImporter = false
    @State private var selected: SideloadItem?
    @State private var search = ""

    private var ipaType: UTType { UTType(filenameExtension: "ipa") ?? .data }

    private var filtered: [SideloadItem] {
        guard !search.trimmingCharacters(in: .whitespaces).isEmpty else { return library.items }
        return library.items.filter {
            $0.displayName.localizedCaseInsensitiveContains(search)
                || $0.bundleID.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 16) {
                    overviewCard
                    if library.items.isEmpty {
                        EmptyStateView(
                            symbol: "shippingbox",
                            title: "还没有 IPA",
                            message: "从「文件」或 AirDrop 导入 .ipa\n解包、校验、打包成可自签的安装包都在本机完成。",
                            actionTitle: "导入 IPA",
                            action: { showImporter = true }
                        )
                        .frame(height: 360)
                    } else {
                        LazyVStack(spacing: 12) {
                            ForEach(filtered) { item in
                                Button { selected = item } label: {
                                    AppRow(item: item)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    hintCard
                }
                .padding(.horizontal, Theme.gutter)
                .padding(.top, 6)
                .padding(.bottom, 28)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("资料库")
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "搜索名称或 Bundle ID")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showImporter = true
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(Theme.surface))
                    }
                }
            }
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: [ipaType],
                          allowsMultipleSelection: true) { result in
                handleImport(result)
            }
            .sheet(item: $selected) { item in
                IPADetailView(item: item)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(30)
            }
            .alert("出错了", isPresented: Binding(
                get: { library.errorMessage != nil },
                set: { if !$0 { library.errorMessage = nil } }
            )) {
                Button("好") { library.errorMessage = nil }
            } message: {
                Text(library.errorMessage ?? "")
            }
        }
    }

    // MARK: - 概览

    private var overviewCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("自签工作台")
                        .font(Theme.title(22))
                        .foregroundStyle(Theme.ink)
                    Text("解包 · 校验 · 打包，一条流程走完")
                        .font(Theme.body(12.5))
                        .foregroundStyle(Theme.inkSecondary)
                }
                Spacer()
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }

            HStack(spacing: 10) {
                metric(title: "\(library.items.count)", caption: "安装包", icon: "square.stack.3d.up")
                metric(title: library.totalSizeText, caption: "占用", icon: "internaldrive")
            }
        }
        .card(padding: 20)
    }

    private func metric(title: String, caption: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                Text(caption)
                    .font(Theme.body(12))
            }
            .foregroundStyle(Theme.inkSecondary)

            Text(title)
                .font(Theme.headline(19))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Squircle(radius: Theme.radiusSmall).fill(Theme.surfaceAlt))
    }

    private var hintCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.shield")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 38, height: 38)
                .background(Squircle(radius: 12).fill(Theme.accentSoft))
            VStack(alignment: .leading, spacing: 3) {
                Text("签名在你手上")
                    .font(Theme.headline(13.5))
                    .foregroundStyle(Theme.ink)
                Text("App 只负责解包与重新打包，不会上传任何文件，也不会保存证书。")
                    .font(Theme.body(12))
                    .foregroundStyle(Theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .card(padding: 14)
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            Task {
                for url in urls {
                    do {
                        try await library.importIPA(from: url)
                    } catch {
                        library.errorMessage = error.localizedDescription
                    }
                }
            }
        case .failure(let error):
            library.errorMessage = error.localizedDescription
        }
    }
}

// MARK: - 行

struct AppRow: View {
    var item: SideloadItem

    var body: some View {
        HStack(spacing: 14) {
            AppIconTile(image: item.iconImage, size: 54)

            VStack(alignment: .leading, spacing: 5) {
                Text(item.displayName)
                    .font(Theme.headline(15.5))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)

                HStack(spacing: 6) {
                    Text("v\(item.version)")
                        .font(Theme.mono(11))
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Theme.accentSoft))

                    Text(item.bundleID)
                        .font(Theme.mono(11))
                        .foregroundStyle(Theme.inkTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Text("iOS \(item.minimumOS) · \(item.sizeText) · 未签名")
                    .font(Theme.body(11.5))
                    .foregroundStyle(Theme.inkTertiary)
            }

            Spacer(minLength: 0)

            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Theme.inkTertiary.opacity(0.8))
        }
        .padding(14)
        .background(Squircle(radius: Theme.radius).fill(Theme.surface))
        .overlay(Squircle(radius: Theme.radius).strokeBorder(Theme.hairline, lineWidth: 1))
        .shadow(color: Theme.shadow, radius: 14, x: 0, y: 8)
    }
}
