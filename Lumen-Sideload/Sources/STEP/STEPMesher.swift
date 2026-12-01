import Foundation
import simd

struct STEPMeshOutput {
    var vertices: [SIMD3<Float>] = []
    var normals: [SIMD3<Float>] = []
    var edges: [[SIMD3<Float>]] = []
    var faceCount: Int = 0
    var skippedFaceCount: Int = 0
    var triangleCount: Int { vertices.count / 3 }
    var radius: Float = 1
    var boundsMin: SIMD3<Float> = .zero
    var boundsMax: SIMD3<Float> = .zero
    var isCurvedApproximated: Bool = false
}

/// 轻量 STEP 网格化：支持平面（ADVANCED_FACE / FACE_SURFACE）与由 LINE / CIRCLE / ELLIPSE
/// 裁剪边构成的边界环。圆柱、B 样条等曲面默认跳过（可用参数打开近似）。
final class STEPMesher {

    private let doc: STEPDocument
    private var pointCache: [Int: SIMD3<Float>] = [:]
    private var polylineCache: [Int: [SIMD3<Float>]] = [:]
    private let maxTriangles = 500_000

    init(document: STEPDocument) {
        self.doc = document
    }

    // MARK: - 主流程

    func build(includeCurvedFaces: Bool) -> STEPMeshOutput {
        var output = STEPMeshOutput()
        var triangles: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = []
        var minBound = SIMD3<Float>(repeating: Float.greatestFiniteMagnitude)
        var maxBound = SIMD3<Float>(repeating: -Float.greatestFiniteMagnitude)
        var edgeKeys = Set<String>()

        for id in doc.sortedIDs {
            if triangles.count >= maxTriangles { break }
            guard let entity = doc.entities[id] else { continue }
            guard entity.type == "ADVANCED_FACE" || entity.type == "FACE_SURFACE" else { continue }

            let surfaceID = entity.reference(2)
            var isPlanar = true
            if let surfaceID, let surface = doc.entities[surfaceID] {
                isPlanar = (surface.type == "PLANE")
            }
            if !isPlanar && !includeCurvedFaces {
                output.skippedFaceCount += 1
                continue
            }
            if !isPlanar { output.isCurvedApproximated = true }

            let (outer, holes) = loops(boundRefs: entity.references(1))
            guard let outer, outer.count >= 3 else { continue }

            for point in outer {
                minBound = simd_min(minBound, point)
                maxBound = simd_max(maxBound, point)
            }

            let key = polylineKey(outer)
            if edgeKeys.insert(key).inserted {
                var line = outer
                if let first = outer.first { line.append(first) }
                output.edges.append(line)
            }

            let patch = triangulate(outer: outer, holes: holes)
            if !patch.isEmpty {
                output.faceCount += 1
                triangles.append(contentsOf: patch)
            }
        }

        guard !triangles.isEmpty else {
            output.boundsMin = .zero
            output.boundsMax = .zero
            output.radius = 1
            return output
        }

        let center = (minBound + maxBound) * 0.5
        output.boundsMin = minBound - center
        output.boundsMax = maxBound - center
        output.radius = max(0.05, simd_length(maxBound - minBound) * 0.5)

        output.vertices.reserveCapacity(triangles.count * 3)
        output.normals.reserveCapacity(triangles.count * 3)

        for triangle in triangles {
            var a = triangle.0 - center
            var b = triangle.1 - center
            var c = triangle.2 - center
            var normal = simd_cross(b - a, c - a)
            let length = simd_length(normal)
            guard length > 1e-9 else { continue }
            normal /= length

            // 粗略统一朝外：面心相对包围盒中心的方向
            let centroid = (a + b + c) / 3
            if simd_dot(normal, centroid) < 0 {
                swap(&b, &c)
                normal = -normal
            }

            output.vertices.append(a)
            output.vertices.append(b)
            output.vertices.append(c)
            output.normals.append(normal)
            output.normals.append(normal)
            output.normals.append(normal)
        }

        var shiftedEdges: [[SIMD3<Float>]] = []
        shiftedEdges.reserveCapacity(output.edges.count)
        for line in output.edges {
            shiftedEdges.append(line.map { $0 - center })
        }
        output.edges = shiftedEdges
        return output
    }

    private func polylineKey(_ points: [SIMD3<Float>]) -> String {
        var parts: [String] = []
        for point in points.prefix(6) {
            parts.append(String(format: "%.3f,%.3f,%.3f", point.x, point.y, point.z))
        }
        parts.append("\(points.count)")
        return parts.joined(separator: "|")
    }

    // MARK: - 基础实体

    private func entity(_ id: Int) -> STEPEntity? { doc.entities[id] }

    private func point(_ id: Int) -> SIMD3<Float>? {
        if let cached = pointCache[id] { return cached }
        guard let e = entity(id), e.type == "CARTESIAN_POINT" else { return nil }
        let coords = e.numbers(1)
        guard coords.count >= 2 else { return nil }
        let value = SIMD3<Float>(Float(coords[0]),
                                 Float(coords[1]),
                                 coords.count > 2 ? Float(coords[2]) : 0)
        pointCache[id] = value
        return value
    }

    private func direction(_ id: Int) -> SIMD3<Float>? {
        guard let e = entity(id), e.type == "DIRECTION" else { return nil }
        let coords = e.numbers(1)
        guard coords.count >= 2 else { return nil }
        let value = SIMD3<Float>(Float(coords[0]),
                                 Float(coords[1]),
                                 coords.count > 2 ? Float(coords[2]) : 0)
        return simd_length(value) > 1e-9 ? simd_normalize(value) : nil
    }

    private func vertexPoint(_ id: Int) -> SIMD3<Float>? {
        guard let e = entity(id), e.type == "VERTEX_POINT" else { return nil }
        guard let pointID = e.reference(1) else { return nil }
        return point(pointID)
    }

    struct Frame {
        var origin: SIMD3<Float>
        var x: SIMD3<Float>
        var y: SIMD3<Float>
        var z: SIMD3<Float>
    }

    private func placement(_ id: Int) -> Frame? {
        guard let e = entity(id), e.type == "AXIS2_PLACEMENT_3D" else { return nil }
        guard let originID = e.reference(1), let origin = point(originID) else { return nil }

        var z = SIMD3<Float>(0, 0, 1)
        if let axisID = e.reference(2), let axis = direction(axisID) { z = axis }

        var reference = SIMD3<Float>(1, 0, 0)
        if let refID = e.reference(3), let ref = direction(refID) { reference = ref }

        var x = reference - z * simd_dot(reference, z)
        if simd_length(x) < 1e-5 {
            let fallback: SIMD3<Float> = abs(z.x) < 0.9 ? SIMD3<Float>(1, 0, 0) : SIMD3<Float>(0, 1, 0)
            x = fallback - z * simd_dot(fallback, z)
        }
        x = simd_normalize(x)
        let y = simd_normalize(simd_cross(z, x))
        return Frame(origin: origin, x: x, y: y, z: z)
    }

    // MARK: - 边的采样

    private func edgePolyline(_ edgeID: Int) -> [SIMD3<Float>] {
        if let cached = polylineCache[edgeID] { return cached }

        guard let e = entity(edgeID), e.type == "EDGE_CURVE" else { return [] }
        guard let startID = e.reference(1),
              let endID = e.reference(2),
              let a = vertexPoint(startID),
              let b = vertexPoint(endID) else { return [] }

        let sameSense = e.flag(4)
        var points: [SIMD3<Float>] = [a]

        if let curveID = e.reference(3), let curve = entity(curveID) {
            if curve.type == "CIRCLE",
               let frameID = curve.reference(1),
               let frame = placement(frameID),
               let radius = curve.number(2) {
                points = sampleArc(frame: frame,
                                   radiusA: Float(radius),
                                   radiusB: Float(radius),
                                   from: a, to: b,
                                   counterClockwise: sameSense)
            } else if curve.type == "ELLIPSE",
                      let frameID = curve.reference(1),
                      let frame = placement(frameID),
                      let radiusA = curve.number(2),
                      let radiusB = curve.number(3) {
                points = sampleArc(frame: frame,
                                   radiusA: Float(radiusA),
                                   radiusB: Float(radiusB),
                                   from: a, to: b,
                                   counterClockwise: sameSense)
            }
        }

        if points.count < 2 { points = [a, b] }
        if let last = points.last, simd_length(last - b) > 1e-4 { points.append(b) }
        polylineCache[edgeID] = points
        return points
    }

    private func sampleArc(frame: Frame,
                           radiusA: Float,
                           radiusB: Float,
                           from a: SIMD3<Float>,
                           to b: SIMD3<Float>,
                           counterClockwise: Bool) -> [SIMD3<Float>] {
        let ra = max(radiusA, 1e-5)
        let rb = max(radiusB, 1e-5)

        func angle(_ p: SIMD3<Float>) -> Float {
            let d = p - frame.origin
            return atan2(simd_dot(d, frame.y) / rb, simd_dot(d, frame.x) / ra)
        }

        let a0 = angle(a)
        let a1 = angle(b)
        var delta = a1 - a0

        if counterClockwise {
            while delta <= 1e-4 { delta += 2 * Float.pi }
        } else {
            while delta >= -1e-4 { delta -= 2 * Float.pi }
        }

        let stepCount = max(2, min(240, Int(abs(delta) / (Float.pi / 18)) + 1))
        var points: [SIMD3<Float>] = []
        points.reserveCapacity(stepCount + 1)
        for i in 0...stepCount {
            let t = Float(i) / Float(stepCount)
            let angle = a0 + delta * t
            points.append(frame.origin
                          + frame.x * (ra * cos(angle))
                          + frame.y * (rb * sin(angle)))
        }
        return points
    }

    // MARK: - 环与面

    private func loopPoints(_ loopID: Int) -> [SIMD3<Float>] {
        guard let e = entity(loopID), e.type == "EDGE_LOOP" else { return [] }
        var result: [SIMD3<Float>] = []

        for orientedID in e.references(1) {
            guard let oriented = entity(orientedID), oriented.type == "ORIENTED_EDGE" else { continue }
            guard let edgeID = oriented.reference(3) else { continue }
            let forward = oriented.flag(4)

            var polyline = edgePolyline(edgeID)
            if !forward { polyline.reverse() }

            for point in polyline {
                if let last = result.last, simd_length(last - point) < 1e-4 { continue }
                result.append(point)
            }
        }

        if result.count > 3,
           let first = result.first,
           let last = result.last,
           simd_length(first - last) < 1e-4 {
            result.removeLast()
        }
        return result
    }

    private func loops(boundRefs: [Int]) -> (outer: [SIMD3<Float>]?, holes: [[SIMD3<Float>]]) {
        var outer: [SIMD3<Float>]?
        var holes: [[SIMD3<Float>]] = []

        for boundID in boundRefs {
            guard let bound = entity(boundID) else { continue }
            guard let loopID = bound.reference(1) else { continue }
            let points = loopPoints(loopID)
            guard points.count >= 3 else { continue }

            if bound.type == "FACE_OUTER_BOUND" && outer == nil {
                outer = points
            } else {
                holes.append(points)
            }
        }
        return (outer, holes)
    }

    // MARK: - 三角化

    private func triangulate(outer: [SIMD3<Float>],
                             holes: [[SIMD3<Float>]]) -> [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] {
        guard let rawNormal = newellNormal(outer), simd_length(rawNormal) > 1e-9 else { return [] }
        let normal = simd_normalize(rawNormal)
        let u = perpendicular(normal)
        let v = simd_cross(normal, u)
        let origin = outer[0]

        func project(_ p: SIMD3<Float>) -> SIMD2<Float> {
            let d = p - origin
            return SIMD2<Float>(simd_dot(d, u), simd_dot(d, v))
        }

        var polygon = outer.map(project)
        var order = Array(0..<outer.count)
        if signedArea(polygon) < 0 {
            polygon.reverse()
            order.reverse()
        }
        let holePolygons = holes.map { $0.map(project) }

        let indices = earClip(polygon)
        var result: [(SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)] = []
        result.reserveCapacity(indices.count)

        for triangle in indices {
            let centroid = (polygon[triangle.0] + polygon[triangle.1] + polygon[triangle.2]) / 3
            if holePolygons.contains(where: { contains(point: centroid, polygon: $0) }) { continue }
            let a = outer[order[triangle.0]]
            let b = outer[order[triangle.1]]
            let c = outer[order[triangle.2]]
            result.append((a, b, c))
        }
        return result
    }

    private func newellNormal(_ points: [SIMD3<Float>]) -> SIMD3<Float>? {
        guard points.count >= 3 else { return nil }
        var normal = SIMD3<Float>.zero
        for i in 0..<points.count {
            let current = points[i]
            let next = points[(i + 1) % points.count]
            normal.x += (current.y - next.y) * (current.z + next.z)
            normal.y += (current.z - next.z) * (current.x + next.x)
            normal.z += (current.x - next.x) * (current.y + next.y)
        }
        return normal
    }

    private func perpendicular(_ n: SIMD3<Float>) -> SIMD3<Float> {
        let candidate: SIMD3<Float> = abs(n.x) < 0.9 ? SIMD3<Float>(1, 0, 0) : SIMD3<Float>(0, 1, 0)
        let value = candidate - n * simd_dot(candidate, n)
        return simd_length(value) > 1e-6 ? simd_normalize(value) : SIMD3<Float>(0, 0, 1)
    }

    private func signedArea(_ polygon: [SIMD2<Float>]) -> Float {
        guard polygon.count >= 3 else { return 0 }
        var area: Float = 0
        for i in 0..<polygon.count {
            let a = polygon[i]
            let b = polygon[(i + 1) % polygon.count]
            area += a.x * b.y - b.x * a.y
        }
        return area * 0.5
    }

    private func earClip(_ polygon: [SIMD2<Float>]) -> [(Int, Int, Int)] {
        guard polygon.count >= 3 else { return [] }
        var indices = Array(0..<polygon.count)
        var result: [(Int, Int, Int)] = []
        var attempts = 0
        let limit = polygon.count * polygon.count + 32

        while indices.count > 3 && attempts < limit {
            attempts += 1
            var clipped = false
            for i in 0..<indices.count {
                let i0 = indices[(i + indices.count - 1) % indices.count]
                let i1 = indices[i]
                let i2 = indices[(i + 1) % indices.count]
                let a = polygon[i0]
                let b = polygon[i1]
                let c = polygon[i2]

                let cross = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
                if cross <= 1e-9 { continue }

                var blocked = false
                for j in indices where j != i0 && j != i1 && j != i2 {
                    if contains(point: polygon[j], triangle: (a, b, c)) { blocked = true; break }
                }
                if blocked { continue }

                result.append((i0, i1, i2))
                indices.remove(at: i)
                clipped = true
                break
            }
            if !clipped { break }
        }

        if indices.count == 3 {
            result.append((indices[0], indices[1], indices[2]))
        }
        return result
    }

    private func contains(point: SIMD2<Float>, triangle: (SIMD2<Float>, SIMD2<Float>, SIMD2<Float>)) -> Bool {
        func sign(_ p1: SIMD2<Float>, _ p2: SIMD2<Float>, _ p3: SIMD2<Float>) -> Float {
            (p1.x - p3.x) * (p2.y - p3.y) - (p2.x - p3.x) * (p1.y - p3.y)
        }
        let d1 = sign(point, triangle.0, triangle.1)
        let d2 = sign(point, triangle.1, triangle.2)
        let d3 = sign(point, triangle.2, triangle.0)
        let hasNegative = (d1 < -1e-7) || (d2 < -1e-7) || (d3 < -1e-7)
        let hasPositive = (d1 > 1e-7) || (d2 > 1e-7) || (d3 > 1e-7)
        return !(hasNegative && hasPositive)
    }

    private func contains(point: SIMD2<Float>, polygon: [SIMD2<Float>]) -> Bool {
        guard polygon.count >= 3 else { return false }
        var inside = false
        var j = polygon.count - 1
        for i in 0..<polygon.count {
            let a = polygon[i]
            let b = polygon[j]
            if (a.y > point.y) != (b.y > point.y) {
                let t = (point.y - a.y) / (b.y - a.y)
                if point.x < a.x + t * (b.x - a.x) { inside.toggle() }
            }
            j = i
        }
        return inside
    }
}
