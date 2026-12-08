import Foundation

public struct TriangleMesh: Sendable {
    public var positions: [SIMD3<Float>]
    public var triangles: [SIMD3<UInt32>]

    public init(positions: [SIMD3<Float>] = [], triangles: [SIMD3<UInt32>] = []) {
        self.positions = positions
        self.triangles = triangles
    }

    public var vertexCount: Int { positions.count }
    public var triangleCount: Int { triangles.count }

    public func bounds() -> (min: SIMD3<Float>, max: SIMD3<Float>)? {
        guard let first = positions.first else { return nil }
        var low = first
        var high = first
        for point in positions {
            low = SIMD3(min(low.x, point.x), min(low.y, point.y), min(low.z, point.z))
            high = SIMD3(max(high.x, point.x), max(high.y, point.y), max(high.z, point.z))
        }
        return (low, high)
    }

    public static func loadOBJ(from url: URL) throws -> TriangleMesh {
        let data = try Data(contentsOf: url)
        guard let text = String(data: data, encoding: .utf8) else {
            throw MeshError.unsupportedFormat
        }
        var positions: [SIMD3<Float>] = []
        var triangles: [SIMD3<UInt32>] = []

        for rawLine in text.split(separator: "\n") {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("v ") {
                let parts = line.split(separator: " ")
                guard parts.count >= 4,
                      let x = Float(parts[1]),
                      let y = Float(parts[2]),
                      let z = Float(parts[3]) else { continue }
                positions.append(SIMD3(x, y, z))
            } else if line.hasPrefix("f ") {
                let tokens = line.split(separator: " ").dropFirst()
                var indices: [UInt32] = []
                for token in tokens {
                    let head = token.split(separator: "/").first.map(String.init) ?? String(token)
                    guard let index = UInt32(head), index >= 1 else { continue }
                    indices.append(index - 1)
                }
                guard indices.count >= 3 else { continue }
                for i in 1..<(indices.count - 1) {
                    triangles.append(SIMD3(indices[0], indices[i], indices[i + 1]))
                }
            }
        }
        return TriangleMesh(positions: positions, triangles: triangles)
    }

    public func writeOBJ(to url: URL) throws {
        var lines: [String] = []
        lines.reserveCapacity(positions.count + triangles.count)
        for point in positions {
            lines.append(String(format: "v %.6f %.6f %.6f", point.x, point.y, point.z))
        }
        for triangle in triangles {
            lines.append("f \(triangle.x + 1) \(triangle.y + 1) \(triangle.z + 1)")
        }
        try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
    }
}

public enum MeshError: LocalizedError {
    case unsupportedFormat
    case emptyMesh

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat: return "Format de fichier non pris en charge."
        case .emptyMesh: return "aucun triangle exploitable dans le modèle."
        }
    }
}

extension SIMD3 where Scalar == Float {
    public var length: Float { (x * x + y * y + z * z).squareRoot() }

    public var normalized: SIMD3<Float> {
        let l = length
        return l > 0 ? self / l : self
    }

    public func dotProduct(_ other: SIMD3<Float>) -> Float {
        x * other.x + y * other.y + z * other.z
    }

    public func crossProduct(_ other: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3(y * other.z - z * other.y, z * other.x - x * other.z, x * other.y - y * other.x)
    }
}
