import SwiftUI
import UniformTypeIdentifiers

struct STPViewerView: View {
    @Binding var pendingURL: URL?

    @StateObject private var controller = ModelSceneController()
    @State private var showImporter = false
    @State private var isLoading = false
    @State private var info: STEPBuildResult?
    @State private var loadError: String?
    @State private var includeCurved = false
    @AppStorage("frameRateUnlocked") private var frameRateUnlocked: Bool = true

    private var stpTypes: [UTType] {
        var types: [UTType] = []
        if let type = UTType(filenameExtension: "stp") { types.append(type) }
        if let type = UTType(filenameExtension: "step") { types.append(type) }
        return types.isEmpty ? [.data] : types
    }

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(colors: [
                    Color(red: 0.976, green: 0.980, blue: 0.988),
                    Color(red: 0.929, green: 0.940, blue: 0.961)
                ], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

                if controller.hasModel {
                    viewer
                } else {
                    EmptyStateView(
                        symbol: "cube.transparent",
                        title: "打开 STP 模型",
                        message: "支持 .stp / .step（ISO 10303-21）\n拖拽旋转、双指缩放，转速与屏幕刷新率自适应。",
                        actionTitle: "选择文件",
                        action: { showImporter = true }
                    )
                }

                if isLoading {
                    loadingOverlay
                }
            }
            .navigationTitle("三维预览")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        Button {
                            showImporter = true
                        } label: {
                            Label("导入 STP", systemImage: "square.and.arrow.down")
                        }
                        Toggle(isOn: $includeCurved) {
                            Label("曲面近似（较慢）", systemImage: "wand.and.stars")
                        }
                        if let pendingURL {
                            Button {
                                load(pendingURL)
                            } label: {
                                Label("重新载入 \(pendingURL.lastPathComponent)", systemImage: "arrow.clockwise")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                    }
                }
            }
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: stpTypes,
                          allowsMultipleSelection: false) { result in
                if case .success(let urls) = result, let url = urls.first {
                    pendingURL = url
                    load(url)
                }
            }
            .onChange(of: pendingURL) { url in
                if let url { load(url) }
            }
            .onChange(of: includeCurved) { _ in
                if let url = pendingURL { load(url) }
            }
            .onAppear {
                controller.setFrameRateUnlocked(frameRateUnlocked)
            }
            .onChange(of: frameRateUnlocked) { newValue in
                controller.setFrameRateUnlocked(newValue)
            }
            .alert("解析失败", isPresented: Binding(
                get: { loadError != nil },
                set: { if !$0 { loadError = nil } }
            )) {
                Button("好") { loadError = nil }
            } message: {
                Text(loadError ?? "")
            }
        }
    }

    // MARK: - 视图

    private var viewer: some View {
        ZStack {
            ModelSceneView(controller: controller)

            VStack {
                topBar
                Spacer()
                bottomBar
            }
            .padding(.horizontal, 14)
            .padding(.top, 6)
            .padding(.bottom, 10)
        }
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            fpsChip
            if let info {
                StatPill(icon: "triangle", title: "\(info.triangleCount) 面片", tint: Theme.inkSecondary)
                StatPill(icon: "square.stack.3d.up", title: "\(info.faceCount) 实体面", tint: Theme.inkSecondary)
            }
            Spacer(minLength: 0)
            Button {
                controller.resetCamera()
            } label: {
                Image(systemName: "viewfinder")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Theme.surface).shadow(color: Theme.shadow, radius: 8, y: 4))
            }
        }
    }

    private var fpsChip: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(controller.measuredFPS >= 100 ? Theme.mint : Theme.accent)
                .frame(width: 6, height: 6)
            Text("\(controller.measuredFPS) fps")
                .font(Theme.mono(11.5))
            Text(controller.isFrameRateUnlocked ? "自适应 \(controller.maxFPS)Hz" : "锁定 60Hz")
                .font(Theme.mono(11))
                .foregroundStyle(Theme.inkTertiary)
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Capsule().fill(Theme.surface).shadow(color: Theme.shadow, radius: 8, y: 4))
    }

    private var bottomBar: some View {
        HStack(spacing: 10) {
            controlButton(icon: controller.autoRotate ? "pause.fill" : "play.fill",
                          title: controller.autoRotate ? "旋转中" : "已暂停",
                          active: controller.autoRotate) {
                controller.autoRotate.toggle()
            }
            controlButton(icon: "grid",
                          title: "边线",
                          active: controller.showsEdges) {
                controller.showsEdges.toggle()
                controller.syncAppearance()
            }
            controlButton(icon: "square.dashed",
                          title: "线框",
                          active: controller.showsWireframe) {
                controller.showsWireframe.toggle()
                controller.syncAppearance()
            }
            controlButton(icon: "plus",
                          title: "导入",
                          active: false) {
                showImporter = true
            }
        }
        .padding(8)
        .background(
            Squircle(radius: 24)
                .fill(Theme.surface.opacity(0.92))
                .overlay(Squircle(radius: 24).strokeBorder(Theme.hairline, lineWidth: 1))
                .shadow(color: Theme.shadow, radius: 16, y: 8)
        )
    }

    private func controlButton(icon: String, title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                Text(title)
                    .font(Theme.body(10.5))
            }
            .foregroundStyle(active ? Theme.accent : Theme.inkSecondary)
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background(
                Squircle(radius: 16)
                    .fill(active ? Theme.accentSoft : Color.clear)
            )
        }
        .buttonStyle(.plain)
    }

    private var loadingOverlay: some View {
        VStack(spacing: 12) {
            ProgressView()
                .tint(Theme.accent)
                .scaleEffect(1.05)
            Text("正在解析 STEP 几何…")
                .font(Theme.body(13))
                .foregroundStyle(Theme.inkSecondary)
        }
        .padding(24)
        .background(Squircle(radius: 22).fill(Theme.surface))
        .shadow(color: Theme.shadow, radius: 20, y: 10)
    }

    // MARK: - 载入

    private func load(_ url: URL) {
        isLoading = true
        let curved = includeCurved

        let scoped = url.startAccessingSecurityScopedResource()
        let local = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(url.pathExtension.isEmpty ? "stp" : url.pathExtension)
        do {
            if FileManager.default.fileExists(atPath: local.path) {
                try FileManager.default.removeItem(at: local)
            }
            try FileManager.default.copyItem(at: url, to: local)
        } catch {
            if scoped { url.stopAccessingSecurityScopedResource() }
            isLoading = false
            loadError = "无法读取该文件：\(error.localizedDescription)"
            return
        }
        if scoped { url.stopAccessingSecurityScopedResource() }

        Task {
            do {
                let result = try await Task.detached(priority: .userInitiated) {
                    try STEPPipeline.build(url: local, includeCurvedFaces: curved)
                }.value
                await MainActor.run {
                    controller.load(result)
                    info = result
                    isLoading = false
                }
            } catch {
                await MainActor.run {
                    isLoading = false
                    loadError = error.localizedDescription
                }
            }
            try? FileManager.default.removeItem(at: local)
        }
    }
}
