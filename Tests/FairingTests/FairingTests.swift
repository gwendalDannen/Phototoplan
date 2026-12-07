import XCTest
@testable import Fairing
import HullGeometry

final class FairingTests: XCTestCase {
    private func makeSection(position: Double, width: Double) -> HullSection {
        let points: [SIMD2<Double>] = [
            SIMD2(0, 0), SIMD2(width, 0), SIMD2(width, 1), SIMD2(0, 1)
        ]
        return HullSection(kind: .station, position: position, points: points, isClosed: true)
    }

    func testDouglasPeuckerKeepsCollinearEndpoints() {
        var points: [SIMD2<Double>] = []
        for i in 0..<11 {
            points.append(SIMD2(Double(i), Double(i)))
        }
        let simplified = Simplify.douglasPeucker(points, tolerance: 0.01)
        XCTAssertEqual(simplified.count, 2)
        XCTAssertEqual(simplified.first, SIMD2(0, 0))
        XCTAssertEqual(simplified.last, SIMD2(10, 10))
    }

    func testDouglasPeuckerKeepsCorner() {
        let points: [SIMD2<Double>] = [
            SIMD2(0, 0), SIMD2(1, 0.5), SIMD2(2, 1), SIMD2(2.2, 1.2), SIMD2(3, 1.4), SIMD2(3.2, 1.4), SIMD2(4, 1.4)
        ]
        let simplified = Simplify.douglasPeucker(points, tolerance: 0.5)
        XCTAssertLessThan(simplified.count, points.count)
        XCTAssertGreaterThanOrEqual(simplified.count, 2)
    }

    func testResampleExactCount() {
        let square: [SIMD2<Double>] = [
            SIMD2(0, 0), SIMD2(1, 0), SIMD2(1, 1), SIMD2(0, 1)
        ]
        let resampled = PolylineMath.resample(square, count: 32, closed: true)
        XCTAssertEqual(resampled.count, 32)
    }

    func testLaplacianSmoothReducesNoise() {
        var points: [SIMD2<Double>] = []
        for i in 0..<20 {
            let noise = i % 2 == 0 ? 0.1 : -0.1
            points.append(SIMD2(Double(i), noise))
        }
        let smoothed = PolylineMath.laplacianSmooth(points, iterations: 5, lambda: 0.5, closed: false)
        let variance = { (values: [SIMD2<Double>]) -> Double in
            values.map { $0.y * $0.y }.reduce(0, +) / Double(values.count)
        }
        XCTAssertLessThan(variance(smoothed), variance(points))
        // le lissage de Laplace (ouvert) préserve les extrémités
        XCTAssertEqual(smoothed.first?.y ?? 99, 0.1, accuracy: 1e-12)
        XCTAssertEqual(smoothed.last?.y ?? 99, -0.1, accuracy: 1e-12)
    }

    func testFairStationsPreservesSectionsAndSampleCount() {
        let sections = (0..<5).map { makeSection(position: Double($0), width: 2 + Double($0) * 0.1) }
        let faired = StationFairing.fair(sections, sampleCount: 16, passes: 2, lambda: 0.5)
        XCTAssertEqual(faired.count, 5)
        for section in faired {
            XCTAssertEqual(section.points.count, 16)
        }
        XCTAssertEqual(faired.map { $0.position }, sections.map { $0.position })
    }

    func testRotateToDominantStart() {
        let square: [SIMD2<Double>] = [
            SIMD2(0, 0), SIMD2(2, 0), SIMD2(2, 2), SIMD2(0, 2)
        ]
        let rotated = PolylineMath.rotateToDominantStart(square)
        XCTAssertEqual(rotated.count, 4)
        XCTAssertEqual(Set(rotated), Set(square))
        XCTAssertEqual(rotated.first, SIMD2(0, 0))
    }
}
