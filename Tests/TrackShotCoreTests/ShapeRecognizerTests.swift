import XCTest
@testable import TrackShotCore

final class ShapeRecognizerTests: XCTestCase {
    private func interpolate(_ vertices: [TrackpadPoint], stepsPerSegment: Int = 8) -> [TrackpadPoint] {
        var pts: [TrackpadPoint] = []
        for i in 0..<(vertices.count - 1) {
            let a = vertices[i]
            let b = vertices[i + 1]
            for s in 0..<stepsPerSegment {
                let t = Double(s) / Double(stepsPerSegment)
                pts.append(TrackpadPoint(x: a.x + t * (b.x - a.x), y: a.y + t * (b.y - a.y)))
            }
        }
        pts.append(vertices.last!)
        return pts
    }

    func testSupportedLettersExcludeDifficultMultiStrokeLetters() {
        let supported = Set(LetterShortcutMapping.supportedLetters)
        XCTAssertEqual(supported.count, 16)
        XCTAssertTrue(supported.contains("B"))
        XCTAssertTrue(supported.contains("C"))
        XCTAssertTrue(supported.contains("D"))
        XCTAssertTrue(supported.contains("S"))
        XCTAssertFalse(supported.contains("A"))
        XCTAssertFalse(supported.contains("E"))
        XCTAssertFalse(supported.contains("F"))
        XCTAssertFalse(supported.contains("X"))
    }

    func testLetterRequiresUserStrokeBeforeBecomingActiveAndMatchesUserStroke() {
        let rec = ShapeGestureRecognizer()
        var mS = LetterShortcutMapping(letter: "S", action: .fullScreenScreenshot)
        XCTAssertFalse(mS.isMapped, "Letter must not be active before user records a stroke")

        let userS = interpolate([
            TrackpadPoint(x: 0.72, y: 0.20),
            TrackpadPoint(x: 0.32, y: 0.22),
            TrackpadPoint(x: 0.30, y: 0.46),
            TrackpadPoint(x: 0.72, y: 0.56),
            TrackpadPoint(x: 0.70, y: 0.80),
            TrackpadPoint(x: 0.26, y: 0.82)
        ], stepsPerSegment: 6)

        mS.customTemplates = [ShapeGestureRecognizer.normalizeStroke(userS)]
        XCTAssertTrue(mS.isMapped)

        let userC = interpolate([
            TrackpadPoint(x: 0.75, y: 0.24),
            TrackpadPoint(x: 0.45, y: 0.16),
            TrackpadPoint(x: 0.24, y: 0.50),
            TrackpadPoint(x: 0.45, y: 0.84),
            TrackpadPoint(x: 0.75, y: 0.76)
        ], stepsPerSegment: 6)
        let mC = LetterShortcutMapping(
            letter: "C",
            action: .openApp,
            parameter: "Calculator",
            customTemplates: [ShapeGestureRecognizer.normalizeStroke(userC)]
        )

        rec.activeMappings = [mS, mC]

        // Slightly shifted/sloppy S drawn by user still matches S accurately
        let sloppyS = interpolate([
            TrackpadPoint(x: 0.70, y: 0.24),
            TrackpadPoint(x: 0.35, y: 0.22),
            TrackpadPoint(x: 0.33, y: 0.48),
            TrackpadPoint(x: 0.68, y: 0.58),
            TrackpadPoint(x: 0.65, y: 0.78),
            TrackpadPoint(x: 0.29, y: 0.80)
        ], stepsPerSegment: 6)
        XCTAssertEqual(rec.classify(stroke: sloppyS).letter, "S")
        XCTAssertEqual(rec.classify(stroke: userC).letter, "C")
    }

    func testRejectsHorizontalSpaceSwipe() {
        let rec = ShapeGestureRecognizer()
        let swipe = interpolate([
            TrackpadPoint(x: 0.15, y: 0.50),
            TrackpadPoint(x: 0.85, y: 0.51)
        ], stepsPerSegment: 16)
        XCTAssertNil(rec.classify(stroke: swipe).letter)
    }
}
