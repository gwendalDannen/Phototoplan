import SwiftUI
import AppKit
import RealityKit
import UniformTypeIdentifiers
import HullGeometry
import Capture
import Photogrammetry
import Micmac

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
    @State private var logLines: [String] = []
    @State private var showFolderPicker = false
    @State private var runTask: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Photogrammétrie").font(.title2).bold()
            Picker("Moteur", selection: $model.engineOption) {
                ForEach(AppModel.EngineOption.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 360)

            switch model.engineOption {
            case .realityKit:
                realityKitControls
            case .micmac:
                MicmacSettingsView(model: model)
            }

            if model.isProcessing {
                if model.engineOption == .realityKit {
                    ProgressView(value: progress)
                } else {
                    ProgressView()
                }
                Text("Reconstruction en cours…").foregroundStyle(.secondary)
            }

            if let modelURL = model.modelURL {
                MeshPreviewView(modelURL: modelURL)
                    .frame(maxHeight: .infinity)
            } else if !logLines.isEmpty {
                logConsole
                    .frame(maxHeight: .infinity)
            } else {
                Spacer()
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

    @ViewBuilder
    private var realityKitControls: some View {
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
        HStack {
            Picker("Qualité", selection: $model.captureQuality) {
                ForEach(AppModel.CaptureQuality.allCases) { quality in
                    Text(quality.title).tag(quality)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 280)
            Button("Lancer la photogrammétrie") { start() }
                .buttonStyle(.borderedProminent)
                .disabled(model.inputFolderURL == nil || model.isProcessing)
        }
    }

    private var logConsole: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(logLines.indices, id: \.self) { index in
                    Text(logLines[index])
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func start() {
        guard let input = model.inputFolderURL else { return }
        model.isProcessing = true
        progress = 0
        runTask = Task { @MainActor in
            let outputDirectory = Self.outputDirectory()
            let scoped = input.startAccessingSecurityScopedResource()
            defer { if scoped { input.stopAccessingSecurityScopedResource() } }
            let engine = model.makeEngine()
            for await event in engine.run(input: input, outputDirectory: outputDirectory) {
                switch event.kind {
                case .progress(let fraction):
                    progress = fraction
                case .log(let line):
                    appendLog(line)
                case .completedModel(let url):
                    model.modelURL = url
                    model.loadMesh(from: url)
                case .completedPointCloud(let url):
                    model.importPointCloud(from: url)
                case .failed(let message):
                    model.statusMessage = "Échec : \(message)"
                    appendLog("ERREUR : \(message)")
                case .finished:
                    break
                }
            }
            model.isProcessing = false
        }
    }

    private func appendLog(_ line: String) {
        logLines.append(line)
        if logLines.count > 40 {
            logLines.removeFirst(logLines.count - 40)
        }
    }

    private static func outputDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("PhototoplanOutput", isDirectory: true)
    }
}

struct MicmacSettingsView: View {
    @Bindable var model: AppModel
    @State private var showFolderPicker = false
    @State private var logLines: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(
                "MicMac v2 (MMVII) s'exécute en ligne de commande et produit un nuage de points PLY, "
                    + "ensuite maillé automatiquement en 2.5D approchée par Phototoplan."
            )
            .foregroundStyle(.secondary)
            HStack {
                Button("Choisir un dossier d'images…") { showFolderPicker = true }
                    .disabled(model.isProcessing)
                if let folder = model.inputFolderURL {
                    Label(folder.lastPathComponent, systemImage: "folder")
                }
            }
            Picker("Exécution", selection: $model.micmacRunnerMode) {
                ForEach(MicmacConfiguration.RunnerMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 320)
            switch model.micmacRunnerMode {
            case .localBinary:
                LabeledContent("Binaire MMVII") {
                    TextField("MMVII", text: $model.micmacBinaryPath)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 280)
                }
            case .docker:
                LabeledContent("Image Docker") {
                    TextField("ghcr.io/micmac-v2/mmvii", text: $model.micmacDockerImage)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 280)
                }
            }
            LabeledContent("Motif d'images") {
                TextField(".*", text: $model.micmacPattern)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 280)
            }
            LabeledContent("Pipeline") {
                TextEditor(text: $model.micmacCommandsText)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(width: 420, height: 84)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.secondary.opacity(0.3))
                    )
            }
            Button("Lancer MicMac") { start() }
                .buttonStyle(.borderedProminent)
                .disabled(model.inputFolderURL == nil || model.isProcessing)
            if !logLines.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(logLines.indices, id: \.self) { index in
                            Text(logLines[index])
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .frame(maxHeight: 140)
            }
            Text(
                "MMVII doit être installé (binaire local ou Docker). La chaîne recommandée est "
                    + "ImageMetadata → OriPoseEstimRelAllPairs → OriBundleAdj ; le maillage dense reste "
                    + "en chantier chez l'IGN, d'où la maille 2.5D approchée."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .fileImporter(isPresented: $showFolderPicker, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result {
                model.inputFolderURL = url
            }
        }
    }

    private func start() {
        guard let input = model.inputFolderURL else { return }
        model.isProcessing = true
        Task { @MainActor in
            let scoped = input.startAccessingSecurityScopedResource()
            defer { if scoped { input.stopAccessingSecurityScopedResource() } }
            let outputDirectory = FileManager.default.temporaryDirectory
                .appendingPathComponent("PhototoplanOutput", isDirectory: true)
            let engine = model.makeEngine()
            for await event in engine.run(input: input, outputDirectory: outputDirectory) {
                switch event.kind {
                case .log(let line):
                    appendLog(line)
                case .completedPointCloud(let url):
                    model.importPointCloud(from: url)
                case .failed(let message):
                    appendLog("ERREUR : \(message)")
                    model.statusMessage = "Échec : \(message)"
                default:
                    break
                }
            }
            model.isProcessing = false
        }
    }

    private func appendLog(_ line: String) {
        logLines.append(line)
        if logLines.count > 40 {
            logLines.removeFirst(logLines.count - 40)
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
            if let mesh = model.mesh {
                TriangleMeshPreviewView(mesh: mesh)
                    .frame(maxHeight: .infinity)
            } else {
                Spacer()
            }
            StatusFooterView(model: model)
        }
        .padding()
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
        .padding()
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
                Button("Exporter le maillage (OBJ)…") {
                    if let url = SavePanelHelper.run(nameExtension: "obj") {
                        try? model.exportOBJ(to: url)
                    }
                }
                .disabled(model.mesh == nil)
            }
            if let last = model.lastExportURL {
                Label("Dernier export : \(last.lastPathComponent)", systemImage: "tray.full")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
