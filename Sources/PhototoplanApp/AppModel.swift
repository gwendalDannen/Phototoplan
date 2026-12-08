import SwiftUI
import HullGeometry
import MeshKit
import Fairing
import Export
import Photogrammetry
import Micmac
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

    enum CaptureQuality: String, CaseIterable, Identifiable {
        case medium
        case full

        var id: String { rawValue }

        var title: String {
            switch self {
            case .medium: return "Rapide"
            case .full: return "Complète"
            }
        }
    }

    enum EngineOption: String, CaseIterable, Identifiable {
        case realityKit
        case micmac

        var id: String { rawValue }

        var title: String {
            switch self {
            case .realityKit: return "RealityKit"
            case .micmac: return "MicMac v2"
            }
        }
    }

    var inputFolderURL: URL?
    var modelURL: URL?
    var mesh: TriangleMesh?
    var lineSet: HullLineSet?
    var fairedStations: [HullSection]?
    var captureQuality: CaptureQuality = .full
    var engineOption: EngineOption = .realityKit
    var micmacRunnerMode: MicmacConfiguration.RunnerMode = .docker
    var micmacBinaryPath = "MMVII"
    var micmacDockerImage = "ghcr.io/micmac-v2/mmvii"
    var micmacPattern = ".*"
    var micmacCommandsText = MicmacConfiguration.defaultPipeline.joined(separator: "\n")
    var lastExportURL: URL?
    var statusMessage = "Prêt"
    var isProcessing = false

    var canExport: Bool { lineSet != nil }

    func isStepDone(_ step: Step) -> Bool {
        switch step {
        case .capture: return inputFolderURL != nil
        case .photogrammetry: return modelURL != nil
        case .mesh: return mesh != nil
        case .plans: return lineSet != nil
        case .fairing: return fairedStations != nil
        case .exportStep: return lastExportURL != nil
        }
    }

    func stepSubtitle(_ step: Step) -> String {
        switch step {
        case .capture:
            if let folder = inputFolderURL { return folder.lastPathComponent }
            return "Aucune source"
        case .photogrammetry:
            return modelURL != nil ? "Modèle reconstruit" : "En attente d'images"
        case .mesh:
            if let mesh { return "\(mesh.triangleCount) triangles" }
            return "Aucun maillage"
        case .plans:
            guard let lineSet else { return "Aucune courbe" }
            return "\(lineSet.stations.count) sections · \(lineSet.waterlines.count) lignes d'eau"
        case .fairing:
            return fairedStations != nil ? "Plan lissé" : "Non appliqué"
        case .exportStep:
            if let last = lastExportURL { return last.lastPathComponent }
            return "Rien d'exporté"
        }
    }

    func makeEngine() -> any PhotogrammetryEngine {
        switch engineOption {
        case .realityKit:
            return ObjectCaptureService(
                configuration: ObjectCaptureConfiguration(
                    quality: captureQuality == .full ? .full : .medium
                )
            )
        case .micmac:
            return MicMacEngine(
                configuration: MicmacConfiguration(
                    runnerMode: micmacRunnerMode,
                    binaryPath: micmacBinaryPath,
                    dockerImage: micmacDockerImage,
                    imagePattern: micmacPattern,
                    commands: micmacCommandsText
                        .split(separator: "\n")
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                        .filter { !$0.isEmpty }
                )
            )
        }
    }

    func importPointCloud(from url: URL) {
        do {
            let cloud = try PlyImporter.load(from: url)
            let mesher = CylindricalMesher.mesh(from: cloud)
            mesh = mesher
            modelURL = nil
            statusMessage = "Nuage MicMac : \(cloud.positions.count) points → "
                + "\(mesher.triangleCount) triangles (maille 2.5D approchée)"
        } catch {
            statusMessage = "Erreur d'import PLY : \(error.localizedDescription)"
        }
    }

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
        lastExportURL = url
        statusMessage = "DXF exporté : \(url.lastPathComponent)"
    }

    func exportCSV(to url: URL) throws {
        guard let lineSet else { return }
        let content = OffsetsTable.csv(from: lineSet)
        try content.write(to: url, atomically: true, encoding: .utf8)
        lastExportURL = url
        statusMessage = "Tableau de cotes exporté : \(url.lastPathComponent)"
    }

    func exportOBJ(to url: URL) throws {
        guard let mesh else { return }
        try mesh.writeOBJ(to: url)
        lastExportURL = url
        statusMessage = "Maillage exporté : \(url.lastPathComponent)"
    }
}
