import Foundation
import simd
import HullGeometry

public enum CylindricalMesher {
    public static func mesh(
        from cloud: PointCloud,
        angularResolution: Int = 72,
        axialResolution: Int = 64
    ) -> TriangleMesh {
        let points = cloud.positions
        guard points.count >= 4, angularResolution > 1, axialResolution > 1 else {
            return TriangleMesh()
        }

        let centroid = points.reduce(SIMD3<Float>.zero, +) / Float(points.count)
        var covariance = matrix_identity_float3x3
        for point in points {
            let centered = point - centroid
            covariance.columns.0 += SIMD3<Float>(centered.x * centered.x, centered.y * centered.x, centered.z * centered.x)
            covariance.columns.1 += SIMD3<Float>(centered.x * centered.y, centered.y * centered.y, centered.z * centered.y)
            covariance.columns.2 += SIMD3<Float>(centered.x * centered.z, centered.y * centered.z, centered.z * centered.z)
        }
        covariance = covariance / Float(max(points.count - 1, 1))

        var axis = SIMD3<Float>(1, 0, 0)
        for _ in 0..<32 {
            let next = covariance * axis
            let norm = simd_length(next)
            if norm < 1e-9 { break }
            axis = next / norm
        }
        let axisNorm = simd_length(axis)
        if axisNorm > 0 {
            axis = axis / axisNorm
        }

        let reference = abs(axis.x) < 0.9 ? SIMD3<Float>(1, 0, 0) : SIMD3<Float>(0, 1, 0)
        let uRaw = axis.crossProduct(reference)
        let uNorm = simd_length(uRaw)
        let u = uNorm > 0 ? uRaw / uNorm : uRaw
        let wRaw = axis.crossProduct(u)
        let wNorm = simd_length(wRaw)
        let w = wNorm > 0 ? wRaw / wNorm : wRaw

        var tMin = Float.greatestFiniteMagnitude
        var tMax = -Float.greatestFiniteMagnitude
        var projections: [(t: Float, theta: Float, radius: Float)] = []
        projections.reserveCapacity(points.count)
        for point in points {
            let centered = point - centroid
            let t = centered.dotProduct(axis)
            let pu = centered.dotProduct(u)
            let pw = centered.dotProduct(w)
            projections.append((t, atan2(pw, pu), sqrt(pu * pu + pw * pw)))
            tMin = min(tMin, t)
            tMax = max(tMax, t)
        }

        let tSpan = max(tMax - tMin, 1e-6)
        let tBinCount = axialResolution
        let angularBinCount = angularResolution

        var radiusGrid = [[Float]](
            repeating: [Float](repeating: -1, count: angularBinCount),
            count: tBinCount
        )
        for sample in projections {
            let tIndex = min(tBinCount - 1, max(0, Int(((sample.t - tMin) / tSpan) * Float(tBinCount))))
            let theta = sample.theta < 0 ? sample.theta + 2 * Float.pi : sample.theta
            let aIndex = min(angularBinCount - 1, max(0, Int((theta / (2 * Float.pi)) * Float(angularBinCount))))
            if sample.radius > radiusGrid[tIndex][aIndex] {
                radiusGrid[tIndex][aIndex] = sample.radius
            }
        }

        var positions: [SIMD3<Float>] = []
        var triangles: [SIMD3<UInt32>] = []
        var indices = [[UInt32?]](
            repeating: [UInt32?](repeating: nil, count: angularBinCount),
            count: tBinCount
        )

        func appendVertex(tIndex: Int, aIndex: Int) -> UInt32 {
            if let existing = indices[tIndex][aIndex] { return existing }
            let t = tMin + (Float(tIndex) + 0.5) / Float(tBinCount) * tSpan
            let theta = (Float(aIndex) + 0.5) / Float(angularBinCount) * 2 * Float.pi
            let radius = max(radiusGrid[tIndex][aIndex], 0)
            let direction = u * cos(theta) + w * sin(theta)
            let position = centroid + axis * t + direction * radius
            let index = UInt32(positions.count)
            positions.append(position)
            indices[tIndex][aIndex] = index
            return index
        }

        for tIndex in 0..<(tBinCount - 1) {
            for aIndex in 0..<angularBinCount {
                let aNext = (aIndex + 1) % angularBinCount
                let corners = [
                    indices[tIndex][aIndex] != nil || radiusGrid[tIndex][aIndex] >= 0,
                    indices[tIndex][aNext] != nil || radiusGrid[tIndex][aNext] >= 0,
                    indices[tIndex + 1][aNext] != nil || radiusGrid[tIndex + 1][aNext] >= 0,
                    indices[tIndex + 1][aIndex] != nil || radiusGrid[tIndex + 1][aIndex] >= 0
                ]
                guard corners.allSatisfy({ $0 }) else { continue }
                let v0 = appendVertex(tIndex: tIndex, aIndex: aIndex)
                let v1 = appendVertex(tIndex: tIndex, aIndex: aNext)
                let v2 = appendVertex(tIndex: tIndex + 1, aIndex: aNext)
                let v3 = appendVertex(tIndex: tIndex + 1, aIndex: aIndex)
                triangles.append(SIMD3<UInt32>(v0, v1, v2))
                triangles.append(SIMD3<UInt32>(v0, v2, v3))
            }
        }

        return TriangleMesh(positions: positions, triangles: triangles)
    }
}
