import Foundation

/// Une courbe navale 2D extraite de la coque.
/// - station : coupe transversale, coordonnées (largeur y, hauteur z)
/// - waterline : ligne d'eau, coordonnées (longueur x, largeur y)
/// - buttock : longitudinale, coordonnées (longueur x, hauteur z)
public struct HullSection: Identifiable, Sendable {
    public enum Kind: String, Sendable, Codable, CaseIterable, Identifiable {
        case station
        case waterline
        case buttock

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .station: return "Sections"
            case .waterline: return "Lignes d'eau"
            case .buttock: return "Longitudinales"
            }
        }
    }

    public let id: UUID
    public let kind: Kind
    public let position: Double
    public let points: [SIMD2<Double>]
    public let isClosed: Bool

    public init(id: UUID = UUID(), kind: Kind, position: Double, points: [SIMD2<Double>], isClosed: Bool) {
        self.id = id
        self.kind = kind
        self.position = position
        self.points = points
        self.isClosed = isClosed
    }
}

public struct HullLineSet: Sendable {
    public let stations: [HullSection]
    public let waterlines: [HullSection]
    public let buttocks: [HullSection]

    public init(stations: [HullSection] = [], waterlines: [HullSection] = [], buttocks: [HullSection] = []) {
        self.stations = stations
        self.waterlines = waterlines
        self.buttocks = buttocks
    }
}

public enum HullLines {
    /// Extrait les familles de courbes navales du maillage.
    /// Convention : X = longueur, Y = largeur, Z = hauteur.
    public static func extract(
        from mesh: TriangleMesh,
        stationCount: Int = 11,
        waterlineCount: Int = 9,
        buttockCount: Int = 7,
        insetFraction: Double = 0.02
    ) -> HullLineSet {
        guard mesh.bounds() != nil else {
            return HullLineSet()
        }
        return HullLineSet(
            stations: extractKind(mesh: mesh, kind: .station, count: stationCount, insetFraction: insetFraction),
            waterlines: extractKind(mesh: mesh, kind: .waterline, count: waterlineCount, insetFraction: insetFraction),
            buttocks: extractKind(mesh: mesh, kind: .buttock, count: buttockCount, insetFraction: insetFraction)
        )
    }

    private static func extractKind(
        mesh: TriangleMesh,
        kind: HullSection.Kind,
        count: Int,
        insetFraction: Double
    ) -> [HullSection] {
        guard count > 1, let bounds = mesh.bounds() else { return [] }

        let axisIndex: Int
        let normal: SIMD3<Float>
        switch kind {
        case .station:
            axisIndex = 0
            normal = SIMD3(1, 0, 0)
        case .waterline:
            axisIndex = 2
            normal = SIMD3(0, 0, 1)
        case .buttock:
            axisIndex = 1
            normal = SIMD3(0, 1, 0)
        }

        let low = Double(bounds.min[axisIndex])
        let high = Double(bounds.max[axisIndex])
        let span = high - low
        guard span > 0 else { return [] }

        let inset = span * insetFraction
        let step = (span - 2 * inset) / Double(count - 1)

        var sections: [HullSection] = []
        for index in 0..<count {
            let position = low + inset + step * Double(index)
            let plane = Plane(point: normal * Float(position), normal: normal)
            for polyline in intersect(mesh: mesh, plane: plane) where polyline.points.count >= 3 {
                let points = polyline.points.map { project($0, kind: kind) }
                sections.append(
                    HullSection(kind: kind, position: position, points: points, isClosed: polyline.isClosed)
                )
            }
        }
        return sections
    }

    private static func project(_ point: SIMD3<Float>, kind: HullSection.Kind) -> SIMD2<Double> {
        switch kind {
        case .station: return SIMD2(Double(point.y), Double(point.z))
        case .waterline: return SIMD2(Double(point.x), Double(point.y))
        case .buttock: return SIMD2(Double(point.x), Double(point.z))
        }
    }
}
