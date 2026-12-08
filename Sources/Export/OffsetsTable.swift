import Foundation
import HullGeometry
import Fairing

/// Tableau de cotes au format CSV (format long) : chaque ligne donne un point
/// échantillonné d'une courbe, prêt à tracer à l'échelle réelle.
public enum OffsetsTable {
    public static func csv(from sections: [HullSection], samplesPerSection: Int = 24) -> String {
        var rows: [String] = ["kind,position_m,point_index,u_m,v_m"]
        for section in sections {
            let sampled = PolylineMath.resample(
                section.points,
                count: samplesPerSection,
                closed: section.isClosed
            )
            for (index, point) in sampled.enumerated() {
                rows.append(
                    "\(section.kind.rawValue),"
                        + String(format: "%.3f", section.position) + ","
                        + "\(index),"
                        + String(format: "%.1f", point.x) + ","
                        + String(format: "%.1f", point.y)
                )
            }
        }
        return rows.joined(separator: "\n")
    }

    public static func csv(from lineSet: HullLineSet, samplesPerSection: Int = 24) -> String {
        let all = lineSet.stations + lineSet.waterlines + lineSet.buttocks
        return csv(from: all, samplesPerSection: samplesPerSection)
    }
}
