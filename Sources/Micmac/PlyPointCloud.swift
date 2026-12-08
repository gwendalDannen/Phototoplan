import Foundation
import HullGeometry

public struct PointCloud: Sendable {
    public var positions: [SIMD3<Float>]

    public init(positions: [SIMD3<Float>]) {
        self.positions = positions
    }
}

public enum PlyImportError: LocalizedError {
    case unreadable(String)
    case unsupportedFormat(String)
    case missingEndHeader
    case missingVertexElement

    public var errorDescription: String? {
        switch self {
        case .unreadable(let path):
            return "Impossible de lire le fichier PLY : \(path)"
        case .unsupportedFormat(let format):
            return "Format PLY non pris en charge : \(format)"
        case .missingEndHeader:
            return "En-tête PLY incomplet (end_header introuvable)."
        case .missingVertexElement:
            return "Élément vertex introuvable dans l'en-tête PLY."
        }
    }
}

public enum PlyImporter {
    private enum PropertyType {
        case float, double
        case char, uchar, short, ushort, int, uint

        var byteSize: Int {
            switch self {
            case .float, .int, .uint: return 4
            case .double: return 8
            case .char, .uchar: return 1
            case .short, .ushort: return 2
            }
        }
    }

    public static func load(from url: URL) throws -> PointCloud {
        let data = try Data(contentsOf: url)
        guard let headerRange = data.range(of: Data("end_header".utf8)) else {
            throw PlyImportError.missingEndHeader
        }

        let headerData = data[data.startIndex..<headerRange.lowerBound]
        guard let header = String(data: headerData, encoding: .utf8) else {
            throw PlyImportError.unreadable(url.path)
        }
        let lines = header.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

        var format = ""
        var vertexCount = 0
        var properties: [(String, PropertyType)] = []
        for line in lines {
            let tokens = line.split(separator: " ").map(String.init)
            switch tokens.first {
            case "format":
                format = tokens.count > 1 ? tokens[1] : ""
            case "element" where tokens.count >= 3 && tokens[1] == "vertex":
                vertexCount = Int(tokens[2]) ?? 0
            case "property" where tokens.count >= 3:
                if let type = propertyType(named: tokens[1]) {
                    properties.append((tokens[2], type))
                }
            default:
                break
            }
        }

        guard vertexCount > 0,
              let xIndex = properties.firstIndex(where: { $0.0 == "x" }),
              let yIndex = properties.firstIndex(where: { $0.0 == "y" }),
              let zIndex = properties.firstIndex(where: { $0.0 == "z" }) else {
            throw PlyImportError.missingVertexElement
        }

        var bodyStart = data.index(headerRange.lowerBound, offsetBy: "end_header".count)
        while bodyStart < data.endIndex,
              data[bodyStart] == UInt8(ascii: "\r") || data[bodyStart] == UInt8(ascii: "\n") {
            bodyStart = data.index(after: bodyStart)
        }

        switch format {
        case "ascii":
            return PointCloud(positions: parseASCII(
                data: data.subdata(in: bodyStart..<data.endIndex),
                vertexCount: vertexCount
            ))
        case "binary_little_endian":
            return PointCloud(positions: try parseBinary(
                data: data,
                bodyStart: bodyStart,
                vertexCount: vertexCount,
                properties: properties,
                xIndex: xIndex,
                yIndex: yIndex,
                zIndex: zIndex
            ))
        default:
            throw PlyImportError.unsupportedFormat(format)
        }
    }

    private static func propertyType(named name: String) -> PropertyType? {
        switch name {
        case "float", "float32": return .float
        case "double", "float64": return .double
        case "char", "int8": return .char
        case "uchar", "uint8": return .uchar
        case "short", "int16": return .short
        case "ushort", "uint16": return .ushort
        case "int", "int32": return .int
        case "uint", "uint32": return .uint
        default: return nil
        }
    }

    private static func parseASCII(data: Data, vertexCount: Int) -> [SIMD3<Float>] {
        var positions: [SIMD3<Float>] = []
        positions.reserveCapacity(vertexCount)
        guard let text = String(data: data, encoding: .utf8) else { return positions }
        for line in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let tokens = line.split(separator: " ", omittingEmptySubsequences: true)
            guard tokens.count >= 3,
                  let x = Float(tokens[0]),
                  let y = Float(tokens[1]),
                  let z = Float(tokens[2]) else { continue }
            positions.append(SIMD3<Float>(x, y, z))
        }
        return positions
    }

    private static func parseBinary(
        data: Data,
        bodyStart: Int,
        vertexCount: Int,
        properties: [(String, PropertyType)],
        xIndex: Int,
        yIndex: Int,
        zIndex: Int
    ) throws -> [SIMD3<Float>] {
        let sizes = properties.map { $0.1.byteSize }
        let strideSize = sizes.reduce(0, +)
        let xOffset = prefixBytes(sizes: sizes, upTo: xIndex)
        let yOffset = prefixBytes(sizes: sizes, upTo: yIndex)
        let zOffset = prefixBytes(sizes: sizes, upTo: zIndex)
        let xType = properties[xIndex].1
        let yType = properties[yIndex].1
        let zType = properties[zIndex].1

        var positions: [SIMD3<Float>] = []
        positions.reserveCapacity(vertexCount)
        var offset = bodyStart
        for _ in 0..<vertexCount {
            guard offset + strideSize <= data.count else { break }
            let x = try readScalar(data: data, offset: offset + xOffset, type: xType)
            let y = try readScalar(data: data, offset: offset + yOffset, type: yType)
            let z = try readScalar(data: data, offset: offset + zOffset, type: zType)
            positions.append(SIMD3<Float>(x, y, z))
            offset += strideSize
        }
        return positions
    }

    private static func prefixBytes(sizes: [Int], upTo index: Int) -> Int {
        sizes.prefix(index).reduce(0, +)
    }

    private static func readScalar(data: Data, offset: Int, type: PropertyType) throws -> Float {
        func read<T: FixedWidthInteger>(_ type: T.Type, at offset: Int) -> T {
            var value = T.zero
            withUnsafeMutableBytes(of: &value) { buffer in
                _ = data.copyBytes(to: buffer, from: offset..<(offset + MemoryLayout<T>.size))
            }
            return value.littleEndian
        }
        switch type {
        case .float:
            return Float(bitPattern: read(UInt32.self, at: offset))
        case .double:
            return Float(Double(bitPattern: read(UInt64.self, at: offset)))
        case .char:
            return Float(Int8(bitPattern: read(UInt8.self, at: offset)))
        case .uchar:
            return Float(read(UInt8.self, at: offset))
        case .short:
            return Float(Int16(bitPattern: read(UInt16.self, at: offset)))
        case .ushort:
            return Float(read(UInt16.self, at: offset))
        case .int:
            return Float(Int32(bitPattern: read(UInt32.self, at: offset)))
        case .uint:
            return Float(read(UInt32.self, at: offset))
        }
    }
}
