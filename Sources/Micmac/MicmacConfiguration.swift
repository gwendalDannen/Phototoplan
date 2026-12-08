public struct MicmacConfiguration: Sendable {
    public enum RunnerMode: String, CaseIterable, Identifiable, Sendable {
        case localBinary
        case docker

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .localBinary: return "Binaire local"
            case .docker: return "Docker"
            }
        }
    }

    public var runnerMode: RunnerMode
    public var binaryPath: String
    public var dockerImage: String
    public var imagePattern: String
    public var commands: [String]

    public init(
        runnerMode: RunnerMode = .docker,
        binaryPath: String = "MMVII",
        dockerImage: String = "ghcr.io/micmac-v2/mmvii",
        imagePattern: String = ".*",
        commands: [String] = MicmacConfiguration.defaultPipeline
    ) {
        self.runnerMode = runnerMode
        self.binaryPath = binaryPath
        self.dockerImage = dockerImage
        self.imagePattern = imagePattern
        self.commands = commands
    }

    public static let defaultPipeline = [
        "ImageMetadata {pattern}",
        "OriPoseEstimRelAllPairs {pattern}",
        "OriBundleAdj {pattern}"
    ]
}
