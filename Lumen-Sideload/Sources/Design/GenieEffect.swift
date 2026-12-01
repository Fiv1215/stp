import SwiftUI

/// Genie（神灯）收拢 / 展开过渡。
///
/// 实现方式：把内容按行做“漏斗式”遮罩 —— 越靠近锚点（底部中心）的行被压得越窄，
/// 同时整体向锚点做等比缩放，形成经典 macOS 的 Genie 吸入感。
/// 时长固定 160ms（`Theme.genieDuration`）。
struct GenieEffect: ViewModifier {
    /// 0 = 完全展开（正常显示）；1 = 完全收进锚点。
    var progress: CGFloat
    var origin: UnitPoint

    func body(content: Content) -> some View {
        let p = min(max(progress, 0), 1)
        content
            .mask(GenieMask(progress: p, origin: origin))
            .scaleEffect(max(0.001, 1 - 0.94 * p), anchor: origin)
            .opacity(1 - 0.30 * Double(p))
            .allowsHitTesting(p < 0.05)
    }
}

/// 漏斗形遮罩路径，`progress` 可动画。
struct GenieMask: Shape {
    var progress: CGFloat
    var origin: UnitPoint

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let p = min(max(progress, 0), 1)
        if p < 0.0008 { return Path(rect) }

        let steps = 28
        let anchor = CGPoint(x: rect.minX + rect.width * origin.x,
                             y: rect.minY + rect.height * origin.y)

        var leftPoints: [CGPoint] = []
        var rightPoints: [CGPoint] = []
        leftPoints.reserveCapacity(steps + 1)
        rightPoints.reserveCapacity(steps + 1)

        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            // 越靠下（t 越大）弯曲越强，形成漏斗颈。
            let bow = CGFloat(pow(Double(t), 1.7))
            let baseY = rect.minY + rect.height * t
            let y = baseY + (anchor.y - baseY) * p * bow
            let centerX = rect.midX + (anchor.x - rect.midX) * p * bow
            let halfWidth = max(0.4, rect.width * 0.5 * (1 - 0.995 * p * bow))
            leftPoints.append(CGPoint(x: centerX - halfWidth, y: y))
            rightPoints.append(CGPoint(x: centerX + halfWidth, y: y))
        }

        var path = Path()
        path.move(to: leftPoints[0])
        for point in leftPoints.dropFirst() { path.addLine(to: point) }
        for point in rightPoints.reversed() { path.addLine(to: point) }
        path.closeSubpath()
        return path
    }
}

extension AnyTransition {
    /// 供 push / sheet 复用的一套 160ms Genie 转场。
    static var genie: AnyTransition {
        .asymmetric(
            insertion: .modifier(active: GenieEffect(progress: 1, origin: .bottom),
                                 identity: GenieEffect(progress: 0, origin: .bottom)),
            removal: .modifier(active: GenieEffect(progress: 1, origin: .bottom),
                               identity: GenieEffect(progress: 0, origin: .bottom))
        )
    }
}
