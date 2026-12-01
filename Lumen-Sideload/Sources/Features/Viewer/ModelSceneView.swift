import SwiftUI
import SceneKit

struct ModelSceneView: UIViewRepresentable {
    @ObservedObject var controller: ModelSceneController

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = .clear
        view.isOpaque = false
        view.autoenablesDefaultLighting = false

        let pan = UIPanGestureRecognizer(target: context.coordinator,
                                        action: #selector(Coordinator.handlePan(_:)))
        pan.maximumNumberOfTouches = 1
        view.addGestureRecognizer(pan)

        let pinch = UIPinchGestureRecognizer(target: context.coordinator,
                                             action: #selector(Coordinator.handlePinch(_:)))
        view.addGestureRecognizer(pinch)

        controller.attach(view)
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        controller.syncAppearance()
        controller.applyFrameRatePolicy()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    final class Coordinator: NSObject {
        let controller: ModelSceneController
        private var lastPanTranslation: CGPoint = .zero

        init(controller: ModelSceneController) {
            self.controller = controller
        }

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view else { return }
            let translation = gesture.translation(in: view)
            let deltaX = translation.x - lastPanTranslation.x
            let deltaY = translation.y - lastPanTranslation.y
            lastPanTranslation = translation

            switch gesture.state {
            case .began:
                lastPanTranslation = translation
            case .changed:
                controller.orbit(deltaX: deltaX, deltaY: deltaY)
            case .ended, .cancelled, .failed:
                lastPanTranslation = .zero
            default:
                break
            }
        }

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            guard gesture.state == .changed else { return }
            controller.zoom(scale: gesture.scale)
            gesture.scale = 1
        }
    }
}
