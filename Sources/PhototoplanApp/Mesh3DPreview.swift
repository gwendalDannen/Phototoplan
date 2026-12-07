import SwiftUI
import AppKit
import simd
import RealityKit
import HullGeometry

/// Aperçu 3D d'un TriangleMesh quelconque (maillage nettoyé, maillage importé),
/// construit dynamiquement via MeshResource — sans passer par un fichier USDZ.
struct TriangleMeshPreviewView: View {
    let mesh: TriangleMesh?

    var body: some View {
        RealityView { content in
            guard let mesh, let entity = Self.makeEntity(from: mesh) else { return }
            content.add(entity)

            let light = DirectionalLight()
            light.light?.intensity = 1000
            light.look(at: .zero, from: SIMD3(2, 3, 4), relativeTo: nil)
            content.add(light)
        } update: { _ in }
    }

    static func makeEntity(from mesh: TriangleMesh) -> ModelEntity? {
        guard !mesh.triangles.isEmpty else { return nil }

        var descriptor = MeshDescriptor(name: "hull")
        descriptor.positions = MeshBuffer(mesh.positions)
        descriptor.primitives = .triangles(mesh.triangles.flatMap { [$0.x, $0.y, $0.z] })
        guard let resource = try? MeshResource.generate(from: [descriptor]) else { return nil }

        let entity = ModelEntity(mesh: resource)
        entity.model?.materials = [SimpleMaterial(color: NSColor.systemBlue, isMetallic: false)]

        let bounds = entity.visualBounds(relativeTo: nil)
        let maxDimension = max(bounds.extents.x, bounds.extents.y, bounds.extents.z)
        if maxDimension > 0 {
            entity.scale = SIMD3(repeating: Float(2.0 / maxDimension))
        }
        // Convention navale (Z vertical) → RealityKit (Y vertical)
        entity.orientation = simd_quatf(angle: -.pi / 2, axis: SIMD3(1, 0, 0))
        entity.position = -entity.visualBounds(relativeTo: nil).center
        return entity
    }
}
