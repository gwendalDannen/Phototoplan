import Foundation
import Photogrammetry

public struct MicMacEngine: PhotogrammetryEngine {
    private let configuration: MicmacConfiguration

    public init(configuration: MicmacConfiguration = .init()) {
        self.configuration = configuration
    }

    public func run(input: URL, outputDirectory: URL) -> AsyncStream<EngineEvent> {
        AsyncStream { continuation in
            let task = Task.detached {
                do {
                    try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
                    let commands = try MicmacCommandBuilder.build(
                        from: configuration,
                        workingDirectory: input
                    )
                    for command in commands {
                        let output = try execute(command, in: input)
                        continuation.yield(
                            EngineEvent(kind: .log(output), message: command.display)
                        )
                    }
                    guard let ply = mostRecentPLY(in: input) else {
                        throw MicMacError.noPointCloudProduced
                    }
                    let destination = outputDirectory.appendingPathComponent("mmvii-cloud.ply")
                    try? FileManager.default.removeItem(at: destination)
                    try FileManager.default.copyItem(at: ply, to: destination)
                    continuation.yield(
                        EngineEvent(kind: .completedPointCloud(destination), message: ply.lastPathComponent)
                    )
                } catch {
                    continuation.yield(
                        EngineEvent(kind: .failed(error.localizedDescription))
                    )
                }
                continuation.yield(EngineEvent(kind: .finished))
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private func execute(_ command: MicmacCommand, in directory: URL) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command.shellString]
        process.currentDirectoryURL = directory

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let text = String(data: data, encoding: .utf8) ?? ""
        guard process.terminationStatus == 0 else {
            throw MicmacError.commandFailed(command.display, process.terminationStatus)
        }
        return text
    }

    private func mostRecentPLY(in directory: URL) -> URL? {
        let fileManager = FileManager.default
        guard let enumerator = fileManager.enumerator(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey]
        ) else { return nil }
        var best: (URL, Date)?
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey])
            guard values?.isRegularFile == true, url.pathExtension.lowercased() == "ply" else { continue }
            guard let date = values?.contentModificationDate else { continue }
            if best == nil || date > best!.1 {
                best = (url, date)
            }
        }
        return best?.0
    }
}
