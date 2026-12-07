import Foundation

public enum PolylineMath {
    /// Ré-échantillonne une polyligne en `count` points équirépartis en distance cumulée.
    public static func resample(_ points: [SIMD2<Double>], count: Int, closed: Bool) -> [SIMD2<Double>] {
        guard points.count >= 2, count >= 2 else { return points }

        var lengths: [Double] = [0]
        var total = 0.0
        let segmentCount = closed ? points.count : points.count - 1
        for i in 0..<segmentCount {
            let a = points[i]
            let b = points[(i + 1) % points.count]
            total += (b - a).norm
            lengths.append(total)
        }
        guard total > 0 else { return Array(repeating: points[0], count: count) }

        var result: [SIMD2<Double>] = []
        var segment = 0
        let denominator = closed ? Double(count) : Double(count - 1)
        for k in 0..<count {
            let target = total * Double(k) / denominator
            while segment < lengths.count - 2 && lengths[segment + 1] < target {
                segment += 1
            }
            let segmentStart = lengths[segment]
            let segmentEnd = lengths[segment + 1]
            let t = segmentEnd > segmentStart ? (target - segmentStart) / (segmentEnd - segmentStart) : 0
            let a = points[segment % points.count]
            let b = points[(segment + 1) % points.count]
            result.append(a + (b - a) * t)
        }
        return result
    }

    /// Lissage de Laplace : chaque point se rapproche du milieu de ses voisins.
    public static func laplacianSmooth(
        _ points: [SIMD2<Double>],
        iterations: Int = 3,
        lambda: Double = 0.5,
        closed: Bool
    ) -> [SIMD2<Double>] {
        var current = points
        for _ in 0..<iterations {
            var next = current
            let start = closed ? 0 : 1
            let end = closed ? current.count : current.count - 1
            for i in start..<end {
                let previous = current[(i - 1 + current.count) % current.count]
                let following = current[(i + 1) % current.count]
                next[i] = current[i] + lambda * ((previous + following) / 2 - current[i])
            }
            current = next
        }
        return current
    }

    /// Fait tourner une polyligne fermée pour commencer au point le plus éloigné du centroïde,
    /// afin d'aligner le paramétrage de plusieurs courbes entre elles.
    public static func rotateToDominantStart(_ points: [SIMD2<Double>]) -> [SIMD2<Double>] {
        guard points.count > 2 else { return points }
        var centroid = SIMD2<Double>.zero
        for point in points { centroid += point }
        centroid /= Double(points.count)

        var bestIndex = 0
        var bestDistance = -1.0
        for (index, point) in points.enumerated() {
            let distance = (point - centroid).norm
            if distance > bestDistance {
                bestDistance = distance
                bestIndex = index
            }
        }
        return Array(points[bestIndex...]) + Array(points[..<bestIndex])
    }
}
