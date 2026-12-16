import Foundation

public struct LetterMatchResult: Sendable {
    public let letter: String?
    public let score: Double
    public let reason: String

    public init(letter: String?, score: Double, reason: String) {
        self.letter = letter
        self.score = score
        self.reason = reason
    }
}

/// Forgiving $1-style unistroke recognizer for the 16 natural single-stroke letters.
/// Matches directly against the user's own recorded strokes for maximum personal accuracy.
public final class ShapeGestureRecognizer: @unchecked Sendable {
    private static let resampleCount = 48

    private let guideTemplates: [String: [TrackpadPoint]]

    public var requiredFingerCount: Int = 3
    public var matchThreshold: Double = 0.56
    public var activeMappings: [LetterShortcutMapping] = LetterShortcutMapping.defaultAlphabet

    /// When non-nil, the next completed stroke is captured as the user's personal template for this letter.
    public var trainingLetter: String?

    private var isRecordingStroke = false
    private var currentStroke: [TrackpadPoint] = []
    private var strokeStartTime: TimeInterval = 0
    private var lastTriggerTime: TimeInterval = -10.0

    public var onStrokeUpdate: (([TrackpadPoint]) -> Void)?
    public var onStrokeClassified: ((LetterMatchResult, [TrackpadPoint]) -> Void)?
    public var onTrainingCaptured: ((String, [TrackpadPoint]) -> Void)?

    public init() {
        self.guideTemplates = Self.buildGuideTemplates()
    }

    public func reset() {
        isRecordingStroke = false
        currentStroke.removeAll()
    }

    public func guideTemplate(for letter: String) -> [TrackpadPoint] {
        guideTemplates[letter.uppercased()] ?? []
    }

    public static func normalizeStroke(_ pts: [TrackpadPoint]) -> [TrackpadPoint] {
        normalize(pts)
    }

    /// Feeds a live Multitouch trackpad frame and either records a training stroke or classifies against mapped letters.
    public func ingest(_ frame: TrackpadFrame) -> LetterMatchResult? {
        let count = frame.activeFingers.count
        // Fast path: 1-finger pointing and 2-finger scrolling exit immediately with zero overhead
        if count != requiredFingerCount && !isRecordingStroke {
            return nil
        }

        if count == requiredFingerCount, let c = frame.centroid {
            if !isRecordingStroke {
                isRecordingStroke = true
                currentStroke = [c]
                strokeStartTime = frame.timestamp
                onStrokeUpdate?(currentStroke)
            } else if let last = currentStroke.last, last.distance(to: c) >= 0.008 {
                currentStroke.append(c)
                if currentStroke.count > 350 {
                    currentStroke.removeFirst()
                }
                onStrokeUpdate?(currentStroke)
            }
            return nil
        }

        if isRecordingStroke {
            isRecordingStroke = false
            let finished = currentStroke
            currentStroke.removeAll()

            let duration = frame.timestamp - strokeStartTime
            guard duration >= 0.10 && duration <= 4.0 else {
                let res = LetterMatchResult(letter: nil, score: 0, reason: "Ignored (duration \(String(format: "%.2fs", duration)))")
                onStrokeClassified?(res, finished)
                return res
            }

            if let trainTarget = trainingLetter {
                let len = Self.pathLength(finished)
                guard finished.count >= 8, len >= 0.18 else {
                    let res = LetterMatchResult(letter: nil, score: 0, reason: "Stroke too small — draw '\(trainTarget)' again")
                    onStrokeClassified?(res, finished)
                    return res
                }
                trainingLetter = nil
                let norm = Self.normalize(finished)
                onTrainingCaptured?(trainTarget, norm)
                let res = LetterMatchResult(letter: trainTarget, score: 1.0, reason: "Recorded your '\(trainTarget)' stroke")
                onStrokeClassified?(res, finished)
                return res
            }

            guard (frame.timestamp - lastTriggerTime) >= 0.65 else {
                return nil
            }

            let result = classify(stroke: finished)
            if result.letter != nil {
                lastTriggerTime = frame.timestamp
            }
            onStrokeClassified?(result, finished)
            return result
        }

        return nil
    }

    /// Classifies a stroke against currently mapped letters (using each letter's user-recorded templates).
    public func classify(stroke: [TrackpadPoint]) -> LetterMatchResult {
        guard stroke.count >= 8 else {
            return LetterMatchResult(letter: nil, score: 0, reason: "Stroke too short")
        }
        let len = Self.pathLength(stroke)
        guard len >= 0.20 else {
            return LetterMatchResult(letter: nil, score: 0, reason: "Stroke too small")
        }

        let (minX, maxX, minY, maxY) = Self.boundingBox(stroke)
        let w = maxX - minX
        let h = maxY - minY
        if h < 0.08 && w > 0.15 {
            return LetterMatchResult(letter: nil, score: 0, reason: "Ignored horizontal swipe")
        }

        let mappedList = activeMappings.filter { $0.isMapped }
        guard !mappedList.isEmpty else {
            return LetterMatchResult(letter: nil, score: 0, reason: "No letters mapped yet — pick a letter and draw it first")
        }

        let candidate = Self.normalize(stroke)
        let angles: [Double] = [-0.42, -0.21, 0.0, 0.21, 0.42]
        let rotatedCandidates = angles.map { Self.rotateAroundCenter(candidate, radians: $0) }

        var bestLetter: String?
        var bestScore: Double = 0.0

        for mapping in mappedList {
            // Match directly against the user's recorded templates for this letter
            let templates = mapping.customTemplates
            for tpl in templates {
                for rot in rotatedCandidates {
                    let d = Self.meanPointDistance(rot, tpl)
                    let score = max(0.0, 1.0 - (d / 0.58))
                    if score > bestScore {
                        bestScore = score
                        bestLetter = mapping.letter
                    }
                }
            }
        }

        if let letter = bestLetter, bestScore >= matchThreshold {
            return LetterMatchResult(
                letter: letter,
                score: bestScore,
                reason: String(format: "Matched %@ (%.0f%%)", letter, bestScore * 100)
            )
        }

        let near = bestLetter ?? "?"
        return LetterMatchResult(
            letter: nil,
            score: bestScore,
            reason: String(format: "No match (closest: %@ %.0f%% < %.0f%%)", near, bestScore * 100, matchThreshold * 100)
        )
    }

    // MARK: - Visual Guide Templates for the 16 Supported Unistroke Letters

    private static func p(_ x: Double, _ y: Double) -> TrackpadPoint { TrackpadPoint(x: x, y: y) }

    private static func buildGuideTemplates() -> [String: [TrackpadPoint]] {
        let raw: [String: [TrackpadPoint]] = [
            "B": [p(0.2, 0.05), p(0.2, 0.95), p(0.2, 0.05), p(0.75, 0.14), p(0.75, 0.42), p(0.2, 0.50), p(0.84, 0.62), p(0.84, 0.88), p(0.2, 0.95)],
            "C": [p(0.85, 0.18), p(0.55, 0.05), p(0.20, 0.18), p(0.10, 0.50), p(0.20, 0.82), p(0.55, 0.95), p(0.85, 0.82)],
            "D": [p(0.2, 0.05), p(0.2, 0.95), p(0.66, 0.90), p(0.88, 0.50), p(0.66, 0.10), p(0.2, 0.05)],
            "G": [p(0.85, 0.18), p(0.50, 0.05), p(0.15, 0.25), p(0.12, 0.72), p(0.46, 0.95), p(0.85, 0.82), p(0.85, 0.52), p(0.52, 0.52)],
            "J": [p(0.72, 0.05), p(0.72, 0.75), p(0.55, 0.95), p(0.25, 0.90), p(0.15, 0.72)],
            "L": [p(0.20, 0.05), p(0.20, 0.92), p(0.88, 0.92)],
            "M": [p(0.10, 0.95), p(0.12, 0.08), p(0.50, 0.62), p(0.88, 0.08), p(0.90, 0.95)],
            "N": [p(0.15, 0.95), p(0.15, 0.05), p(0.85, 0.95), p(0.85, 0.05)],
            "O": [p(0.50, 0.05), p(0.15, 0.25), p(0.10, 0.60), p(0.30, 0.92), p(0.70, 0.92), p(0.90, 0.60), p(0.85, 0.25), p(0.50, 0.05)],
            "P": [p(0.20, 0.95), p(0.20, 0.05), p(0.75, 0.08), p(0.85, 0.28), p(0.72, 0.50), p(0.20, 0.52)],
            "R": [p(0.20, 0.95), p(0.20, 0.05), p(0.75, 0.10), p(0.82, 0.30), p(0.68, 0.50), p(0.22, 0.52), p(0.85, 0.95)],
            "S": [p(0.85, 0.14), p(0.55, 0.04), p(0.20, 0.12), p(0.12, 0.30), p(0.30, 0.46), p(0.68, 0.56), p(0.88, 0.72), p(0.80, 0.90), p(0.46, 0.96), p(0.12, 0.86)],
            "U": [p(0.15, 0.08), p(0.15, 0.75), p(0.35, 0.95), p(0.65, 0.95), p(0.85, 0.75), p(0.85, 0.08)],
            "V": [p(0.12, 0.08), p(0.50, 0.95), p(0.88, 0.08)],
            "W": [p(0.08, 0.08), p(0.28, 0.95), p(0.50, 0.42), p(0.72, 0.95), p(0.92, 0.08)],
            "Z": [p(0.12, 0.10), p(0.88, 0.10), p(0.12, 0.92), p(0.88, 0.92)]
        ]
        var out: [String: [TrackpadPoint]] = [:]
        for (k, v) in raw { out[k] = normalize(v) }
        return out
    }

    // MARK: - Normalization & Distance

    private static func normalize(_ pts: [TrackpadPoint]) -> [TrackpadPoint] {
        let resampled = resample(pts, n: resampleCount)
        let (minX, maxX, minY, maxY) = boundingBox(resampled)
        let w = max(maxX - minX, 1e-5)
        let h = max(maxY - minY, 1e-5)
        let scale = max(w, h)
        let cx = (minX + maxX) * 0.5
        let cy = (minY + maxY) * 0.5
        return resampled.map {
            TrackpadPoint(x: 0.5 + ($0.x - cx) / scale, y: 0.5 + ($0.y - cy) / scale)
        }
    }

    private static func rotateAroundCenter(_ pts: [TrackpadPoint], radians: Double) -> [TrackpadPoint] {
        guard abs(radians) > 1e-6 else { return pts }
        let c = cos(radians)
        let s = sin(radians)
        return pts.map { pt in
            let dx = pt.x - 0.5
            let dy = pt.y - 0.5
            return TrackpadPoint(x: 0.5 + dx * c - dy * s, y: 0.5 + dx * s + dy * c)
        }
    }

    private static func resample(_ input: [TrackpadPoint], n: Int) -> [TrackpadPoint] {
        var pts = input
        let total = pathLength(pts)
        guard total > 1e-6, pts.count >= 2 else {
            return Array(repeating: pts.first ?? TrackpadPoint(x: 0.5, y: 0.5), count: n)
        }
        let interval = total / Double(n - 1)
        var acc = 0.0
        var out: [TrackpadPoint] = [pts[0]]
        var i = 1
        while i < pts.count {
            let d = pts[i - 1].distance(to: pts[i])
            if (acc + d) >= interval && d > 1e-9 {
                let t = (interval - acc) / d
                let q = TrackpadPoint(
                    x: pts[i - 1].x + t * (pts[i].x - pts[i - 1].x),
                    y: pts[i - 1].y + t * (pts[i].y - pts[i - 1].y)
                )
                out.append(q)
                pts.insert(q, at: i)
                acc = 0.0
            } else {
                acc += d
            }
            i += 1
        }
        while out.count < n { out.append(pts.last!) }
        return Array(out.prefix(n))
    }

    private static func pathLength(_ pts: [TrackpadPoint]) -> Double {
        guard pts.count >= 2 else { return 0 }
        var len = 0.0
        for i in 1..<pts.count { len += pts[i - 1].distance(to: pts[i]) }
        return len
    }

    private static func boundingBox(_ pts: [TrackpadPoint]) -> (Double, Double, Double, Double) {
        var minX = Double.greatestFiniteMagnitude
        var maxX = -Double.greatestFiniteMagnitude
        var minY = Double.greatestFiniteMagnitude
        var maxY = -Double.greatestFiniteMagnitude
        for p in pts {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        return (minX, maxX, minY, maxY)
    }

    private static func meanPointDistance(_ a: [TrackpadPoint], _ b: [TrackpadPoint]) -> Double {
        let n = min(a.count, b.count)
        guard n > 0 else { return 1.0 }
        var sum = 0.0
        for i in 0..<n { sum += a[i].distance(to: b[i]) }
        return sum / Double(n)
    }
}
