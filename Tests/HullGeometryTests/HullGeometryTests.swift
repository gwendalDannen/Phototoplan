import XCTest
@testable import HullGeometry

final class HullGeometryTests: XCTestCase {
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

    func testPlaneIntersectionOnCube() {
        let mesh = makeCube()
        let plane = Plane(point: SIMD3(0, 0, 0.5), normal: SIMD3(0, 0, 1))
        let polylines = intersect(mesh: mesh, plane: plane)
        XCTAssertEqual(polylines.count, 1)
        // 4 coins + 4 points intermédiaires aux diagonales des faces
        XCTAssertEqual(polylines[0].points.count, 8)
        XCTAssertTrue(polylines[0].isClosed)
    }

    func testOBJRoundtrip() throws {
        let mesh = makeCube()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("cube_test_\(UUID().uuidString).obj")
        try mesh.writeOBJ(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let loaded = try TriangleMesh.loadOBJ(from: url)
        XCTAssertEqual(loaded.vertexCount, mesh.vertexCount)
        XCTAssertEqual(loaded.triangleCount, mesh.triangleCount)
    }

    func testOBJLoaderHandlesFaceTokens() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("tokens_\(UUID().uuidString).obj")
        let content = "v 0 0 0\nv 1 0 0\nv 0 1 0\nf 1/1/1 2/2/2 3/3/3\n"
        try content.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }

        let loaded = try TriangleMesh.loadOBJ(from: url)
        XCTAssertEqual(loaded.vertexCount, 3)
        XCTAssertEqual(loaded.triangleCount, 1)
        XCTAssertEqual(loaded.triangles[0], SIMD3<UInt32>(0, 1, 2))
    }

    func testExtractHullLines() {
        let mesh = makeCube()
        let lineSet = HullLines.extract(from: mesh)
        XCTAssertEqual(lineSet.stations.count, 11)
        XCTAssertEqual(lineSet.waterlines.count, 9)
        XCTAssertEqual(lineSet.buttocks.count, 7)
        XCTAssertFalse(lineSet.stations[0].points.isEmpty)
    }

    func testBounds() {
        let mesh = makeCube()
        let bounds = mesh.bounds()
        XCTAssertNotNil(bounds)
        XCTAssertEqual(bounds?.min, SIMD3<Float>(0, 0, 0))
        XCTAssertEqual(bounds?.max, SIMD3<Float>(1, 1, 1))
    }
}
