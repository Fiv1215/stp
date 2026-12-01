import SwiftUI

struct RootView: View {
    @EnvironmentObject private var library: AppLibrary
    @Environment(\.scenePhase) private var scenePhase

    @State private var tab: AppTab = .library
    @State private var pendingSTP: URL?
    /// 0 = 完全展开，1 = 收进底部锚点（Genie 起点）。
    @State private var genieProgress: CGFloat = 1
    @State private var didLaunch = false

    enum AppTab: Hashable {
        case library, viewer, settings
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            TabView(selection: $tab) {
                LibraryView()
                    .tabItem { Label("资料库", systemImage: "shippingbox") }
                    .tag(AppTab.library)

                STPViewerView(pendingURL: $pendingSTP)
                    .tabItem { Label("三维预览", systemImage: "cube.transparent") }
                    .tag(AppTab.viewer)

                SettingsView()
                    .tabItem { Label("设置", systemImage: "slider.horizontal.3") }
                    .tag(AppTab.settings)
            }
            .modifier(GenieEffect(progress: genieProgress, origin: .bottom))
        }
        .onAppear {
            guard !didLaunch else { return }
            didLaunch = true
            // 打开 App：从底部锚点 Genie 展开，160ms
            genieProgress = 1
            withAnimation(.easeOut(duration: Theme.genieDuration)) {
                genieProgress = 0
            }
        }
        .onChange(of: scenePhase) { phase in
            switch phase {
            case .inactive:
                // 关闭 / 进入后台前的收拢，160ms
                withAnimation(.easeIn(duration: Theme.genieDuration)) {
                    genieProgress = 1
                }
            case .active:
                withAnimation(.easeOut(duration: Theme.genieDuration)) {
                    genieProgress = 0
                }
            default:
                break
            }
        }
        .onOpenURL { url in
            let ext = url.pathExtension.lowercased()
            if ext == "stp" || ext == "step" {
                pendingSTP = url
                tab = .viewer
            } else if ext == "ipa" {
                tab = .library
                Task {
                    do {
                        try await library.importIPA(from: url)
                    } catch {
                        library.errorMessage = error.localizedDescription
                    }
                }
            }
        }
    }
}
