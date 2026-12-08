import Foundation
import AVFoundation
import CoreImage
import ImageIO
import UniformTypeIdentifiers

public enum KeyframeError: LocalizedError {
    case noVideoTrack
    case exportFailed

    public var errorDescription: String? {
        switch self {
        case .noVideoTrack: return "Aucune piste vidéo trouvée dans le fichier."
        case .exportFailed: return "Échec de l'écriture de l'image clé."
        }
    }
}

/// Extrait des images clés nettes et variées d'une vidéo, prêtes pour la photogrammétrie.
public enum KeyframeExtractor {
    public struct Options: Sendable {
        public var targetFrameCount: Int
        public var framesPerSecond: Double?
        public var candidateMultiplier: Int
        public var sharpnessThreshold: Double
        public var similarityThreshold: Double

        public init(
            targetFrameCount: Int = 240,
            framesPerSecond: Double? = nil,
            candidateMultiplier: Int = 3,
            sharpnessThreshold: Double = 25,
            similarityThreshold: Double = 8
        ) {
            self.targetFrameCount = targetFrameCount
            self.framesPerSecond = framesPerSecond
            self.candidateMultiplier = candidateMultiplier
            self.sharpnessThreshold = sharpnessThreshold
            self.similarityThreshold = similarityThreshold
        }
    }

    public static func extract(
        from videoURL: URL,
        outputDirectory: URL,
        options: Options = .init()
    ) async throws -> [URL] {
        let asset = AVURLAsset(url: videoURL)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        guard !tracks.isEmpty else { throw KeyframeError.noVideoTrack }

        let duration = try await asset.load(.duration)
        let totalSeconds = CMTimeGetSeconds(duration)
        guard totalSeconds.isFinite, totalSeconds > 0 else { throw KeyframeError.noVideoTrack }

        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

        let sampleTimes: [Double]
        if let fps = options.framesPerSecond, fps > 0 {
            let interval = 1.0 / fps
            let cap = max(options.targetFrameCount * options.candidateMultiplier, 6000)
            let count = max(1, min(Int((totalSeconds / interval).rounded(.down)) + 1, cap))
            sampleTimes = (0..<count).map { Double($0) * interval }
        } else {
            let candidateCount = options.targetFrameCount * options.candidateMultiplier
            sampleTimes = (0..<candidateCount).map { totalSeconds * Double($0) / Double(candidateCount) }
        }

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1920, height: 1920)

        var accepted: [URL] = []
        var previousSignature: [Double]?
        let similarityThreshold = options.framesPerSecond == nil ? options.similarityThreshold : 0

        for seconds in sampleTimes {
            if Task.isCancelled { break }
            let time = CMTime(seconds: seconds, preferredTimescale: 600)
            guard let (image, _) = try? await generator.image(at: time) else { continue }

            let signature = grayscaleSignature(image)
            let sharpness = laplacianVariance(signature)
            guard sharpness >= options.sharpnessThreshold else { continue }
            if let previous = previousSignature,
               meanAbsoluteDifference(signature, previous) < similarityThreshold {
                continue
            }

            let url = outputDirectory.appendingPathComponent(String(format: "frame_%04d.jpg", accepted.count))
            try writeJPEG(image, to: url)
            accepted.append(url)
            previousSignature = signature

            if accepted.count >= options.targetFrameCount { break }
        }
        return accepted
    }

    private static func grayscaleSignature(_ image: CGImage) -> [Double] {
        let width = 64
        let height = 36
        var pixels = [UInt8](repeating: 0, count: width * height)
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return [] }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return pixels.map { Double($0) }
    }

    private static func laplacianVariance(_ pixels: [Double]) -> Double {
        let width = 64
        let height = 36
        var values: [Double] = []
        values.reserveCapacity((width - 2) * (height - 2))
        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) {
                let i = y * width + x
                let laplacian = 4 * pixels[i] - pixels[i - 1] - pixels[i + 1] - pixels[i - width] - pixels[i + width]
                values.append(laplacian)
            }
        }
        guard !values.isEmpty else { return 0 }
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)
        return variance
    }

    private static func meanAbsoluteDifference(_ a: [Double], _ b: [Double]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return Double.greatestFiniteMagnitude }
        let sum = zip(a, b).reduce(0.0) { $0 + abs($1.0 - $1.1) }
        return sum / Double(a.count)
    }

    private static func writeJPEG(_ image: CGImage, to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL,
            UTType.jpeg.identifier as CFString,
            1,
            nil
        ) else { throw KeyframeError.exportFailed }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw KeyframeError.exportFailed }
    }
}
