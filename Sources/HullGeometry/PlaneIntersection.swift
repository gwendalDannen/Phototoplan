import Foundation

public struct Plane: Sendable, Equatable {
    public var point: SIMD3<Float>
    public var normal: SIMD3<Float>

    public init(point: SIMD3<Float>, normal: SIMD3<Float>) {
        self.point = point
        self.normal = normal.normalized
    }
}

public struct Polyline: Sendable {
    public var points: [SIMD3<Float>]
    public var isClosed: Bool

    public init(points: [SIMD3<Float>], isClosed: Bool) {
        self.points = points
        self.isClosed = isClosed
    }
}

/// Intersecte un maillage triangulé avec un plan et retourne les polylignes 3D obtenues.
public func intersect(mesh: TriangleMesh, plane: Plane) -> [Polyline] {
    guard !mesh.triangles.isEmpty else { return [] }
    let n = plane.normal
    var segments: [(SIMD3<Float>, SIMD3<Float>)] = []

    let epsilon: Float = 1e-6
    func signedDistance(_ point: SIMD3<Float>) -> Float {
        let d = (point - plane.point).dotProduct(n)
        return abs(d) < epsilon ? epsilon : d
    }

    for triangle in mesh.triangles {
        let a = mesh.positions[Int(triangle.x)]
        let b = mesh.positions[Int(triangle.y)]
        let c = mesh.positions[Int(triangle.z)]
        let da = signedDistance(a)
        let db = signedDistance(b)
        let dc = signedDistance(c)

        var crossings: [SIMD3<Float>] = []
        func crossing(_ p0: SIMD3<Float>, _ p1: SIMD3<Float>, _ d0: Float, _ d1: Float) {
            if (d0 > 0) != (d1 > 0) {
                let t = d0 / (d0 - d1)
                crossings.append(p0 + (p1 - p0) * t)
            }
        }
        crossing(a, b, da, db)
        crossing(b, c, db, dc)
        crossing(c, a, dc, da)
        if crossings.count == 2 {
            segments.append((crossings[0], crossings[1]))
        }
    }

    return chain(segments: segments)
}

private let quantizationScale: Float = 10_000

private func quantizedKey(_ point: SIMD3<Float>) -> SIMD3<Int32> {
    SIMD3(
        Int32((point.x * quantizationScale).rounded()),
        Int32((point.y * quantizationScale).rounded()),
        Int32((point.z * quantizationScale).rounded())
    )
}

private func chain(segments: [(SIMD3<Float>, SIMD3<Float>)]) -> [Polyline] {
    var adjacency: [SIMD3<Int32>: [Int]] = [:]
    var endpointKeys: [(SIMD3<Int32>, SIMD3<Int32>)] = []

    for (index, segment) in segments.enumerated() {
        let keyA = quantizedKey(segment.0)
        let keyB = quantizedKey(segment.1)
        endpointKeys.append((keyA, keyB))
        adjacency[keyA, default: []].append(index)
        adjacency[keyB, default: []].append(index)
    }

    var used = [Bool](repeating: false, count: segments.count)
    var polylines: [Polyline] = []

    for start in segments.indices where !used[start] {
        used[start] = true
        var points = [segments[start].0, segments[start].1]
        var closed = endpointKeys[start].0 == endpointKeys[start].1
        let startKey = endpointKeys[start].0

        var extended = true
        while extended && !closed {
            extended = false
            let tailKey = quantizedKey(points[points.count - 1])
            if let candidates = adjacency[tailKey] {
                for candidate in candidates where !used[candidate] {
                    used[candidate] = true
                    let (keyA, keyB) = endpointKeys[candidate]
                    let (farKey, farPoint) = keyA == tailKey
                        ? (keyB, segments[candidate].1)
                        : (keyA, segments[candidate].0)
                    if farKey == startKey {
                        closed = true
                    } else {
                        points.append(farPoint)
                    }
                    extended = true
                    break
                }
            }
        }
        polylines.append(Polyline(points: points, isClosed: closed))
    }
    return polylines
}
