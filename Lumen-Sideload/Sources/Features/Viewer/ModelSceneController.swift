import Foundation
import SceneKit
import UIKit
import QuartzCore
import Combine
import simd

/// 三维预览的渲染控制：帧率自适应屏幕刷新率（60 / 90 / 120Hz），
/// 自动旋转按“角速度 × 帧间隔”积分，因此不同刷新率下转速完全一致。
final class ModelSceneController: NSObject, ObservableObject {

    // MARK: - 输出状态

    @Published var autoRotate: Bool = true
    @Published var showsEdges: Bool = true
    @Published var showsWireframe: Bool = false
    @Published private(set) var measuredFPS: Int = 0
    @Published private(set) var hasModel: Bool = false
    @Published private(set) var isFrameRateUnlocked: Bool = true

    let maxFPS: Int = UIScreen.main.maximumFramesPerSecond

    // MARK: - 场景

    let scene = SCNScene()
    let cameraNode = SCNNode()
    private let modelNode = SCNNode()
    private let meshHolder = SCNNode()
    private let edgeHolder = SCNNode()
    private weak var renderView: SCNView?

    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval = 0
    private var frameCount: Int = 0
    private var fpsWindowStart: CFTimeInterval = 0
    private var cameraDistance: Float = 6

    /// 每秒旋转角度（度）。角速度固定，与帧率解耦。
    var rotationSpeed: Double = 22

    override init() {
        super.init()
        configureScene()
    }

    // MARK: - 初始化

    private func configureScene() {
        scene.background.contents = UIColor.clear
        scene.rootNode.addChildNode(modelNode)
        modelNode.addChildNode(meshHolder)
        modelNode.addChildNode(edgeHolder)

        let camera = SCNCamera()
        camera.fieldOfView = 34
        camera.zNear = 0.01
        camera.zFar = 8000
        camera.wantsHDR = false
        camera.wantsExposureAdaptation = false
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(0, 0, 6)
        scene.rootNode.addChildNode(cameraNode)

        addLight(type: .directional,
                 intensity: 980,
                 color: UIColor(white: 1, alpha: 1),
                 euler: SCNVector3(-Float.pi / 3.4, Float.pi / 4.2, 0))
        addLight(type: .directional,
                 intensity: 380,
                 color: UIColor(red: 0.84, green: 0.89, blue: 1, alpha: 1),
                 euler: SCNVector3(-Float.pi / 8, -Float.pi / 1.7, 0))
        addLight(type: .ambient,
                 intensity: 340,
                 color: UIColor(red: 0.94, green: 0.96, blue: 1, alpha: 1),
                 euler: SCNVector3Zero)
    }

    private func addLight(type: SCNLight.LightType, intensity: CGFloat, color: UIColor, euler: SCNVector3) {
        let light = SCNLight()
        light.type = type
        light.intensity = intensity
        light.color = color
        light.castsShadow = false
        let node = SCNNode()
        node.light = light
        node.eulerAngles = euler
        scene.rootNode.addChildNode(node)
    }

    // MARK: - 与视图绑定

    func attach(_ view: SCNView) {
        renderView = view
        view.scene = scene
        view.pointOfView = cameraNode
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.isPlaying = true
        view.rendersContinuously = true
        view.allowsCameraControl = false
        applyFrameRatePolicy()
        startDisplayLink()
    }

    /// 帧率策略：默认跟随屏幕最高刷新率（ProMotion 上就是 120Hz）。
    func applyFrameRatePolicy() {
        let target = isFrameRateUnlocked ? maxFPS : min(60, maxFPS)
        renderView?.preferredFramesPerSecond = target
        displayLink?.preferredFrameRateRange = CAFrameRateRange(minimum: Float(min(60, maxFPS)),
                                                                maximum: Float(target),
                                                                preferred: Float(target))
    }

    func setFrameRateUnlocked(_ unlocked: Bool) {
        isFrameRateUnlocked = unlocked
        applyFrameRatePolicy()
    }

    private func startDisplayLink() {
        displayLink?.invalidate()
        let link = CADisplayLink(target: self, selector: #selector(step(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: Float(min(60, maxFPS)),
                                                        maximum: Float(maxFPS),
                                                        preferred: Float(maxFPS))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    deinit {
        displayLink?.invalidate()
    }

    // MARK: - 帧循环

    @objc private func step(_ link: CADisplayLink) {
        // 用 targetTimestamp 差值做时间积分：帧率越高步进越小，线速度恒定。
        let delta: CFTimeInterval
        if lastTimestamp == 0 {
            delta = link.duration
        } else {
            delta = max(0, min(0.1, link.targetTimestamp - link.timestamp))
        }
        lastTimestamp = link.timestamp

        if autoRotate {
            let radians = Float(rotationSpeed * .pi / 180 * delta)
            modelNode.eulerAngles.y += radians
        }

        frameCount += 1
        if fpsWindowStart == 0 { fpsWindowStart = link.timestamp }
        let window = link.timestamp - fpsWindowStart
        if window >= 0.4 {
            let fps = Int((Double(frameCount) / window).rounded())
            frameCount = 0
            fpsWindowStart = link.timestamp
            if fps != measuredFPS {
                measuredFPS = min(fps, maxFPS)
            }
        }
    }

    // MARK: - 载入模型

    func load(_ result: STEPBuildResult) {
        meshHolder.childNodes.forEach { $0.removeFromParentNode() }
        edgeHolder.childNodes.forEach { $0.removeFromParentNode() }

        guard !result.vertices.isEmpty else { return }

        let vertexSource = SCNGeometrySource(vertices: result.vertices)
        var sources: [SCNGeometrySource] = [vertexSource]
        if result.normals.count == result.vertices.count {
            sources.append(SCNGeometrySource(normals: result.normals))
        }

        var indices = [UInt32](repeating: 0, count: result.vertices.count)
        for i in 0..<result.vertices.count { indices[i] = UInt32(i) }
        let indexData = indices.withUnsafeBufferPointer { Data(buffer: $0) }
        let element = SCNGeometryElement(data: indexData,
                                         primitiveType: .triangles,
                                         primitiveCount: result.vertices.count / 3,
                                         bytesPerIndex: MemoryLayout<UInt32>.size)

        let geometry = SCNGeometry(sources: sources, elements: [element])
        let material = SCNMaterial()
        material.lightingModel = .blinn
        material.diffuse.contents = UIColor(red: 0.729, green: 0.784, blue: 0.878, alpha: 1)
        material.specular.contents = UIColor(white: 1, alpha: 1)
        material.shininess = 0.35
        material.isDoubleSided = true
        material.fillMode = showsWireframe ? .lines : .fill
        geometry.materials = [material]

        let meshNode = SCNNode(geometry: geometry)
        meshHolder.addChildNode(meshNode)

        if !result.edgeSegments.isEmpty {
            let edgeSource = SCNGeometrySource(vertices: result.edgeSegments)
            var edgeIndices = [UInt32](repeating: 0, count: result.edgeSegments.count)
            for i in 0..<result.edgeSegments.count { edgeIndices[i] = UInt32(i) }
            let edgeData = edgeIndices.withUnsafeBufferPointer { Data(buffer: $0) }
            let edgeElement = SCNGeometryElement(data: edgeData,
                                                 primitiveType: .line,
                                                 primitiveCount: result.edgeSegments.count / 2,
                                                 bytesPerIndex: MemoryLayout<UInt32>.size)
            let edgeGeometry = SCNGeometry(sources: [edgeSource], elements: [edgeElement])
            let edgeMaterial = SCNMaterial()
            edgeMaterial.lightingModel = .constant
            edgeMaterial.diffuse.contents = UIColor(red: 0.13, green: 0.17, blue: 0.24, alpha: 0.42)
            edgeGeometry.materials = [edgeMaterial]
            edgeHolder.addChildNode(SCNNode(geometry: edgeGeometry))
        }

        edgeHolder.isHidden = !showsEdges

        cameraDistance = max(0.4, result.radius / tanf(Float(cameraNode.camera?.fieldOfView ?? 34) * .pi / 360) * 1.18)
        resetCamera()
        hasModel = true
    }

    func syncAppearance() {
        meshHolder.childNodes.forEach { node in
            node.geometry?.firstMaterial?.fillMode = showsWireframe ? .lines : .fill
        }
        edgeHolder.isHidden = !showsEdges
    }

    // MARK: - 相机 / 手势

    func resetCamera() {
        modelNode.eulerAngles = SCNVector3(-0.16, 0.6, 0)
        cameraNode.position = SCNVector3(0, 0, cameraDistance)
        cameraNode.eulerAngles = SCNVector3Zero
    }

    func orbit(deltaX: CGFloat, deltaY: CGFloat) {
        modelNode.eulerAngles.y += Float(deltaX) * 0.0075
        modelNode.eulerAngles.x += Float(deltaY) * 0.0075
        modelNode.eulerAngles.x = max(-Float.pi / 2 + 0.02, min(Float.pi / 2 - 0.02, modelNode.eulerAngles.x))
    }

    func zoom(scale: CGFloat) {
        let factor = Float(1 / max(0.25, scale))
        let next = cameraNode.position.z * factor
        cameraNode.position.z = max(cameraDistance * 0.35, min(cameraDistance * 3.2, next))
    }
}
