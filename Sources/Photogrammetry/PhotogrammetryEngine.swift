import Foundation

public struct EngineEvent: Sendable {
    public enum Kind: Sendable {
        case progress(Double)
        case log(String)
        case completedModel(URL)
        case completedPointCloud(URL)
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

public protocol PhotogrammetryEngine: Sendable {
    func run(input: URL, outputDirectory: URL) -> AsyncStream<EngineEvent>
}
