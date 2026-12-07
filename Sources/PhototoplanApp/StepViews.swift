import SwiftUI
import AppKit
import RealityKit
import UniformTypeIdentifiers
import HullGeometry
import Capture
import Photogrammetry

struct CaptureStepView: View {
    @Bindable var model: AppModel
    @State private var showVideoPicker = false
    @State private var extractedCount: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Acquisition").font(.title2).bold()
            Text(
                """
                Pour un bon résultat : bateau immobile, lumière diffuse (jour couvert), \
                évitez les reflets sur la coque. Faites le tour du bateau en 3 ceintures \
                de photos (hautes, moyennes, basses), ou filmez une vidéo lente et régulière.
                """
            )
            .foregroundStyle(.secondary)

            HStack {
                Button("Importer une vidéo…") { showVideoPicker = true }
                    .disabled(model.isProcessing)
                if let folder = model.inputFolderURL {
                    Label(folder.lastPathComponent, systemImage: "folder")
                }
            }

            if model.isProcessing {
                ProgressView("Extraction des images clés…")
            }
            if let count = extractedCount {
                Label("\(count) images clés extraites", systemImage: "checkmark.circle")
                    .foregroundStyle(.green)
            }

            Spacer()
            StatusFooterView(model: model)
        }
        .padding()
        .fileImporter(isPresented: $showVideoPicker, allowedContentTypes: [.movie]) { result in
            if case .success(let url) = result {
                extractKeyframes(from: url)
            }
        }
    }

    private func extractKeyframes(from url: URL) {
        model.isProcessing = true
        Task { @MainActor in
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let outputDirectory = FileManager.default.temporaryDirectory
                    .appendingPathComponent("PhototoplanFrames", isDirectory: true)
                let urls = try await KeyframeExtractor.extract(from: url, outputDirectory: outputDirectory)
                model.inputFolderURL = outputDirectory
                extractedCount = urls.count
                model.statusMessage = "\(urls.count) images clés extraites"
            } catch {
                model.statusMessage = "Erreur : \(error.localizedDescription)"
            }
            model.isProcessing = false
        }
    }
}

struct PhotogrammetryStepView: View {
    @Bindable var model: AppModel
    @State private var progress: Double = 0
    @State private var showFolderPicker = false
    @State private var runTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Photogrammétrie").font(.title2).bold()
            Text(
                "RealityKit Object Capture reconstruit un modèle 3D texturé à partir des images. "
                    + "Cette étape prend plusieurs minutes et consomme beaucoup de mémoire."
            )
            .foregroundStyle(.secondary)

            HStack {
                Button("Choisir un dossier d'images…") { showFolderPicker = true }
                    .disabled(model.isProcessing)
                if let folder = model.inputFolderURL {
                    Label(folder.lastPathComponent, systemImage: "folder")
                }
            }

            Button("Lancer la photogrammétrie") { start() }
                .buttonStyle(.borderedProminent)
                .disabled(model.inputFolderURL == nil || model.isProcessing)

            if model.isProcessing {
                ProgressView(value: progress)
                Text("Reconstruction en cours…").foregroundStyle(.secondary)
            }

            if let modelURL = model.modelURL {
                MeshPreviewView(modelURL: modelURL)
                    .frame(maxHeight: .infinity)
            }

            StatusFooterView(model: model)
        }
        .padding()
        .fileImporter(isPresented: $showFolderPicker, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result {
                model.inputFolderURL = url
            }
        }
        .onDisappear { runTask?.cancel() }
    }

    private func start() {
        guard let input = model.inputFolderURL else { return }
        model.isProcessing = true
        runTask = Task { @MainActor in
            let service = ObjectCaptureService()
            let outputDirectory = FileManager.default.temporaryDirectory
                .appendingPathComponent("PhototoplanOutput", isDirectory: true)
            let stream = await service.run(input: input, outputDirectory: outputDirectory)
            for await event in stream {
                switch event.kind {
                case .progress(let fraction):
                    progress = fraction
                case .completedModel(let url):
                    model.modelURL = url
                    model.loadMesh(from: url)
                case .failed(let message):
                    model.statusMessage = "Échec : \(message)"
                case .finished:
                    break
                }
            }
            model.isProcessing = false
        }
    }
}

struct MeshStepView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Nettoyage du maillage").font(.title2).bold()
            if let mesh = model.mesh {
                Text("Triangles : \(mesh.triangleCount) · Sommets : \(mesh.vertexCount)")
                Text(
                    "Le nettoyage supprime les composantes parasites, débruite la surface "
                        + "et bouche les trous manquants."
                )
                .foregroundStyle(.secondary)
            } else {
                Text("Lancez d'abord la photogrammétrie (étape 2).")
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button("Nettoyer") { model.cleanMesh() }
                    .disabled(model.mesh == nil || model.isProcessing)
                Button("Extraire les courbes navales") { model.extractLines() }
                    .disabled(model.mesh == nil || model.isProcessing)
            }
            if let lineSet = model.lineSet {
                Label(
                    "Sections : \(lineSet.stations.count) · Lignes d'eau : \(lineSet.waterlines.count) "
                        + "· Longitudinales : \(lineSet.buttocks.count)",
                    systemImage: "checkmark.circle"
                )
                .foregroundStyle(.green)
            }
            Spacer()
            StatusFooterView(model: model)
        }
        .padding()
    }
}

struct PlansStepView: View {
    let model: AppModel
    @State private var selectedKind: HullSection.Kind = .station

    private var sections: [HullSection] {
        guard let lineSet = model.lineSet else { return [] }
        switch selectedKind {
        case .station: return lineSet.stations
        case .waterline: return lineSet.waterlines
        case .buttock: return lineSet.buttocks
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Plans").font(.title2).bold()
            Picker("Famille", selection: $selectedKind) {
                ForEach(HullSection.Kind.allCases) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 420)
            if sections.isEmpty {
                Text("Aucune courbe : lancez l'extraction (étape 3).")
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                PlanCanvasView(sections: sections)
                    .frame(maxHeight: .infinity)
            }
            StatusFooterView(model: model)
        }
        .padding()
    }
}

struct FairingStepView: View {
    @Bindable var model: AppModel
    @State private var lambda: Double = 0.5
    @State private var passes: Double = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Lissage du plan").font(.title2).bold()
            Text(
                "Le lissage multi-sections aligne le paramétrage de toutes les sections puis "
                    + "lisse les coefficients le long de la coque : le plan devient « fair »."
            )
            .foregroundStyle(.secondary)
            HStack {
                Text(String(format: "Force : %.2f", lambda))
                    .frame(width: 110, alignment: .leading)
                Slider(value: $lambda, in: 0...1)
            }
            HStack {
                Text("Passes : \(Int(passes))")
                    .frame(width: 110, alignment: .leading)
                Slider(value: $passes, in: 1...10)
            }
            Button("Appliquer le lissage") {
                model.applyFairing(lambda: lambda, passes: Int(passes))
            }
            .disabled((model.lineSet?.stations.isEmpty ?? true) || model.isProcessing)
            if let faired = model.fairedStations, !faired.isEmpty {
                PlanCanvasView(sections: faired)
                    .frame(maxHeight: .infinity)
            } else {
                Spacer()
            }
            StatusFooterView(model: model)
        }
        .padding()
    }
}

struct ExportStepView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Export").font(.title2).bold()
            Text("Le DXF s'ouvre dans tout logiciel de CAO ; le CSV contient le tableau de cotes.")
                .foregroundStyle(.secondary)
            HStack {
                Button("Exporter en DXF…") {
                    if let url = SavePanelHelper.run(nameExtension: "dxf") {
                        try? model.exportDXF(to: url)
                    }
                }
                .disabled(!model.canExport)
                Button("Exporter le tableau de cotes (CSV)…") {
                    if let url = SavePanelHelper.run(nameExtension: "csv") {
                        try? model.exportCSV(to: url)
                    }
                }
                .disabled(!model.canExport)
            }
            Spacer()
            StatusFooterView(model: model)
        }
        .padding()
    }
}

struct StatusFooterView: View {
    let model: AppModel

    var body: some View {
        HStack {
            if model.isProcessing {
                ProgressView().controlSize(.small)
            }
            Text(model.statusMessage)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

enum SavePanelHelper {
    static func run(nameExtension: String) -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: nameExtension) ?? .data]
        panel.nameFieldExtension = nameExtension
        return panel.runModal() == .OK ? panel.url : nil
    }
}
