import Foundation
import HullGeometry
import Fairing

/// Export des courbes au format DXF ASCII (entités LWPOLYLINE, une couche par famille).
public enum DXFExporter {
    public static func write(sections: [HullSection], to url: URL) throws {
        var lines: [String] = []
        lines.append("0"); lines.append("SECTION")
        lines.append("2"); lines.append("HEADER")
        lines.append("9"); lines.append("$ACADVER")
        lines.append("1"); lines.append("AC1009")
        lines.append("0"); lines.append("ENDSEC")
        lines.append("0"); lines.append("SECTION")
        lines.append("2"); lines.append("ENTITIES")

        for section in sections {
            guard section.points.count >= 2 else { continue }
            lines.append("0"); lines.append("LWPOLYLINE")
            lines.append("8"); lines.append(layerName(for: section.kind))
            lines.append("90"); lines.append(String(section.points.count))
            lines.append("70"); lines.append(section.isClosed ? "1" : "0")
            for point in section.points {
                lines.append("10")
                lines.append(String(format: "%.4f", point.x))
                lines.append("20")
                lines.append(String(format: "%.4f", point.y))
            }
        }

        lines.append("0"); lines.append("ENDSEC")
        lines.append("0"); lines.append("EOF")
        try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    public static func layerName(for kind: HullSection.Kind) -> String {
        switch kind {
        case .station: return "SECTIONS"
        case .waterline: return "WATERLINES"
        case .buttock: return "BUTTOCKS"
        }
    }
}
