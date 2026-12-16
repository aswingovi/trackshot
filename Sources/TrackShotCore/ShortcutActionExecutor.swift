import Foundation
import AppKit
import CoreGraphics

/// Executes mapped A-Z shortcut actions (screenshots, opening apps, opening URLs, or sending keystrokes).
public final class ShortcutActionExecutor: @unchecked Sendable {
    private let screenshots = ScreenshotController()

    public init() {}

    public func execute(_ mapping: LetterShortcutMapping) -> String {
        switch mapping.action {
        case .none:
            return "No action mapped for \(mapping.letter)."
        case .fullScreenScreenshot:
            screenshots.captureFullScreen()
            return "\(mapping.letter) → Full-Screen Screenshot"
        case .regionScreenshot:
            screenshots.captureInteractiveRegion()
            return "\(mapping.letter) → Region Screenshot"
        case .openApp:
            let name = mapping.parameter.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return "\(mapping.letter) → No app name set" }
            let ok = openApplication(named: name)
            return ok ? "\(mapping.letter) → Opened \(name)" : "\(mapping.letter) → App '\(name)' not found"
        case .openURL:
            let raw = mapping.parameter.trimmingCharacters(in: .whitespacesAndNewlines)
            if let url = URL(string: raw.contains("://") ? raw : "https://\(raw)") {
                NSWorkspace.shared.open(url)
                return "\(mapping.letter) → Opened \(url.absoluteString)"
            }
            return "\(mapping.letter) → Invalid URL"
        case .keyboardShortcut:
            let spec = mapping.parameter.trimmingCharacters(in: .whitespacesAndNewlines)
            let ok = postKeyboardShortcut(spec)
            return ok ? "\(mapping.letter) → Sent \(spec)" : "\(mapping.letter) → Could not send '\(spec)' (needs Accessibility for synthetic keys)"
        }
    }

    private func openApplication(named appName: String) -> Bool {
        let clean = appName.hasSuffix(".app") ? String(appName.dropLast(4)) : appName
        let candidates = [
            URL(fileURLWithPath: "/Applications/\(clean).app"),
            URL(fileURLWithPath: "/System/Applications/\(clean).app"),
            URL(fileURLWithPath: "/System/Applications/Utilities/\(clean).app"),
            URL(fileURLWithPath: "\(NSHomeDirectory())/Applications/\(clean).app")
        ]
        for url in candidates where FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
            return true
        }
        return false
    }

    /// Parses specs like "cmd+c", "cmd+shift+4", "ctrl+opt+t", "cmd+space".
    private func postKeyboardShortcut(_ spec: String) -> Bool {
        let parts = spec.lowercased().split(separator: "+").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let keyPart = parts.last, let keyCode = keyCodeForName(keyPart) else { return false }

        var flags: CGEventFlags = []
        for mod in parts.dropLast() {
            switch mod {
            case "cmd", "command", "⌘": flags.insert(.maskCommand)
            case "shift", "⇧": flags.insert(.maskShift)
            case "opt", "alt", "option", "⌥": flags.insert(.maskAlternate)
            case "ctrl", "control", "⌃": flags.insert(.maskControl)
            default: break
            }
        }

        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: keyCode, keyDown: false) else {
            return false
        }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }

    private func keyCodeForName(_ name: String) -> CGKeyCode? {
        let table: [String: CGKeyCode] = [
            "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
            "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19,
            "3": 20, "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28,
            "0": 29, "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "l": 37, "j": 38,
            "k": 40, "n": 45, "m": 46, "space": 49, "return": 36, "enter": 36, "tab": 48,
            "escape": 53, "esc": 53, "delete": 51, "left": 123, "right": 124, "down": 125, "up": 126
        ]
        return table[name]
    }
}
