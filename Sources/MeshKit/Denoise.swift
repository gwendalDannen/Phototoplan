import Foundation
import HullGeometry

public enum MeshDenoiser {
    /// Lissage bilatéral des sommets : débruite la surface en préservant les arêtes
    /// vives (liston, démoulage) grâce à une pondération par similarité des normales.
    /// `sigmaSpatial` dépend de l'échelle du modèle (en mètres).
    public static func bilateralSmooth(
        _ mesh: TriangleMesh,
        iterations: Int = 2,
        sigmaSpatial: Float = 0.02,
        sigmaNormal: Float = 0.8,
        influence: Float = 0.8
    ) -> TriangleMesh {
        guard !mesh.positions.isEmpty, !mesh.triangles.isEmpty, iterations > 0 else { return mesh }

        var adjacency = [[Int]](repeating: [], count: mesh.positions.count)
        for triangle in mesh.triangles {
            let vertices = [Int(triangle.x), Int(triangle.y), Int(triangle.z)]
            for i in 0..<3 {
                let a = vertices[i]
                let b = vertices[(i + 1) % 3]
                adjacency[a].append(b)
                adjacency[b].append(a)
            }
        }

        var vertexNormals = [SIMD3<Float>](repeating: .zero, count: mesh.positions.count)
        for triangle in mesh.triangles {
            let a = mesh.positions[Int(triangle.x)]
            let b = mesh.positions[Int(triangle.y)]
            let c = mesh.positions[Int(triangle.z)]
            let faceNormal = (b - a).crossProduct(c - a)
            vertexNormals[Int(triangle.x)] += faceNormal
            vertexNormals[Int(triangle.y)] += faceNormal
            vertexNormals[Int(triangle.z)] += faceNormal
        }
        for index in vertexNormals.indices {
            vertexNormals[index] = vertexNormals[index].normalized
        }

        let spatialFactor = 2 * sigmaSpatial * sigmaSpatial
        let normalFactor = 2 * sigmaNormal * sigmaNormal

        var current = mesh.positions
        for _ in 0..<iterations {
            var updated = current
            for i in current.indices where !adjacency[i].isEmpty {
                let origin = current[i]
                let originNormal = vertexNormals[i]
                var sum = SIMD3<Float>.zero
                var weightSum: Float = 0
                for j in adjacency[i] {
                    let candidate = current[j]
                    let distance = (origin - candidate).length
                    let cosine = max(0, originNormal.dotProduct(vertexNormals[j]))
                    let weight = exp(-distance * distance / spatialFactor)
                        * exp(-(1 - cosine) / normalFactor)
                    sum += candidate * weight
                    weightSum += weight
                }
                if weightSum > 0 {
                    let smoothed = sum / weightSum
                    updated[i] = origin + (smoothed - origin) * influence
                }
            }
            current = updated
        }
        return TriangleMesh(positions: current, triangles: mesh.triangles)
    }
}
