import XCTest
@testable import MeshKit
import HullGeometry

final class MeshKitTests: XCTestCase {
    private func makeCube() -> TriangleMesh {
        let positions: [SIMD3<Float>] = [
            SIMD3(0, 0, 0), SIMD3(1, 0, 0), SIMD3(1, 1, 0), SIMD3(0, 1, 0),
            SIMD3(0, 0, 1), SIMD3(1, 0, 1), SIMD3(1, 1, 1), SIMD3(0, 1, 1)
        ]
        let triangles: [SIMD3<UInt32>] = [
            SIMD3(0, 2, 1), SIMD3(0, 3, 2),
            SIMD3(4, 5, 6), SIMD3(4, 6, 7),
            SIMD3(0, 1, 5), SIMD3(0, 5, 4),
            SIMD3(3, 2, 6), SIMD3(3, 6, 7),
            SIMD3(0, 4, 7), SIMD3(0, 7, 3),
            SIMD3(1, 2, 6), SIMD3(1, 6, 5)
        ]
        return TriangleMesh(positions: positions, triangles: triangles)
    }

    private func makeTetrahedron(offset: SIMD3<Float>) -> TriangleMesh {
        let positions = [
            SIMD3(0, 0, 0) + offset,
            SIMD3(1, 0, 0) + offset,
            SIMD3(0, 1, 0) + offset,
            SIMD3(0, 0, 1) + offset
        ]
        let triangles: [SIMD3<UInt32>] = [
            SIMD3(0, 2, 1), SIMD3(0, 1, 3), SIMD3(0, 3, 2), SIMD3(1, 2, 3)
        ]
        return TriangleMesh(positions: positions, triangles: triangles)
    }

    private func boundaryEdgeCount(_ mesh: TriangleMesh) -> Int {
        var counts: [String: Int] = [:]
        for triangle in mesh.triangles {
            let ids = [triangle.x, triangle.y, triangle.z]
            for i in 0..<3 {
                let a = ids[i]
                let b = ids[(i + 1) % 3]
                let key = a < b ? "\(a)-\(b)" : "\(b)-\(a)"
                counts[key, default: 0] += 1
            }
        }
        return counts.values.filter { $0 == 1 }.count
    }

    func testConnectedComponentsFindsTwoBodies() {
        var mesh = makeCube()
        let tetra = makeTetrahedron(offset: SIMD3(5, 5, 5))
        mesh.positions.append(contentsOf: tetra.positions)
        let base = UInt32(8)
        mesh.triangles.append(contentsOf: tetra.triangles.map {
            SIMD3($0.x + base, $0.y + base, $0.z + base)
        })

        let labels = MeshCleanup.componentLabels(of: mesh)
        XCTAssertEqual(labels.count, 16)
        XCTAssertEqual(Set(labels).count, 2)
    }

    func testKeepLargestComponentsRemovesDebris() {
        var mesh = makeCube()
        let tetra = makeTetrahedron(offset: SIMD3(5, 5, 5))
        mesh.positions.append(contentsOf: tetra.positions)
        let base = UInt32(8)
        mesh.triangles.append(contentsOf: tetra.triangles.map {
            SIMD3($0.x + base, $0.y + base, $0.z + base)
        })

        let cleaned = MeshCleanup.keepingLargestComponents(of: mesh, minimumTriangles: 6)
        XCTAssertEqual(cleaned.triangleCount, 12)
    }

    func testFillHolesRemovesBoundaryEdges() {
        var mesh = makeCube()
        mesh.triangles.removeLast()
        XCTAssertEqual(boundaryEdgeCount(mesh), 3)

        let filled = HoleFiller.fillHoles(in: mesh)
        XCTAssertEqual(boundaryEdgeCount(filled), 0)
    }

    func testBilateralSmoothKeepsTopology() {
        let mesh = makeCube()
        let smoothed = MeshDenoiser.bilateralSmooth(mesh, iterations: 1)
        XCTAssertEqual(smoothed.vertexCount, mesh.vertexCount)
        XCTAssertEqual(smoothed.triangleCount, mesh.triangleCount)
    }
}
