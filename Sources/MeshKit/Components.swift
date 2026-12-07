import Foundation
import HullGeometry

struct EdgeKey: Hashable {
    let a: UInt32
    let b: UInt32

    init(_ a: UInt32, _ b: UInt32) {
        self.a = min(a, b)
        self.b = max(a, b)
    }
}

public enum MeshCleanup {
    /// Étiquette chaque triangle avec l'identifiant de sa composante connexe.
    public static func componentLabels(of mesh: TriangleMesh) -> [Int] {
        let count = mesh.triangles.count
        guard count > 0 else { return [] }

        var parent = Array(0..<count)
        func find(_ index: Int) -> Int {
            var root = index
            while parent[root] != root {
                parent[root] = parent[parent[root]]
                root = parent[root]
            }
            return root
        }
        func union(_ a: Int, _ b: Int) {
            let rootA = find(a)
            let rootB = find(b)
            if rootA != rootB { parent[rootA] = rootB }
        }

        var edgeOwner: [EdgeKey: Int] = [:]
        for (index, triangle) in mesh.triangles.enumerated() {
            let vertices = [triangle.x, triangle.y, triangle.z]
            for i in 0..<3 {
                let key = EdgeKey(vertices[i], vertices[(i + 1) % 3])
                if let owner = edgeOwner[key] {
                    union(index, owner)
                } else {
                    edgeOwner[key] = index
                }
            }
        }

        var labels: [Int] = []
        var canonical: [Int: Int] = [:]
        var nextLabel = 0
        for index in 0..<count {
            let root = find(index)
            if let known = canonical[root] {
                labels.append(known)
            } else {
                canonical[root] = nextLabel
                labels.append(nextLabel)
                nextLabel += 1
            }
        }
        return labels
    }

    /// Ne conserve que les composantes suffisamment grandes (suppression des débris,
    /// du quai, des ombres reconstruites…).
    public static func keepingLargestComponents(of mesh: TriangleMesh, minimumTriangles: Int = 50) -> TriangleMesh {
        let labels = componentLabels(of: mesh)
        guard !labels.isEmpty else { return mesh }

        var sizes: [Int: Int] = [:]
        for label in labels { sizes[label, default: 0] += 1 }

        var keptTriangles: [SIMD3<UInt32>] = []
        var usedIndices = Set<UInt32>()
        for (triangle, label) in zip(mesh.triangles, labels) where (sizes[label] ?? 0) >= minimumTriangles {
            keptTriangles.append(triangle)
            usedIndices.formUnion([triangle.x, triangle.y, triangle.z])
        }
        guard !keptTriangles.isEmpty else { return TriangleMesh() }

        var remap: [UInt32: UInt32] = [:]
        var newPositions: [SIMD3<Float>] = []
        for oldIndex in usedIndices.sorted() {
            remap[oldIndex] = UInt32(newPositions.count)
            newPositions.append(mesh.positions[Int(oldIndex)])
        }
        let newTriangles = keptTriangles.map {
            SIMD3(remap[$0.x]!, remap[$0.y]!, remap[$0.z]!)
        }
        return TriangleMesh(positions: newPositions, triangles: newTriangles)
    }
}
