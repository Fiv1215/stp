import Foundation
import SceneKit
import simd

struct STEPBuildResult {
    var vertices: [SCNVector3] = []
    var normals: [SCNVector3] = []
    var edgeSegments: [SCNVector3] = []
    var faceCount: Int = 0
    var triangleCount: Int = 0
    var skippedFaceCount: Int = 0
    var radius: Float = 1
    var sourceName: String = ""
    var curvedApproximated: Bool = false
}

enum STEPError: LocalizedError {
    case emptyFile
    case noGeometry(Int)

    var errorDescription: String? {
        switch self {
        case .emptyFile:
            return "文件是空的，或者不是 STEP 文本格式。"
        case .noGeometry(let skipped):
            return skipped > 0
                ? "这个模型的曲面面数为 \(skipped) 个，当前轻量解析器只渲染平面片。可以在右上角打开「曲面近似」再试一次。"
                : "没有解析到可渲染的实体。请确认文件是 AP203 / AP214 的 STEP 文本（.stp / .step）。"
        }
    }
}

enum STEPPipeline {
    /// 纯计算，可放在后台线程执行；返回的只是顶点数据。
    static func build(url: URL, includeCurvedFaces: Bool) throws -> STEPBuildResult {
        guard let data = try? Data(contentsOf: url), !data.isEmpty else {
            throw STEPError.emptyFile
        }
        let document = try STEPDocument(data: data)
        let mesher = STEPMesher(document: document)
        let mesh = mesher.build(includeCurvedFaces: includeCurvedFaces)

        guard mesh.triangleCount > 0 else {
            throw STEPError.noGeometry(mesh.skippedFaceCount)
        }

        var result = STEPBuildResult()
        result.sourceName = url.deletingPathExtension().lastPathComponent
        result.faceCount = mesh.faceCount
        result.triangleCount = mesh.triangleCount
        result.skippedFaceCount = mesh.skippedFaceCount
        result.radius = mesh.radius
        result.curvedApproximated = mesh.isCurvedApproximated

        result.vertices = mesh.vertices.map { SCNVector3($0.x, $0.y, $0.z) }
        result.normals = mesh.normals.map { SCNVector3($0.x, $0.y, $0.z) }

        var segments: [SCNVector3] = []
        for line in mesh.edges where line.count >= 2 {
            var previous = line[0]
            for point in line.dropFirst() {
                if simd_length(point - previous) > 1e-5 {
                    segments.append(SCNVector3(previous.x, previous.y, previous.z))
                    segments.append(SCNVector3(point.x, point.y, point.z))
                    previous = point
                }
            }
        }
        result.edgeSegments = segments
        return result
    }
}
