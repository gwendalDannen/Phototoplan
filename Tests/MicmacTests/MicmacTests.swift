import XCTest
import Foundation
import HullGeometry
@testable import Micmac

final class MicmacTests: XCTestCase {
    func testCommandBuilderLocalBinary() throws {
        let configuration = MicmacConfiguration(
            runnerMode: .localBinary,
            binaryPath: "MMVII",
            imagePattern: ".*JPG",
            commands: ["OriBundleAdj {pattern}"]
        )
        let commands = try MicmacCommandBuilder.build(
            from: configuration,
            workingDirectory: URL(fileURLWithPath: "/tmp/work")
        )
        XCTAssertEqual(commands.count, 1)
        XCTAssertEqual(commands[0].arguments, ["OriBundleAdj", ".*JPG"])
        XCTAssertEqual(commands[0].display, "OriBundleAdj .*JPG")
    }

    func testCommandBuilderDocker() throws {
        let configuration = MicmacConfiguration(
            runnerMode: .docker,
            dockerImage: "ghcr.io/micmac-v2/mmvii",
            imagePattern: ".*JPG",
            commands: ["ImageMetadata {pattern}"]
        )
        let commands = try MicmacCommandBuilder.build(
            from: configuration,
            workingDirectory: URL(fileURLWithPath: "/tmp/work")
        )
        XCTAssertEqual(
            commands[0].arguments,
            [
                "docker", "run", "--rm",
                "-v", "/tmp/work:/tmp/work",
                "-w", "/tmp/work",
                "ghcr.io/micmac-v2/mmvii",
                "MMVII",
                "ImageMetadata", ".*JPG"
            ]
        )
    }

    func testShellQuoting() {
        XCTAssertEqual(MicmacCommand.shellQuoted("OriBundleAdj"), "OriBundleAdj")
        XCTAssertEqual(MicmacCommand.shellQuoted(".*"), "'.*'")
        XCTAssertEqual(MicmacCommand.shellQuoted("my folder/img"), "'my folder/img'")
        XCTAssertEqual(MicmacCommand.shellQuoted("it's"), "'it'\\''s'")
    }

    func testPlyASCIIParsing() throws {
        let ply = """
        ply
        format ascii 1.0
        element vertex 3
        property float x
        property float y
        property float z
        end_header
        0 0 0
        1 0 0
        0 1 0
        """
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-ascii.ply")
        try ply.write(to: url, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: url) }

        let cloud = try PlyImporter.load(from: url)
        XCTAssertEqual(cloud.positions.count, 3)
        XCTAssertEqual(cloud.positions[1], SIMD3<Float>(1, 0, 0))
        XCTAssertEqual(cloud.positions[2], SIMD3<Float>(0, 1, 0))
    }

    func testPlyBinaryParsing() throws {
        var data = Data("ply\nformat binary_little_endian 1.0\n".utf8)
        data.append(Data("element vertex 2\nproperty float x\nproperty float y\nproperty float z\nend_header\n".utf8))
        func floatBits(_ value: Float) -> Data {
            var bits = value.bitPattern.littleEndian
            return withUnsafeBytes(of: &bits) { Data($0) }
        }
        data.append(floatBits(1.5))
        data.append(floatBits(2.5))
        data.append(floatBits(3.5))
        data.append(floatBits(-1))
        data.append(floatBits(0))
        data.append(floatBits(4))

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("test-binary.ply")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let cloud = try PlyImporter.load(from: url)
        XCTAssertEqual(cloud.positions.count, 2)
        XCTAssertEqual(cloud.positions[0], SIMD3<Float>(1.5, 2.5, 3.5))
        XCTAssertEqual(cloud.positions[1], SIMD3<Float>(-1, 0, 4))
    }

    func testCylindricalMesherOnCylinder() {
        var positions: [SIMD3<Float>] = []
        let angularCount = 32
        let axialCount = 8
        for a in 0..<angularCount {
            let theta = Float(a) / Float(angularCount) * 2 * Float.pi
            for t in 0..<axialCount {
                let z = Float(t) / Float(axialCount - 1) * 4 - 2
                positions.append(SIMD3<Float>(cos(theta), sin(theta), z))
            }
        }
        let cloud = PointCloud(positions: positions)
        let mesh = CylindricalMesher.mesh(from: cloud, angularResolution: 32, axialResolution: 8)

        XCTAssertFalse(mesh.triangles.isEmpty)
        for position in mesh.positions {
            let radius = sqrt(position.x * position.x + position.y * position.y)
            XCTAssertGreaterThan(radius, 0.8)
            XCTAssertLessThan(radius, 1.2)
            XCTAssertLessThanOrEqual(abs(position.z), 2.5)
        }
    }

    func testEmptyPipelineThrows() {
        let configuration = MicmacConfiguration(commands: [])
        XCTAssertThrowsError(try MicmacCommandBuilder.build(
            from: configuration,
            workingDirectory: URL(fileURLWithPath: "/tmp")
        ))
    }
}
