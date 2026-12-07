import SwiftUI
import HullGeometry
import MeshKit
import Fairing
import Export
import Photogrammetry
import Capture

@Observable
@MainActor
final class AppModel {
    enum Step: String, CaseIterable, Identifiable {
        case capture
        case photogrammetry
        case mesh
        case plans
        case fairing
        case exportStep = "export"

        var id: String { rawValue }

        var title: String {
            switch self {
            case .capture: return "1 · Capture"
            case .photogrammetry: return "2 · Photogrammétrie"
            case .mesh: return "3 · Nettoyage mesh"
            case .plans: return "4 · Plans"
            case .fairing: return "5 · Lissage"
            case .exportStep: return "6 · Export"
            }
        }

        var symbol: String {
            switch self {
            case .capture: return "camera"
            case .photogrammetry: return "view.3d"
            case .mesh: return "square.3.layers.3d"
            case .plans: return "pencil.and.ruler"
            case .fairing: return "wand.and.stars"
            case .exportStep: return "square.and.arrow.up"
            }
        }
    }

    var currentStep: Step = .capture
    var inputFolderURL: URL?
    var modelURL: URL?
    var mesh: TriangleMesh?
    var lineSet: HullLineSet?
    var fairedStations: [HullSection]?
    var statusMessage = "Prêt"
    var isProcessing = false

    var canExport: Bool { lineSet != nil }

    func loadMesh(from modelFileURL: URL) {
        do {
            let loaded = try USDZMeshImporter.loadTriangleMesh(from: modelFileURL)
            mesh = loaded
            statusMessage = "Maillage chargé : \(loaded.triangleCount) triangles"
        } catch {
            statusMessage = "Impossible de charger le maillage : \(error.localizedDescription)"
        }
    }

    func cleanMesh() {
        guard var current = mesh else { return }
        isProcessing = true
        statusMessage = "Nettoyage du maillage…"
        current = MeshCleanup.keepingLargestComponents(of: current, minimumTriangles: 100)
        current = MeshDenoiser.bilateralSmooth(current, iterations: 2)
        current = HoleFiller.fillHoles(in: current)
        mesh = current
        isProcessing = false
        statusMessage = "Maillage nettoyé : \(current.triangleCount) triangles"
    }

    func extractLines() {
        guard let current = mesh else { return }
        isProcessing = true
        statusMessage = "Extraction des courbes navales…"
        let extracted = HullLines.extract(from: current)
        lineSet = extracted
        fairedStations = nil
        isProcessing = false
        statusMessage = "Courbes extraites : \(extracted.stations.count) sections, "
            + "\(extracted.waterlines.count) lignes d'eau, \(extracted.buttocks.count) longitudinales"
    }

    func applyFairing(lambda: Double, passes: Int) {
        guard let stations = lineSet?.stations, !stations.isEmpty else { return }
        isProcessing = true
        statusMessage = "Lissage multi-sections…"
        fairedStations = StationFairing.fair(stations, passes: passes, lambda: lambda)
        isProcessing = false
        statusMessage = "Lissage appliqué à \(fairedStations?.count ?? 0) sections"
    }

    func exportDXF(to url: URL) throws {
        let sections = fairedStations ?? lineSet?.stations ?? []
        try DXFExporter.write(sections: sections, to: url)
        statusMessage = "DXF exporté : \(url.lastPathComponent)"
    }

    func exportCSV(to url: URL) throws {
        guard let lineSet else { return }
        let content = OffsetsTable.csv(from: lineSet)
        try content.write(to: url, atomically: true, encoding: .utf8)
        statusMessage = "Tableau de cotes exporté : \(url.lastPathComponent)"
    }
}
