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
    @State private var showPhotoPicker = false
    @State private var showImageFilesPicker = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            StepHeader(step: .capture, model: model)
            Text(
                """
                Pour un bon résultat : bateau immobile, lumière diffuse (jour couvert), \
                évitez les reflets sur la coque. Faites le tour du bateau en 3 ceintures \
                de photos (hautes, moyennes, basses), ou filmez une vidéo lente et régulière.
                """
            )
            .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Button("Importer une vidéo…") { showVideoPicker = true }
                        .disabled(model.isProcessing)
                    Button("Importer un dossier de photos…") { showPhotoPicker = true }
                        .disabled(model.isProcessing)
                    Button("Importer des images…") { showImageFilesPicker = true }
                        .disabled(model.isProcessing)
                    if let folder = model.inputFolderURL {
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([folder])
                        } label: {
                            Label(folder.lastPathComponent, systemImage: "folder")
                        }
                        .buttonStyle(.plain)
                        .help("Ouvrir dans le Finder")
                    }
                }

            if let video = model.pendingVideoURL {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Vidéo : \(video.lastPathComponent)", systemImage: "film")
                    Toggle("Cadence automatique", isOn: $model.automaticFrameRate)
                    if model.automaticFrameRate {
                        Text("Extraction automatique des images les plus nettes et variées.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        HStack {
                            Text("Images par seconde :")
                            Slider(value: $model.framesPerSecond, in: 0.1...10, step: 0.1)
                            Text("\(String(format: "%.1f", model.framesPerSecond)) im/s")
                                .monospacedDigit()
                                .frame(width: 70, alignment: .trailing)
                        }
                        Text("Une image toutes les \(String(format: "%g", 1 / model.framesPerSecond)) s le long de la vidéo.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Stepper(
                        "Maximum : \(model.maxFrameCount) images",
                        value: $model.maxFrameCount,
                        in: 20...600,
                        step: 20
                    )
                    Button("Extraire les images clés") {
                        extractKeyframes(from: video)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(model.isProcessing)
                }
                }
            }
            .cardBackground()

            if model.isProcessing {
                ProgressView("Extraction des images clés…")
            }
            if let count = model.extractedCount {
                HStack {
                    Label("\(count) images prêtes pour la photogrammétrie", systemImage: "checkmark.circle")
                        .foregroundStyle(.green)
                    if let folder = model.inputFolderURL {
                        Button("Ouvrir dans le Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([folder])
                        }
                        .buttonStyle(.link)
                    }
                }
            }

            Spacer()
            StatusFooterView(model: model)
        }
        .padding(24)
        .tint(.blue)
        .fileImporter(isPresented: $showVideoPicker, allowedContentTypes: [.movie]) { result in
            if case .success(let url) = result {
                model.pendingVideoURL = url
            }
        }
        .fileImporter(isPresented: $showPhotoPicker, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result {
                importPhotoFolder(url)
            }
        }
        .fileImporter(
            isPresented: $showImageFilesPicker,
            allowedContentTypes: [.image],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                importImageFiles(urls)
            }
        }
    }

    private func importPhotoFolder(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let imageExtensions = ["jpg", "jpeg", "png", "heic", "heif", "tiff"]
        let count = (try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: nil
        ))?.filter { imageExtensions.contains($0.pathExtension.lowercased()) }.count ?? 0
        model.pendingVideoURL = nil
        model.inputFolderURL = url
        model.extractedCount = count
        model.statusMessage = "Dossier de photos sélectionné : \(count) images"
    }

    private func importImageFiles(_ urls: [URL]) {
        let outputDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PhototoplanFrames", isDirectory: true)
        do {
            try? FileManager.default.removeItem(at: outputDirectory)
            try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
            var copied = 0
            for (index, source) in urls.enumerated() {
                let scoped = source.startAccessingSecurityScopedResource()
                defer { if scoped { source.stopAccessingSecurityScopedResource() } }
                let ext = source.pathExtension.isEmpty ? "png" : source.pathExtension.lowercased()
                let destination = outputDirectory
                    .appendingPathComponent(String(format: "photo_%04d.%@", index, ext))
                try FileManager.default.copyItem(at: source, to: destination)
                copied += 1
            }
            model.pendingVideoURL = nil
            model.inputFolderURL = outputDirectory
            model.extractedCount = copied
            model.statusMessage = "\(copied) images importées"
        } catch {
            model.statusMessage = "Erreur : \(error.localizedDescription)"
        }
    }

    private func extractKeyframes(from url: URL) {
        model.isProcessing = true
        let options = KeyframeExtractor.Options(
            targetFrameCount: model.maxFrameCount,
            framesPerSecond: model.automaticFrameRate ? nil : model.framesPerSecond
        )
        Task { @MainActor in
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let outputDirectory = FileManager.default.temporaryDirectory
                    .appendingPathComponent("PhototoplanFrames", isDirectory: true)
                try? FileManager.default.removeItem(at: outputDirectory)
                let urls = try await KeyframeExtractor.extract(
                    from: url,
                    outputDirectory: outputDirectory,
                    options: options
                )
                model.inputFolderURL = outputDirectory
                model.extractedCount = urls.count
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
    @State private var showFolderPicker = false
    @State private var runTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            StepHeader(step: .photogrammetry, model: model)
            Text(
                "RealityKit Object Capture reconstruit un modèle 3D texturé à partir des images. "
                    + "Cette étape prend plusieurs minutes et consomme beaucoup de mémoire."
            )
            .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Button("Choisir un dossier d'images…") { showFolderPicker = true }
                        .disabled(model.isProcessing)
                    if let folder = model.inputFolderURL {
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([folder])
                        } label: {
                            Label(folder.lastPathComponent, systemImage: "folder")
                        }
                        .buttonStyle(.plain)
                        .help("Ouvrir dans le Finder")
                    }
                }

                HStack {
                    Picker("Qualité", selection: $model.captureQuality) {
                    ForEach(AppModel.CaptureQuality.allCases) { quality in
                        Text(quality.title).tag(quality)
                    }
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 360)
                    if model.captureQuality == .full
                        && ProcessInfo.processInfo.physicalMemory < 14 * 1024 * 1024 * 1024 {
                        Label("Qualité Complète : 16 Go de RAM recommandés, risque d'échec sur cette machine", systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    Button("Lancer la photogrammétrie") { start() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(model.inputFolderURL == nil || model.isProcessing)
                }
            }
            .cardBackground()

            if model.isProcessing {
                ProgressView(value: model.photogrammetryProgress)
                Text("Reconstruction en cours…").foregroundStyle(.secondary)
            }

            if let modelURL = model.modelURL {
                MeshPreviewView(modelURL: modelURL)
                    .frame(maxHeight: .infinity)
            }

            StatusFooterView(model: model)
        }
        .padding(24)
        .tint(.purple)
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
        model.photogrammetryProgress = 0
        runTask = Task { @MainActor in
            let scoped = input.startAccessingSecurityScopedResource()
            defer { if scoped { input.stopAccessingSecurityScopedResource() } }
            let service = ObjectCaptureService()
            let outputDirectory = FileManager.default.temporaryDirectory
                .appendingPathComponent("PhototoplanOutput", isDirectory: true)
            let configuration = ObjectCaptureConfiguration(
                quality: model.captureQuality.objectCaptureQuality
            )
            let stream = await service.run(
                input: input,
                outputDirectory: outputDirectory,
                configuration: configuration
            )
            for await event in stream {
                switch event.kind {
                case .progress(let fraction):
                    model.photogrammetryProgress = fraction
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
            StepHeader(step: .mesh, model: model)
            VStack(alignment: .leading, spacing: 12) {
                if let mesh = model.mesh {
                    Text("Triangles : \(mesh.triangleCount) · Sommets : \(mesh.vertexCount)")
                        .font(.callout)
                        .monospacedDigit()
                    Text(
                        "Le nettoyage supprime les composantes parasites, débruite la surface "
                            + "et bouche les trous manquants."
                    )
                    .foregroundStyle(.secondary)
                } else if let modelURL = model.modelURL {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Le maillage n'a pas pu être chargé depuis le modèle reconstruit.")
                            .foregroundStyle(.secondary)
                        Button("Réessayer le chargement du maillage") {
                            model.loadMesh(from: modelURL)
                        }
                    }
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
            }
            .cardBackground()
            if let lineSet = model.lineSet {
                Label(
                    "Sections : \(lineSet.stations.count) · Lignes d'eau : \(lineSet.waterlines.count) "
                        + "· Longitudinales : \(lineSet.buttocks.count)",
                    systemImage: "checkmark.circle"
                )
                .foregroundStyle(.green)
            }
            if let mesh = model.mesh {
                TriangleMeshPreviewView(mesh: mesh)
                    .frame(maxHeight: .infinity)
            } else {
                Spacer()
            }
            StatusFooterView(model: model)
        }
        .padding(24)
        .tint(.orange)
    }
}

struct PlansStepView: View {
    let model: AppModel
    @State private var selectedKind: HullSection.Kind = .station
    @State private var zoom: CGFloat = 1
    @State private var panOffset: CGSize = .zero
    @GestureState private var pinchScale: CGFloat = 1
    @GestureState private var dragDelta: CGSize = .zero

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
            StepHeader(step: .plans, model: model)
            HStack {
                Picker("Famille", selection: $selectedKind) {
                    ForEach(HullSection.Kind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 420)
            }
            .cardBackground()
            if sections.isEmpty {
                Text("Aucune courbe : lancez l'extraction (étape 3).")
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                PlanCanvasView(sections: sections)
                    .scaleEffect(zoom * pinchScale)
                    .offset(
                        x: panOffset.width + dragDelta.width,
                        y: panOffset.height + dragDelta.height
                    )
                    .gesture(
                        MagnifyGesture()
                            .updating($pinchScale) { value, state, _ in state = value.magnification }
                            .onEnded { value in
                                zoom = min(8, max(0.5, zoom * value.magnification))
                            }
                    )
                    .simultaneousGesture(
                        DragGesture()
                            .updating($dragDelta) { value, state, _ in state = value.translation }
                            .onEnded { value in
                                panOffset = CGSize(
                                    width: panOffset.width + value.translation.width,
                                    height: panOffset.height + value.translation.height
                                )
                            }
                    )
                    .frame(maxHeight: .infinity)
                HStack {
                    legend
                    Spacer()
                    Button { zoom = min(8, zoom * 1.25) } label: {
                        Image(systemName: "plus.magnifyingglass")
                    }
                    Button { zoom = max(0.5, zoom / 1.25) } label: {
                        Image(systemName: "minus.magnifyingglass")
                    }
                    Button("Réinitialiser la vue") {
                        zoom = 1
                        panOffset = .zero
                    }
                }
            }
            StatusFooterView(model: model)
        }
        .padding(24)
        .tint(.indigo)
    }

    private var legend: some View {
        HStack(spacing: 16) {
            ForEach(HullSection.Kind.allCases) { kind in
                HStack(spacing: 4) {
                    Circle()
                        .fill(PlanCanvasView.color(for: kind))
                        .frame(width: 8, height: 8)
                    Text(kind.title).font(.caption)
                }
            }
        }
    }
}

struct FairingStepView: View {
    @Bindable var model: AppModel
    @State private var lambda: Double = 0.5
    @State private var passes: Double = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            StepHeader(step: .fairing, model: model)
            Text(
                "Le lissage multi-sections aligne le paramétrage de toutes les sections puis "
                    + "lisse les coefficients le long de la coque : le plan devient « fair »."
            )
            .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(String(format: "Force : %.2f", lambda))
                        .frame(width: 110, alignment: .leading)
                        .monospacedDigit()
                    Slider(value: $lambda, in: 0...1)
                }
                HStack {
                    Text("Passes : \(Int(passes))")
                        .frame(width: 110, alignment: .leading)
                        .monospacedDigit()
                    Slider(value: $passes, in: 1...10)
                }
                Button("Appliquer le lissage") {
                    model.applyFairing(lambda: lambda, passes: Int(passes))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled((model.lineSet?.stations.isEmpty ?? true) || model.isProcessing)
            }
            .cardBackground()
            if let faired = model.fairedStations, !faired.isEmpty {
                PlanCanvasView(
                    sections: faired,
                    overlaySections: model.lineSet?.stations ?? []
                )
                .frame(maxHeight: .infinity)
                Text("Gris : sections d'origine · Bleu : après lissage")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Spacer()
            }
            StatusFooterView(model: model)
        }
        .padding(24)
        .tint(.pink)
    }
}

struct ExportStepView: View {
    @Bindable var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            StepHeader(step: .exportStep, model: model)
            Text(
                "Le DXF s'ouvre dans toute CAO, Rhino inclus ; le CSV contient le tableau de cotes. "
                    + "Rhino importe aussi directement le maillage OBJ (Fichier > Importer)."
            )
            .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 14) {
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
                    Button("Exporter le maillage (OBJ)…") {
                        if let url = SavePanelHelper.run(nameExtension: "obj") {
                            try? model.exportOBJ(to: url)
                        }
                    }
                    .disabled(model.mesh == nil)
                }
                Divider()
                HStack {
                    Button("Enregistrer le projet…") {
                        if let url = OpenPanelHelper.directory() {
                            model.saveProject(to: url)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(model.inputFolderURL == nil && model.mesh == nil)
                    Text("Images, modèle USDZ, maillage OBJ, plans DXF, cotes CSV et métadonnées dans un dossier.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .cardBackground()
            if let last = model.lastExportURL {
                HStack {
                    Label("Dernier export : \(last.lastPathComponent)", systemImage: "tray.full")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Ouvrir dans le Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([last])
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }
            Spacer()
            StatusFooterView(model: model)
        }
        .padding(24)
        .tint(.mint)
    }
}

enum SavePanelHelper {
    static func run(nameExtension: String) -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: nameExtension) ?? .data]
        panel.nameFieldStringValue = "phototoplan"
        return panel.runModal() == .OK ? panel.url : nil
    }
}

enum OpenPanelHelper {
    static func directory() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Enregistrer le projet"
        return panel.runModal() == .OK ? panel.url : nil
    }
}
