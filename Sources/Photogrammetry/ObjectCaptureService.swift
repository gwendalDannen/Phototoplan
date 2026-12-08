import Foundation
import RealityKit

public struct ObjectCaptureConfiguration: Sendable {
    public enum Quality: String, Sendable {
        case preview
        case reduced
        case medium
        case full
    }

    public var quality: Quality
    public var outputFilename: String

    public init(quality: Quality = .full, outputFilename: String = "hull-model.usdz") {
        self.quality = quality
        self.outputFilename = outputFilename
    }
}

public struct ObjectCaptureEvent: Sendable {
    public enum Kind: Sendable {
        case progress(Double)
        case completedModel(URL)
        case failed(String)
        case finished
    }

    public let kind: Kind
    public let message: String

    public init(kind: Kind, message: String = "") {
        self.kind = kind
        self.message = message
    }
}

/// Encapsule RealityKit Object Capture (PhotogrammetrySession).
/// `input` peut être un dossier d'images ou un fichier vidéo.
public actor ObjectCaptureService {
    private let defaultConfiguration: ObjectCaptureConfiguration

    public init(configuration: ObjectCaptureConfiguration = .init()) {
        self.defaultConfiguration = configuration
    }

    public func run(
        input: URL,
        outputDirectory: URL,
        configuration: ObjectCaptureConfiguration = .init()
    ) -> AsyncStream<ObjectCaptureEvent> {
        AsyncStream { continuation in
            let task = Task {
                do {
                    try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

                    guard PhotogrammetrySession.isSupported else {
                        continuation.yield(
                            ObjectCaptureEvent(
                                kind: .failed(
                                    "Object Capture n'est pas disponible sur ce Mac : "
                                        + "puce Apple Silicon requise (ou GPU AMD 4 Go + 16 Go de RAM)."
                                ),
                                message: "Machine non prise en charge"
                            )
                        )
                        continuation.finish()
                        return
                    }

                    let imageExtensions = ["jpg", "jpeg", "png", "heic", "heif", "tiff"]
                    let imageCount = (try? FileManager.default.contentsOfDirectory(
                        at: input,
                        includingPropertiesForKeys: nil
                    ))?.filter { imageExtensions.contains($0.pathExtension.lowercased()) }.count ?? 0
                    guard imageCount > 0 else {
                        continuation.yield(
                            ObjectCaptureEvent(
                                kind: .failed(
                                    "Le dossier sélectionné ne contient aucune image exploitable "
                                        + "(JPG, PNG, HEIC, TIFF)."
                                )
                            )
                        )
                        continuation.finish()
                        return
                    }

                    let sessionConfiguration = PhotogrammetrySession.Configuration()
                    let detail: PhotogrammetrySession.Request.Detail
                    switch configuration.quality {
                    case .preview: detail = .preview
                    case .reduced: detail = .reduced
                    case .medium: detail = .medium
                    case .full: detail = .full
                    }

                    let session = try PhotogrammetrySession(input: input, configuration: sessionConfiguration)
                    let destination = outputDirectory.appendingPathComponent(configuration.outputFilename)
                    try? FileManager.default.removeItem(at: destination)
                    try session.process(requests: [
                        .modelFile(url: destination, detail: detail, geometry: nil)
                    ])

                    for try await output in session.outputs {
                        switch output {
                        case .requestComplete(_, let result):
                            if case .modelFile = result {
                                continuation.yield(
                                    ObjectCaptureEvent(kind: .completedModel(destination), message: "Modèle reconstruit")
                                )
                            }
                        case .requestProgress(_, let fraction):
                            continuation.yield(
                                ObjectCaptureEvent(kind: .progress(Double(fraction)))
                            )
                        case .requestError(_, let error):
                            continuation.yield(
                                ObjectCaptureEvent(
                                    kind: .failed(
                                        "Session : \(error). Cette erreur survient souvent "
                                            + "par manque de mémoire (essayez une qualité Brouillon ou Réduite) "
                                            + "ou avec trop peu d'images exploitables (\(imageCount) images fournies)."
                                    )
                                )
                            )
                        case .processingComplete:
                            continuation.yield(ObjectCaptureEvent(kind: .finished, message: "Traitement terminé"))
                            continuation.finish()
                        default:
                            break
                        }
                    }
                } catch {
                    continuation.yield(ObjectCaptureEvent(kind: .failed("Initialisation : \(error)")))
                    continuation.finish()
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }
}
