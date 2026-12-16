import SwiftUI
import AppKit
import TrackShotCore

@MainActor
final class TrackShotController: ObservableObject {
    @Published private(set) var isEnabled: Bool = false
    @Published var fingerCount: Int = 3 {
        didSet { recognizer.requiredFingerCount = fingerCount }
    }
    @Published var matchThreshold: Double = 0.56 {
        didSet { recognizer.matchThreshold = matchThreshold }
    }
    @Published var mappings: [LetterShortcutMapping] {
        didSet {
            recognizer.activeMappings = mappings
            ShortcutStore.save(mappings)
        }
    }
    @Published var selectedLetter: String = "S"
    @Published var isTrainingLetter: String?
    @Published var statusText: String = "Idle"
    @Published var activeFingers: [TrackpadPoint] = []
    @Published var liveStroke: [TrackpadPoint] = []
    @Published var lastFinishedStroke: [TrackpadPoint] = []
    @Published var lastResultText: String = "Pick a letter on the right, draw it once on the trackpad, then choose its shortcut."
    @Published var isPreviewVisible: Bool = true
    private var lastUIFingerUpdate: TimeInterval = 0

    private let reader = MultitouchTrackpadReader()
    private let recognizer = ShapeGestureRecognizer()
    private let executor = ShortcutActionExecutor()

    init() {
        let loaded = ShortcutStore.load()
        self.mappings = loaded
        recognizer.activeMappings = loaded
        recognizer.requiredFingerCount = fingerCount
        recognizer.matchThreshold = matchThreshold

        recognizer.onStrokeUpdate = { [weak self] pts in
            guard let self else { return }
            Task { @MainActor [weak self] in
                guard let self, self.isPreviewVisible else { return }
                self.liveStroke = pts
            }
        }
        recognizer.onTrainingCaptured = { [weak self] letter, normTemplate in
            Task { @MainActor [weak self] in
                guard let self,
                      let idx = self.mappings.firstIndex(where: { $0.letter == letter }) else { return }
                self.mappings[idx].customTemplates = [normTemplate]
                self.isTrainingLetter = nil
                self.lastResultText = "Recorded your '\(letter)' stroke ✓ — now pick an action on the right!"
            }
        }
        recognizer.onStrokeClassified = { [weak self] result, stroke in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.liveStroke = []
                self.lastFinishedStroke = stroke
                if let letter = result.letter,
                   let mapping = self.mappings.first(where: { $0.letter == letter && $0.isMapped }),
                   !result.reason.hasPrefix("Recorded") {
                    let actionMsg = self.executor.execute(mapping)
                    self.lastResultText = "\(actionMsg) (\(Int(result.score * 100))%)"
                } else if !result.reason.hasPrefix("Recorded") {
                    self.lastResultText = result.reason
                }
            }
        }

        reader.onFrame = { [weak self] frame in
            guard let self else { return }
            _ = self.recognizer.ingest(frame)
            // Skip MainActor UI updates when window is closed or throttled (~30Hz max) to keep background CPU near 0%
            let now = frame.timestamp
            if (now - self.lastUIFingerUpdate) >= 0.033 || frame.activeFingers.isEmpty {
                self.lastUIFingerUpdate = now
                Task { @MainActor [weak self] in
                    guard let self, self.isPreviewVisible else { return }
                    if !self.activeFingers.isEmpty || !frame.activeFingers.isEmpty {
                        self.activeFingers = frame.activeFingers
                    }
                }
            }
        }

        enable()
    }

    func enable() {
        guard !isEnabled else { return }
        switch reader.start() {
        case .success(let count):
            isEnabled = true
            statusText = "Listening globally (\(count) trackpad)"
        case .failure(let err):
            isEnabled = false
            statusText = err.localizedDescription
        }
    }

    func disable() {
        reader.stop()
        recognizer.reset()
        activeFingers = []
        liveStroke = []
        isEnabled = false
        statusText = "Disabled"
    }

    func selectLetter(_ letter: String) {
        selectedLetter = letter
        cancelTraining()
    }

    func startRecording(for letter: String) {
        if !isEnabled { enable() }
        isTrainingLetter = letter
        recognizer.trainingLetter = letter
        lastResultText = "Draw '\(letter)' on your trackpad with \(fingerCount) fingers now..."
    }

    func cancelTraining() {
        isTrainingLetter = nil
        recognizer.trainingLetter = nil
    }

    func resetLetter(_ letter: String) {
        if let idx = mappings.firstIndex(where: { $0.letter == letter }) {
            mappings[idx].customTemplates.removeAll()
            mappings[idx].action = .none
            mappings[idx].parameter = ""
        }
    }

    func previewTemplate(for letter: String) -> [TrackpadPoint] {
        if let m = mappings.first(where: { $0.letter == letter }), let custom = m.customTemplates.first {
            return custom
        }
        return recognizer.guideTemplate(for: letter)
    }

    func quit() {
        reader.stop()
        NSApplication.shared.terminate(nil)
    }
}

struct TrackShotMainView: View {
    @ObservedObject var controller: TrackShotController

    private var selectedIndex: Int {
        controller.mappings.firstIndex(where: { $0.letter == controller.selectedLetter }) ?? 0
    }

    var body: some View {
        HStack(spacing: 16) {
            // Left: Live Trackpad Canvas & Active Shortcuts
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("TrackShot")
                            .font(.title2.bold())
                        Text(controller.statusText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(controller.isEnabled ? "Disable" : "Enable") {
                        controller.isEnabled ? controller.disable() : controller.enable()
                    }
                    .buttonStyle(.borderedProminent)
                }

                HStack {
                    Picker("Fingers", selection: $controller.fingerCount) {
                        Text("3 Fingers").tag(3)
                        Text("4 Fingers").tag(4)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 165)

                    Spacer()

                    Text(String(format: "Strictness: %.0f%%", controller.matchThreshold * 100))
                        .font(.caption.monospacedDigit())
                    Slider(value: $controller.matchThreshold, in: 0.42...0.75)
                        .frame(width: 100)
                }

                // Live Trackpad Canvas
                GeometryReader { geo in
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(controller.isTrainingLetter != nil ? Color.orange.opacity(0.12) : Color.secondary.opacity(0.09))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(controller.isTrainingLetter != nil ? Color.orange : Color.secondary.opacity(0.35), lineWidth: 1.5)
                            )

                        if controller.lastFinishedStroke.count >= 2 {
                            strokePath(controller.lastFinishedStroke, in: geo.size)
                                .stroke(Color.accentColor.opacity(0.32), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                        }
                        if controller.liveStroke.count >= 2 {
                            strokePath(controller.liveStroke, in: geo.size)
                                .stroke(controller.isTrainingLetter != nil ? Color.orange : Color.accentColor, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                        }

                        ForEach(Array(controller.activeFingers.enumerated()), id: \.offset) { _, pt in
                            Circle()
                                .fill(controller.activeFingers.count == controller.fingerCount ? Color.green : Color.secondary)
                                .frame(width: 12, height: 12)
                                .position(x: pt.x * geo.size.width, y: pt.y * geo.size.height)
                        }
                    }
                }
                .frame(height: 220)

                Text(controller.lastResultText)
                    .font(.caption.monospaced())
                    .foregroundStyle(controller.isTrainingLetter != nil ? .orange : .secondary)
                    .lineLimit(2)

                GroupBox("Active Shortcuts (\(controller.mappings.filter { $0.isMapped }.count))") {
                    if controller.mappings.filter({ $0.isMapped }).isEmpty {
                        Text("None active yet. Pick a letter, draw it, and assign an action.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(4)
                    } else {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(controller.mappings.filter { $0.isMapped }) { m in
                                    HStack {
                                        Text(m.letter)
                                            .font(.caption.bold())
                                            .frame(width: 20)
                                        Text(m.displaySummary)
                                            .font(.caption)
                                        Spacer()
                                    }
                                    .contentShape(Rectangle())
                                    .onTapGesture { controller.selectLetter(m.letter) }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(height: 78)
                    }
                }
            }
            .frame(width: 340)

            Divider()

            // Right: 16 Supported Single-Stroke Letters + Draw-First Mapping Flow
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Single-Stroke Letters (16)")
                        .font(.headline)
                    Text("Only clean one-stroke letters are included. Draw each letter before mapping.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                    ForEach(controller.mappings) { m in
                        let isSel = m.letter == controller.selectedLetter
                        Button {
                            controller.selectLetter(m.letter)
                        } label: {
                            HStack(spacing: 4) {
                                Text(m.letter).font(.callout.bold())
                                if m.isMapped {
                                    Circle().fill(isSel ? Color.white : Color.green).frame(width: 6, height: 6)
                                } else if m.hasRecordedStroke {
                                    Circle().fill(isSel ? Color.white.opacity(0.8) : Color.orange).frame(width: 6, height: 6)
                                }
                            }
                            .frame(maxWidth: .infinity, minHeight: 30)
                            .background(
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(isSel ? Color.accentColor : (m.isMapped ? Color.accentColor.opacity(0.20) : Color.secondary.opacity(0.10)))
                            )
                            .foregroundStyle(isSel ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Divider()

                let binding = $controller.mappings[selectedIndex]
                let current = binding.wrappedValue

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Letter '\(current.letter)'")
                                .font(.title3.bold())
                            Text(current.hasRecordedStroke ? "Your stroke is recorded ✓" : "Step 1: Record your stroke first")
                                .font(.caption)
                                .foregroundStyle(current.hasRecordedStroke ? .green : .orange)
                        }
                        Spacer()
                        // Preview box (user's recorded stroke if present, otherwise guide)
                        let guide = controller.previewTemplate(for: current.letter)
                        GeometryReader { g in
                            ZStack {
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(Color.secondary.opacity(0.10))
                                if guide.count >= 2 {
                                    strokePath(guide, in: g.size, inset: 6)
                                        .stroke(current.hasRecordedStroke ? Color.green : Color.accentColor, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                                    Circle()
                                        .fill(Color.green)
                                        .frame(width: 5, height: 5)
                                        .position(
                                            x: 6 + guide[0].x * (g.size.width - 12),
                                            y: 6 + guide[0].y * (g.size.height - 12)
                                        )
                                }
                            }
                        }
                        .frame(width: 46, height: 46)
                    }

                    // Step 1: Draw Stroke
                    HStack {
                        if controller.isTrainingLetter == current.letter {
                            Button("Cancel Drawing") {
                                controller.cancelTraining()
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.orange)
                        } else {
                            Button(current.hasRecordedStroke ? "Re-draw '\(current.letter)'" : "Draw '\(current.letter)' on Trackpad") {
                                controller.startRecording(for: current.letter)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(current.hasRecordedStroke ? .secondary : .accentColor)
                        }

                        if current.hasRecordedStroke {
                            Button("Clear") {
                                controller.resetLetter(current.letter)
                            }
                        }
                    }

                    // Step 2: Map Action (unlocked ONLY after user draws the letter!)
                    Group {
                        Picker("Step 2: Action", selection: binding.action) {
                            ForEach(ShortcutActionKind.allCases) { kind in
                                Text(kind.rawValue).tag(kind)
                            }
                        }

                        if current.action == .openApp {
                            TextField("App name (e.g. Safari, Notes, Calculator)", text: binding.parameter)
                                .textFieldStyle(.roundedBorder)
                        } else if current.action == .keyboardShortcut {
                            TextField("Shortcut (e.g. cmd+space, cmd+shift+4)", text: binding.parameter)
                                .textFieldStyle(.roundedBorder)
                        } else if current.action == .openURL {
                            TextField("URL (e.g. https://github.com)", text: binding.parameter)
                                .textFieldStyle(.roundedBorder)
                        }
                    }
                    .disabled(!current.hasRecordedStroke)
                    .opacity(current.hasRecordedStroke ? 1.0 : 0.45)
                }

                Spacer()
            }
            .frame(minWidth: 315)
        }
        .padding(16)
        .frame(width: 705, height: 470)
        .onAppear { controller.isPreviewVisible = true }
        .onDisappear { controller.isPreviewVisible = false }
    }

    private func strokePath(_ pts: [TrackpadPoint], in size: CGSize, inset: CGFloat = 0) -> Path {
        Path { p in
            guard let first = pts.first else { return }
            let w = max(1, size.width - inset * 2)
            let h = max(1, size.height - inset * 2)
            p.move(to: CGPoint(x: inset + first.x * w, y: inset + first.y * h))
            for pt in pts.dropFirst() {
                p.addLine(to: CGPoint(x: inset + pt.x * w, y: inset + pt.y * h))
            }
        }
    }
}

@main
struct TrackShotApp: App {
    @StateObject private var controller = TrackShotController()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("TrackShot", id: "main") {
            TrackShotMainView(controller: controller)
        }
        .windowResizability(.contentSize)

        MenuBarExtra(
            "TrackShot",
            systemImage: controller.isEnabled ? "hand.draw.fill" : "hand.draw"
        ) {
            Button("Enable") { controller.enable() }
                .disabled(controller.isEnabled)
            Button("Disable") { controller.disable() }
                .disabled(!controller.isEnabled)
            Divider()
            Button("Open TrackShot...") {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "main")
            }
            Divider()
            Button("Quit") { controller.quit() }
        }
    }
}
