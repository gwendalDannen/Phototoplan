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

        var name: String {
            switch self {
            case .capture: return "Capture"
            case .photogrammetry: return "Photogrammétrie"
            case .mesh: return "Nettoyage mesh"
            case .plans: return "Plans"
            case .fairing: return "Lissage"
            case .exportStep: return "Export"
            }
        }

        var tint: Color {
            switch self {
            case .capture: return .blue
            case .photogrammetry: return .purple
            case .mesh: return .orange
            case .plans: return .indigo
            case .fairing: return .pink
            case .exportStep: return .mint
            }
        }
    }

    enum CaptureQuality: String, CaseIterable, Identifiable {
        case preview
        case reduced
        case medium
        case full

        var id: String { rawValue }

        var title: String {
            switch self {
            case .preview: return "Brouillon"
            case .reduced: return "Réduite"
            case .medium: return "Standard"
            case .full: return "Complète"
            }
        }

        var objectCaptureQuality: ObjectCaptureConfiguration.Quality {
            switch self {
            case .preview: return .preview
            case .reduced: return .reduced
            case .medium: return .medium
            case .full: return .full
            }
        }
    }

    var inputFolderURL: URL?
    var modelURL: URL?
    var mesh: TriangleMesh?
    var lineSet: HullLineSet?
    var fairedStations: [HullSection]?
    var captureQuality: CaptureQuality = .medium
    var lastExportURL: URL?
    var statusMessage = "Prêt"
    var isProcessing = false

    var pendingVideoURL: URL?
    var automaticFrameRate = true
    var framesPerSecond = 2.0
    var maxFrameCount = 240
    var extractedCount: Int?
    var photogrammetryProgress = 0.0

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

    func saveProject(to directory: URL) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

            var imageCount = 0
            if let input = inputFolderURL {
                let scoped = input.startAccessingSecurityScopedResource()
                defer { if scoped { input.stopAccessingSecurityScopedResource() } }
                let imagesDirectory = directory.appendingPathComponent("images", isDirectory: true)
                try FileManager.default.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
                let imageExtensions = ["jpg", "jpeg", "png", "heic", "heif", "tiff"]
                let items = (try? FileManager.default.contentsOfDirectory(
                    at: input,
                    includingPropertiesForKeys: nil
                )) ?? []
                for item in items {
                    let destination = imagesDirectory.appendingPathComponent(item.lastPathComponent)
                    try? FileManager.default.removeItem(at: destination)
                    try FileManager.default.copyItem(at: item, to: destination)
                    if imageExtensions.contains(item.pathExtension.lowercased()) {
                        imageCount += 1
                    }
                }
            }

            if let modelURL {
                let destination = directory.appendingPathComponent("modele.usdz")
                try? FileManager.default.removeItem(at: destination)
                try FileManager.default.copyItem(at: modelURL, to: destination)
            }

            if let mesh {
                try mesh.writeOBJ(to: directory.appendingPathComponent("maillage.obj"))
            }

            if let sections = fairedStations ?? lineSet?.stations, !sections.isEmpty {
                try DXFExporter.write(sections: sections, to: directory.appendingPathComponent("plans.dxf"))
            }

            if let lineSet {
                try OffsetsTable.csv(from: lineSet).write(
                    to: directory.appendingPathComponent("cotes.csv"),
                    atomically: true,
                    encoding: .utf8
                )
            }

            let metadata = ProjectMetadata(
                createdAt: Date(),
                captureQuality: captureQuality.title,
                imageCount: imageCount,
                triangleCount: mesh?.triangleCount,
                stationCount: lineSet?.stations.count,
                waterlineCount: lineSet?.waterlines.count,
                buttockCount: lineSet?.buttocks.count,
                fairedSectionCount: fairedStations?.count
            )
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(metadata)
            try data.write(to: directory.appendingPathComponent("projet.json"))

            let readme = """
                Phototoplan — Dossier de projet

                Contenu :
                - images/ : photos ou images clés utilisées pour la photogrammétrie
                - modele.usdz : modèle 3D reconstruit par Object Capture
                - maillage.obj : maillage nettoyé (importable dans Rhino, Blender…)
                - plans.dxf : courbes navales (sections, lignes d'eau) — ouvrable dans toute CAO
                - cotes.csv : tableau de cotes
                - projet.json : métadonnées du projet

                Qualité de reconstruction : \(captureQuality.title)
                """
            try readme.write(
                to: directory.appendingPathComponent("LISEZMOI.txt"),
                atomically: true,
                encoding: .utf8
            )

            lastExportURL = directory
            statusMessage = "Projet enregistré : \(directory.lastPathComponent) (\(imageCount) images)"
        } catch {
            statusMessage = "Échec de l'enregistrement du projet : \(error.localizedDescription)"
        }
    }

    private struct ProjectMetadata: Encodable {
        var createdAt: Date
        var captureQuality: String
        var imageCount: Int
        var triangleCount: Int?
        var stationCount: Int?
        var waterlineCount: Int?
        var buttockCount: Int?
        var fairedSectionCount: Int?
    }
}
