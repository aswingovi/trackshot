import Foundation

public enum ShortcutActionKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case none = "None"
    case fullScreenScreenshot = "Full-Screen Screenshot"
    case regionScreenshot = "Region Screenshot"
    case openApp = "Open Application"
    case keyboardShortcut = "Keyboard Shortcut"
    case openURL = "Open URL"

    public var id: String { rawValue }
}

public struct LetterShortcutMapping: Codable, Equatable, Identifiable, Sendable {
    public var id: String { letter }
    public let letter: String
    public var action: ShortcutActionKind
    public var parameter: String
    /// User-recorded normalized stroke templates (required before mapping an action).
    public var customTemplates: [[TrackpadPoint]]

    public init(
        letter: String,
        action: ShortcutActionKind = .none,
        parameter: String = "",
        customTemplates: [[TrackpadPoint]] = []
    ) {
        self.letter = letter.uppercased()
        self.action = action
        self.parameter = parameter
        self.customTemplates = customTemplates
    }

    public var hasRecordedStroke: Bool {
        !customTemplates.isEmpty
    }

    /// A letter is active only once the user has recorded their own stroke AND assigned an action.
    public var isMapped: Bool {
        action != .none && hasRecordedStroke
    }

    public var displaySummary: String {
        guard hasRecordedStroke else { return "Draw stroke first" }
        switch action {
        case .none: return "Recorded (choose action)"
        case .fullScreenScreenshot: return "Full-Screen Screenshot"
        case .regionScreenshot: return "Region Screenshot"
        case .openApp: return parameter.isEmpty ? "Open App..." : "Open \(parameter)"
        case .keyboardShortcut: return parameter.isEmpty ? "Shortcut..." : "Keys: \(parameter)"
        case .openURL: return parameter.isEmpty ? "Open URL..." : parameter
        }
    }

    /// 16 clean, natural single-stroke (unistroke) letters — excludes awkward multi-stroke letters (A, E, F, H, I, K, Q, T, X, Y).
    public static let supportedLetters: [String] = [
        "B", "C", "D", "G", "J", "L", "M", "N",
        "O", "P", "R", "S", "U", "V", "W", "Z"
    ]

    public static var defaultAlphabet: [LetterShortcutMapping] {
        supportedLetters.map { LetterShortcutMapping(letter: $0, action: .none) }
    }
}

public final class ShortcutStore: @unchecked Sendable {
    private static let storageURL: URL = {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return appSupport.appendingPathComponent("TrackShot/shortcuts_v2.json")
    }()

    public static func load() -> [LetterShortcutMapping] {
        guard let data = try? Data(contentsOf: storageURL),
              let decoded = try? JSONDecoder().decode([LetterShortcutMapping].self, from: data) else {
            return LetterShortcutMapping.defaultAlphabet
        }
        // Keep only the 16 supported letters in canonical order
        let byLetter = Dictionary(uniqueKeysWithValues: decoded.map { ($0.letter, $0) })
        return LetterShortcutMapping.supportedLetters.map { letter in
            byLetter[letter] ?? LetterShortcutMapping(letter: letter, action: .none)
        }
    }

    public static func save(_ mappings: [LetterShortcutMapping]) {
        try? FileManager.default.createDirectory(at: storageURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(mappings) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }
}
