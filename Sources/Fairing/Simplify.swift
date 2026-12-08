import Foundation

extension SIMD2 where Scalar == Double {
    var norm: Double { (x * x + y * y).squareRoot() }

    func dotProduct(_ other: SIMD2<Double>) -> Double {
        x * other.x + y * other.y
    }
}

public enum Simplify {
    /// Réduit le nombre de points d'une polyligne en conservant la forme
    /// (algorithme de Douglas-Peucker, tolérance en mètres).
    public static func douglasPeucker(_ points: [SIMD2<Double>], tolerance: Double) -> [SIMD2<Double>] {
        guard points.count > 2 else { return points }
        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true

        var stack: [(Int, Int)] = [(0, points.count - 1)]
        while let (start, end) = stack.popLast() {
            guard end > start + 1 else { continue }
            var maxDistance = 0.0
            var maxIndex = start
            for index in (start + 1)..<end {
                let distance = pointToSegmentDistance(points[index], points[start], points[end])
                if distance > maxDistance {
                    maxDistance = distance
                    maxIndex = index
                }
            }
            if maxDistance > tolerance {
                keep[maxIndex] = true
                stack.append((start, maxIndex))
                stack.append((maxIndex, end))
            }
        }
        return points.enumerated().filter { keep[$0.offset] }.map { $0.element }
    }

    static func pointToSegmentDistance(
        _ point: SIMD2<Double>,
        _ segmentStart: SIMD2<Double>,
        _ segmentEnd: SIMD2<Double>
    ) -> Double {
        let segment = segmentEnd - segmentStart
        let lengthSquared = segment.dotProduct(segment)
        guard lengthSquared > 0 else { return (point - segmentStart).norm }
        let t = max(0, min(1, (point - segmentStart).dotProduct(segment) / lengthSquared))
        let projection = segmentStart + segment * t
        return (point - projection).norm
    }
}
