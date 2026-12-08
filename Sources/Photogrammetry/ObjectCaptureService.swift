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
        configuration: ObjectCaptureConfiguration
    ) -> AsyncStream<ObjectCaptureEvent> {
        AsyncStream { continuation in
            let task = Task {
                do {
                    try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

                    var sessionConfiguration = PhotogrammetrySession.Configuration()
                    sessionConfiguration.quality = configuration.quality == .full ? .full : .medium

                    let session = try PhotogrammetrySession(input: input, configuration: sessionConfiguration)
                    try session.requestOutputs([.model])
                    try session.process()

                    for await output in session.outputs {
                        switch output {
                        case .requestComplete(_, let result):
                            switch result {
                            case .success(let value):
                                if case .model(let modelURL) = value {
                                    let destination = outputDirectory
                                        .appendingPathComponent(configuration.outputFilename)
                                    try? FileManager.default.removeItem(at: destination)
                                    try FileManager.default.copyItem(at: modelURL, to: destination)
                                    continuation.yield(
                                        ObjectCaptureEvent(kind: .completedModel(destination), message: "Modèle reconstruit")
                                    )
                                }
                            case .failure(let error):
                                continuation.yield(
                                    ObjectCaptureEvent(kind: .failed(error.localizedDescription))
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

public extension ObjectCaptureService {
    nonisolated func run(
        input: URL,
        outputDirectory: URL
    ) -> AsyncStream<EngineEvent> {
        AsyncStream { continuation in
            let task = Task {
                let stream = await run(
                    input: input,
                    outputDirectory: outputDirectory,
                    configuration: defaultConfiguration
                )
                for await event in stream {
                    continuation.yield(EngineEvent(from: event))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }
}

private extension EngineEvent {
    init(from event: ObjectCaptureEvent) {
        switch event.kind {
        case .progress(let fraction):
            self.init(kind: .progress(fraction), message: event.message)
        case .completedModel(let url):
            self.init(kind: .completedModel(url), message: event.message)
        case .failed(let message):
            self.init(kind: .failed(message), message: message)
        case .finished:
            self.init(kind: .finished, message: event.message)
        }
    }
}

extension ObjectCaptureService: PhotogrammetryEngine {}
