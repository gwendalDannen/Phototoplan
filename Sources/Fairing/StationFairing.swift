import Foundation
import HullGeometry

public enum StationFairing {
    /// Lissage multi-sections : les sections sont ré-échantillonnées dans une base commune
    /// (même nombre de points, même point de départ) puis les coefficients sont lissés
    /// le long de l'axe des stations. C'est ce qui rend le plan "fair" (sans bosses)
    /// au lieu de sections lisses mais incohérentes entre elles.
    public static func fair(
        _ sections: [HullSection],
        sampleCount: Int = 64,
        passes: Int = 3,
        lambda: Double = 0.5
    ) -> [HullSection] {
        let sorted = sections.sorted { $0.position < $1.position }
        guard sorted.count > 2, sampleCount >= 2 else { return sorted }

        var matrix: [[SIMD2<Double>]] = []
        for section in sorted {
            var points = section.points
            if section.isClosed {
                points = PolylineMath.rotateToDominantStart(points)
            }
            matrix.append(PolylineMath.resample(points, count: sampleCount, closed: section.isClosed))
        }

        var smoothed = matrix
        for _ in 0..<passes {
            var next = smoothed
            for row in 1..<(smoothed.count - 1) {
                for column in 0..<sampleCount {
                    let previous = smoothed[row - 1][column]
                    let current = smoothed[row][column]
                    let following = smoothed[row + 1][column]
                    next[row][column] = current + lambda * ((previous + following) / 2 - current)
                }
            }
            smoothed = next
        }

        return zip(sorted, smoothed).map { section, points in
            HullSection(
                id: section.id,
                kind: section.kind,
                position: section.position,
                points: points,
                isClosed: section.isClosed
            )
        }
    }
}
