import Foundation
import ModelIO
import SceneKit
import HullGeometry

/// Convertit un modèle USDZ produit par Object Capture en TriangleMesh exploitable.
public enum USDZMeshImporter {
    public static func loadTriangleMesh(from url: URL) throws -> TriangleMesh {
        if let mesh = loadWithModelIO(url: url) {
            return mesh
        }
        if let mesh = loadWithSceneKit(url: url) {
            return mesh
        }
        throw MeshError.emptyMesh
    }

    private static func loadWithModelIO(url: URL) -> TriangleMesh? {
        let asset = MDLAsset(url: url)
        var positions: [SIMD3<Float>] = []
        var triangles: [SIMD3<UInt32>] = []

        for objectIndex in 0..<asset.count {
            guard let mesh = asset.object(at: objectIndex) as? MDLMesh else { continue }

            let descriptor = mesh.vertexDescriptor
            let attributes = descriptor.attributes.compactMap { $0 as? MDLVertexAttribute }
            let positionAttribute = attributes.first {
                $0.name.caseInsensitiveCompare(MDLVertexAttributePosition) == .orderedSame
            }

            let bufferIndex = positionAttribute?.bufferIndex ?? 0
            let offset = positionAttribute?.offset ?? 0
            guard bufferIndex < mesh.vertexBuffers.count else { continue }
            let vertexBuffer = mesh.vertexBuffers[bufferIndex]

            let layout = descriptor.layouts[bufferIndex] as? MDLVertexBufferLayout
            var stride = Int(layout?.stride ?? 0)
            if stride < MemoryLayout<SIMD3<Float>>.size {
                stride = MemoryLayout<SIMD3<Float>>.size
            }

            let vertexCount = Int(mesh.vertexCount)
            guard vertexCount > 0 else { continue }

            let vertexData = data(from: vertexBuffer)
            guard vertexData.count >= offset + MemoryLayout<SIMD3<Float>>.size else { continue }

            let baseIndex = UInt32(positions.count)
            let bufferPositions = vertexData.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> [SIMD3<Float>] in
                var result: [SIMD3<Float>] = []
                result.reserveCapacity(vertexCount)
                for i in 0..<vertexCount {
                    let byteOffset = offset + i * stride
                    guard byteOffset + MemoryLayout<SIMD3<Float>>.size <= vertexData.count else { break }
                    let point = raw.loadUnaligned(fromByteOffset: byteOffset, as: SIMD3<Float>.self)
                    result.append(point)
                }
                return result
            }
            positions.append(contentsOf: bufferPositions)

            for case let submesh as MDLSubmesh in (mesh.submeshes ?? []) {
                let indexCount = submesh.indexCount
                guard indexCount >= 3 else { continue }
                let indexData = data(from: submesh.indexBuffer)
                switch submesh.indexType {
                case .uInt32:
                    indexData.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
                        appendTriangles(
                            from: raw.assumingMemoryBound(to: UInt32.self),
                            count: min(indexCount, indexData.count / MemoryLayout<UInt32>.size),
                            offset: baseIndex,
                            into: &triangles
                        )
                    }
                case .uInt16:
                    indexData.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
                        appendTriangles(
                            from: raw.assumingMemoryBound(to: UInt16.self),
                            count: min(indexCount, indexData.count / MemoryLayout<UInt16>.size),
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

        guard !triangles.isEmpty else { return nil }
        return TriangleMesh(positions: positions, triangles: triangles)
    }

    private static func loadWithSceneKit(url: URL) -> TriangleMesh? {
        guard let scene = try? SCNScene(url: url, options: nil) else { return nil }
        var positions: [SIMD3<Float>] = []
        var triangles: [SIMD3<UInt32>] = []

        scene.rootNode.enumerateHierarchy { node, _ in
            guard let geometry = node.geometry,
                  let vertexSource = geometry.geometrySources(for: .vertex).first else { return }

            let vertexData = vertexSource.data
            let stride = max(vertexSource.dataStride, MemoryLayout<SIMD3<Float>>.size)
            let offset = vertexSource.offset
            let count = vertexSource.vectorCount
            let baseIndex = UInt32(positions.count)

            vertexData.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
                for i in 0..<count {
                    let byteOffset = offset + i * stride
                    guard byteOffset + MemoryLayout<SIMD3<Float>>.size <= vertexData.count else { break }
                    positions.append(raw.loadUnaligned(fromByteOffset: byteOffset, as: SIMD3<Float>.self))
                }
            }

            for element in geometry.geometryElements {
                guard element.primitiveType == .triangles else { continue }
                let indexCount = element.primitiveCount * 3
                guard indexCount >= 3 else { continue }
                let indexData = element.data
                let bytesPerIndex = element.bytesPerIndex
                indexData.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
                    if bytesPerIndex == MemoryLayout<UInt32>.size {
                        appendTriangles(
                            from: raw.assumingMemoryBound(to: UInt32.self),
                            count: min(indexCount, indexData.count / MemoryLayout<UInt32>.size),
                            offset: baseIndex,
                            into: &triangles
                        )
                    } else if bytesPerIndex == MemoryLayout<UInt16>.size {
                        appendTriangles(
                            from: raw.assumingMemoryBound(to: UInt16.self),
                            count: min(indexCount, indexData.count / MemoryLayout<UInt16>.size),
                            offset: baseIndex,
                            into: &triangles
                        )
                    }
                }
            }
        }

        guard !triangles.isEmpty else { return nil }
        return TriangleMesh(positions: positions, triangles: triangles)
    }

    private static func data(from buffer: MDLMeshBuffer) -> Data {
        let map = buffer.map()
        return Data(bytes: map.bytes, count: buffer.length)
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
