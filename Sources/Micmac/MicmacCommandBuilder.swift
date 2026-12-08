import Foundation

public enum MicmacError: LocalizedError {
    case emptyPipeline
    case emptyCommand(String)
    case commandFailed(String, Int32)
    case noPointCloudProduced

    public var errorDescription: String? {
        switch self {
        case .emptyPipeline:
            return "Le pipeline MicMac est vide."
        case .emptyCommand(let line):
            return "Commande MicMac vide : \"\(line)\"."
        case .commandFailed(let command, let status):
            return "MicMac a échoué (code \(status)) : \(command)"
        case .noPointCloudProduced:
            return "MicMac n'a produit aucun nuage de points PLY exploitable."
        }
    }
}

public struct MicmacCommand: Sendable {
    public let arguments: [String]
    public let display: String

    public init(arguments: [String], display: String) {
        self.arguments = arguments
        self.display = display
    }

    public var shellString: String {
        arguments
            .map { Self.shellQuoted($0) }
            .joined(separator: " ")
    }

    public static func shellQuoted(_ value: String) -> String {
        let allowed = value.allSatisfy { character in
            character.isLetter || character.isNumber
                || "/._-=:,+".contains(character)
        }
        if allowed { return value }
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "'\\''")
        return "'\(escaped)'"
    }
}

public enum MicmacCommandBuilder {
    public static func build(
        from configuration: MicmacConfiguration,
        workingDirectory: URL
    ) throws -> [MicmacCommand] {
        guard !configuration.commands.isEmpty else {
            throw MicmacError.emptyPipeline
        }
        let workingPath = workingDirectory.path
        return try configuration.commands.map { line in
            let expanded = line.replacingOccurrences(
                of: "{pattern}",
                with: configuration.imagePattern
            )
            let trimmed = expanded.split(
                separator: " ",
                omittingEmptySubsequences: true
            ).map(String.init)
            guard !trimmed.isEmpty else {
                throw MicmacError.emptyCommand(line)
            }
            switch configuration.runnerMode {
            case .localBinary:
                return MicmacCommand(arguments: trimmed, display: expanded)
            case .docker:
                var arguments = [
                    "docker", "run", "--rm",
                    "-v", "\(workingPath):\(workingPath)",
                    "-w", workingPath,
                    configuration.dockerImage,
                    "MMVII"
                ]
                arguments.append(contentsOf: trimmed)
                return MicmacCommand(arguments: arguments, display: "MMVII \(expanded)")
            }
        }
    }
}
