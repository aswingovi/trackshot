import Foundation

/// Invokes native macOS `screencapture` for full-screen capture (S) and interactive region selection (Rectangle).
public final class ScreenshotController: @unchecked Sendable {
    private let queue = DispatchQueue(label: "org.trackshot.screencapture", qos: .userInitiated)
    private let lock = NSLock()
    private var isInteractiveOpen = false

    public init() {}

    public func captureFullScreen() {
        queue.async { [weak self] in
            guard let self else { return }
            self.runScreencapture(arguments: [self.nextScreenshotPath()])
        }
    }

    public func captureInteractiveRegion() {
        lock.lock()
        if isInteractiveOpen {
            lock.unlock()
            return
        }
        isInteractiveOpen = true
        lock.unlock()

        queue.async { [weak self] in
            guard let self else { return }
            defer {
                self.lock.lock()
                self.isInteractiveOpen = false
                self.lock.unlock()
            }
            self.runScreencapture(arguments: ["-i", self.nextScreenshotPath()])
        }
    }

    private func runScreencapture(arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = arguments
        do {
            try process.run()
            process.waitUntilExit()
        } catch {}
    }

    private func nextScreenshotPath() -> String {
        let baseDir: URL
        if let customPath = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location") {
            baseDir = URL(fileURLWithPath: (customPath as NSString).expandingTildeInPath, isDirectory: true)
        } else {
            baseDir = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return baseDir.appendingPathComponent("Screenshot \(formatter.string(from: Date())).png").path
    }
}
