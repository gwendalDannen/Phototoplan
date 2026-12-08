import Foundation
import RealityKit

public struct ObjectCaptureConfiguration: Sendable {
    public enum Quality: String, Sendable {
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

                    let sessionConfiguration = PhotogrammetrySession.Configuration()
                    let detail: PhotogrammetrySession.Request.Detail =
                        configuration.quality == .full ? .full : .medium

                    let session = try PhotogrammetrySession(input: input, configuration: sessionConfiguration)
                    let destination = outputDirectory.appendingPathComponent(configuration.outputFilename)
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
                        case .requestError(_, let error):
                            continuation.yield(
                                ObjectCaptureEvent(kind: .failed(error.localizedDescription))
                            )
                        case .processingComplete:
                            continuation.yield(ObjectCaptureEvent(kind: .finished, message: "Traitement terminé"))
                            continuation.finish()
                        default:
                            break
                        }
                    }
                } catch {
                    continuation.yield(ObjectCaptureEvent(kind: .failed(error.localizedDescription)))
                    continuation.finish()
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }
}
