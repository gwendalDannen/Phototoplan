import Foundation
import ModelIO
import HullGeometry

/// Convertit un modèle USDZ produit par Object Capture en TriangleMesh exploitable.
public enum USDZMeshImporter {
    public static func loadTriangleMesh(from url: URL) throws -> TriangleMesh {
        let asset = MDLAsset(url: url)
        var positions: [SIMD3<Float>] = []
        var triangles: [SIMD3<UInt32>] = []

        for objectIndex in 0..<asset.count {
            guard let mesh = asset.object(at: objectIndex) as? MDLMesh else { continue }

            let descriptor = mesh.vertexDescriptor
            guard let positionAttribute = descriptor.attributes
                .compactMap({ $0 as? MDLVertexAttribute })
                .first(where: { $0.name == MDLVertexAttributePosition }),
                  positionAttribute.format == .float3,
                  positionAttribute.bufferIndex < mesh.vertexBuffers.count,
                  let vertexBuffer = mesh.vertexBuffers[positionAttribute.bufferIndex] as? MDLMeshBufferData,
                  let layout = descriptor.layouts[positionAttribute.bufferIndex] as? MDLVertexBufferLayout
            else { continue }

            let stride = Int(layout.stride)
            let offset = positionAttribute.offset
            let baseIndex = UInt32(positions.count)
            let vertexData = vertexBuffer.data
            let vertexCount = mesh.vertexCount

            let bufferPositions = vertexData.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> [SIMD3<Float>] in
                var result: [SIMD3<Float>] = []
                result.reserveCapacity(vertexCount)
                for i in 0..<vertexCount {
                    let point = raw.loadUnaligned(fromByteOffset: offset + i * stride, as: SIMD3<Float>.self)
                    result.append(point)
                }
                return result
            }
            positions.append(contentsOf: bufferPositions)

            for case let submesh as MDLSubmesh in (mesh.submeshes ?? []) {
                let indexCount = submesh.indexCount
                guard let indexBuffer = submesh.indexBuffer as? MDLMeshBufferData else { continue }
                let indexData = indexBuffer.data
                switch submesh.indexType {
                case .uInt32:
                    indexData.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
                        appendTriangles(
                            from: raw.assumingMemoryBound(to: UInt32.self),
                            count: indexCount,
                            offset: baseIndex,
                            into: &triangles
                        )
                    }
                case .uInt16:
                    indexData.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
                        appendTriangles(
                            from: raw.assumingMemoryBound(to: UInt16.self),
                            count: indexCount,
                            offset: baseIndex,
                            into: &triangles
                        )
                    }
                case .invalid, .uInt8:
                    break
                @unknown default:
                    break
                }
            }
        }

        guard !triangles.isEmpty else { throw MeshError.emptyMesh }
        return TriangleMesh(positions: positions, triangles: triangles)
    }

    private static func appendTriangles<Scalar: FixedWidthInteger>(
        from indices: UnsafeBufferPointer<Scalar>,
        count: Int,
        offset: UInt32,
        into triangles: inout [SIMD3<UInt32>]
    ) {
        var i = 0
        while i + 2 < count {
            triangles.append(
                SIMD3(
                    offset + UInt32(indices[i]),
                    offset + UInt32(indices[i + 1]),
                    offset + UInt32(indices[i + 2])
                )
            )
            i += 3
        }
    }
}
