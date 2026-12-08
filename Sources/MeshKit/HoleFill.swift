import Foundation
import HullGeometry

public enum HoleFiller {
    /// Bouche les trous du maillage (dessous de coque manquant, zones non reconstruites)
    /// par éventail depuis le centroïde de chaque contour libre.
    public static func fillHoles(in mesh: TriangleMesh) -> TriangleMesh {
        var edgeCount: [EdgeKey: Int] = [:]
        for triangle in mesh.triangles {
            let vertices = [triangle.x, triangle.y, triangle.z]
            for i in 0..<3 {
                edgeCount[EdgeKey(vertices[i], vertices[(i + 1) % 3]), default: 0] += 1
            }
        }
        let boundaryEdges = edgeCount.filter { $0.value == 1 }.map { $0.key }
        guard !boundaryEdges.isEmpty else { return mesh }

        var adjacency: [UInt32: [UInt32]] = [:]
        for edge in boundaryEdges {
            adjacency[edge.a, default: []].append(edge.b)
            adjacency[edge.b, default: []].append(edge.a)
        }

        var visited: Set<EdgeKey> = []
        var positions = mesh.positions
        var triangles = mesh.triangles

        for edge in boundaryEdges {
            let startKey = EdgeKey(edge.a, edge.b)
            guard !visited.contains(startKey) else { continue }
            visited.insert(startKey)

            var loop: [UInt32] = [edge.a, edge.b]
            var loopClosed = false
            while loop.count < 10_000 {
                let tail = loop[loop.count - 1]
                guard let candidates = adjacency[tail] else { break }
                var advanced = false
                for candidate in candidates {
                    let candidateKey = EdgeKey(tail, candidate)
                    if candidate == loop[0] {
                        visited.insert(candidateKey)
                        loopClosed = true
                        advanced = true
                        break
                    }
                    if !visited.contains(candidateKey) {
                        visited.insert(candidateKey)
                        loop.append(candidate)
                        advanced = true
                        break
                    }
                }
                if loopClosed || !advanced { break }
            }
            guard loop.count >= 3 else { continue }

            var centroid = SIMD3<Float>.zero
            for index in loop { centroid += mesh.positions[Int(index)] }
            centroid /= Float(loop.count)
            let centroidIndex = UInt32(positions.count)
            positions.append(centroid)

            for i in 0..<loop.count {
                let a = loop[i]
                let b = loop[(i + 1) % loop.count]
                triangles.append(SIMD3(centroidIndex, a, b))
            }
        }

        return TriangleMesh(positions: positions, triangles: triangles)
    }
}
