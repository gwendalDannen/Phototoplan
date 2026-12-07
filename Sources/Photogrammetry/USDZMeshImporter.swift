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
            guard let vertexBuffer = mesh.vertexBuffers.first else { continue }

            let descriptor = mesh.vertexDescriptor
            guard let positionAttribute = descriptor.attributes
                .compactMap({ $0 as? MDLVertexAttribute })
                .first(where: { $0.name == MDLVertexAttributePosition }),
                  positionAttribute.format == .float3,
                  let layout = descriptor.layouts[positionAttribute.bufferIndex] as? MDLVertexBufferLayout
            else { continue }

            let stride = Int(layout.stride)
            let offset = positionAttribute.offset
            let base = vertexBuffer.contents()
            let baseIndex = UInt32(positions.count)

            for i in 0..<mesh.vertexCount {
                let point = base.load(fromByteOffset: offset + i * stride, as: SIMD3<Float>.self)
                positions.append(point)
            }

            for case let submesh as MDLSubmesh in mesh.submeshes {
                let indexCount = submesh.indexCount
                let contents = submesh.indexBuffer.contents()
                switch submesh.indexType {
                case .uInt32:
                    let indices = contents.bindMemory(to: UInt32.self, capacity: indexCount)
                    appendTriangles(from: indices, count: indexCount, offset: baseIndex, into: &triangles)
                case .uInt16:
                    let indices = contents.bindMemory(to: UInt16.self, capacity: indexCount)
                    appendTriangles(from: indices, count: indexCount, offset: baseIndex, into: &triangles)
                @unknown default:
                    break
                }
            }
        }

        guard !triangles.isEmpty else { throw MeshError.emptyMesh }
        return TriangleMesh(positions: positions, triangles: triangles)
    }

    private static func appendTriangles<Scalar: FixedWidthInteger>(
        from indices: UnsafePointer<Scalar>,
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
