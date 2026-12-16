import Foundation

public struct TrackpadPoint: Codable, Equatable, Sendable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public func distance(to other: TrackpadPoint) -> Double {
        hypot(x - other.x, y - other.y)
    }
}

public struct TrackpadFrame: Sendable {
    /// Active finger positions in normalized [0, 1] x [0, 1] (top-left origin: y=0 top, y=1 bottom).
    public let activeFingers: [TrackpadPoint]
    public let timestamp: TimeInterval

    public init(activeFingers: [TrackpadPoint], timestamp: TimeInterval) {
        self.activeFingers = activeFingers
        self.timestamp = timestamp
    }

    public var centroid: TrackpadPoint? {
        guard !activeFingers.isEmpty else { return nil }
        let n = Double(activeFingers.count)
        let sx = activeFingers.reduce(0.0) { $0 + $1.x }
        let sy = activeFingers.reduce(0.0) { $0 + $1.y }
        return TrackpadPoint(x: sx / n, y: sy / n)
    }
}

// MARK: - Private MultitouchSupport.framework C ABI (64-bit / Apple Silicon)

private struct MTPoint {
    var x: Float
    var y: Float
}

private struct MTVector {
    var pos: MTPoint
    var vel: MTPoint
}

private struct MTTouch {
    var frame: Int32
    var timestamp: Double
    var identifier: Int32
    var state: Int32        // 4 = active touching
    var fingerId: Int32
    var handId: Int32
    var normalized: MTVector
    var size: Float
    var zero1: Int32
    var angle: Float
    var majorAxis: Float
    var minorAxis: Float
    var absoluteVector: MTVector
    var zero2: Int32
    var zero3: Int32
    var density: Float
}

private typealias MTContactCallback = @convention(c) (
    UnsafeMutableRawPointer?,
    UnsafeMutableRawPointer?,
    Int32,
    Double,
    Int32
) -> Int32

private typealias MTCreateListFn = @convention(c) () -> Unmanaged<CFArray>?
private typealias MTRegisterCallbackFn = @convention(c) (UnsafeMutableRawPointer, MTContactCallback) -> Void
private typealias MTUnregisterCallbackFn = @convention(c) (UnsafeMutableRawPointer, MTContactCallback) -> Void
private typealias MTDeviceStartFn = @convention(c) (UnsafeMutableRawPointer, Int32) -> Int32
private typealias MTDeviceStopFn = @convention(c) (UnsafeMutableRawPointer) -> Int32

/// Global bridge target for C callback (MultitouchSupport callback has no userInfo pointer).
private final class MultitouchCallbackBridge {
    static let shared = MultitouchCallbackBridge()
    private let lock = NSLock()
    private var handler: ((TrackpadFrame) -> Void)?

    func setHandler(_ h: ((TrackpadFrame) -> Void)?) {
        lock.lock()
        handler = h
        lock.unlock()
    }

    func emit(_ frame: TrackpadFrame) {
        lock.lock()
        let cb = handler
        lock.unlock()
        cb?(frame)
    }
}

private let globalMTCallback: MTContactCallback = { _, rawDataPtr, count, timestamp, _ in
    var active: [TrackpadPoint] = []
    if let raw = rawDataPtr, count > 0 {
        let ptr = raw.assumingMemoryBound(to: MTTouch.self)
        active.reserveCapacity(Int(count))
        for i in 0..<Int(count) {
            let touch = ptr[i]
            // States 3 (touch start), 4 (active touching), 5 (touching/lifting)
            if touch.state >= 3 && touch.state <= 5 {
                let nx = max(0.0, min(1.0, Double(touch.normalized.pos.x)))
                let ny = max(0.0, min(1.0, 1.0 - Double(touch.normalized.pos.y))) // Flip to top-down
                active.append(TrackpadPoint(x: nx, y: ny))
            }
        }
    }
    MultitouchCallbackBridge.shared.emit(TrackpadFrame(activeFingers: active, timestamp: timestamp))
    return 0
}

/// Streams global raw multitouch finger positions from the built-in MacBook trackpad
/// via Apple's private `MultitouchSupport.framework` (no Accessibility, Input Monitoring, Mic, or Camera needed).
public final class MultitouchTrackpadReader: @unchecked Sendable {
    private var handle: UnsafeMutableRawPointer?
    private var devices: [AnyObject] = []
    private var isRunning = false

    public var onFrame: ((TrackpadFrame) -> Void)?

    public init() {}

    deinit {
        stop()
    }

    public func start() -> Result<Int, Error> {
        guard !isRunning else { return .success(devices.count) }
        let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
        guard let h = dlopen(path, RTLD_LAZY) else {
            return .failure(NSError(domain: "TrackShot", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "MultitouchSupport.framework could not be loaded."
            ]))
        }
        handle = h

        guard let createSym = dlsym(h, "MTDeviceCreateList"),
              let regSym = dlsym(h, "MTRegisterContactFrameCallback"),
              let startSym = dlsym(h, "MTDeviceStart") else {
            dlclose(h)
            handle = nil
            return .failure(NSError(domain: "TrackShot", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "Required MultitouchSupport symbols are unavailable."
            ]))
        }

        let createList = unsafeBitCast(createSym, to: MTCreateListFn.self)
        let registerCb = unsafeBitCast(regSym, to: MTRegisterCallbackFn.self)
        let startDev = unsafeBitCast(startSym, to: MTDeviceStartFn.self)

        let devList = (createList()?.takeRetainedValue() as? [AnyObject]) ?? []
        guard !devList.isEmpty else {
            dlclose(h)
            handle = nil
            return .failure(NSError(domain: "TrackShot", code: 3, userInfo: [
                NSLocalizedDescriptionKey: "No built-in multitouch trackpad device found."
            ]))
        }

        MultitouchCallbackBridge.shared.setHandler { [weak self] frame in
            self?.onFrame?(frame)
        }

        devices = devList
        for dev in devices {
            let ptr = Unmanaged.passUnretained(dev).toOpaque()
            registerCb(ptr, globalMTCallback)
            _ = startDev(ptr, 0)
        }

        isRunning = true
        return .success(devices.count)
    }

    public func stop() {
        guard isRunning, let h = handle else { return }
        if let unregSym = dlsym(h, "MTUnregisterContactFrameCallback"),
           let stopSym = dlsym(h, "MTDeviceStop") {
            let unreg = unsafeBitCast(unregSym, to: MTUnregisterCallbackFn.self)
            let stopDev = unsafeBitCast(stopSym, to: MTDeviceStopFn.self)
            for dev in devices {
                let ptr = Unmanaged.passUnretained(dev).toOpaque()
                unreg(ptr, globalMTCallback)
                _ = stopDev(ptr)
            }
        }
        MultitouchCallbackBridge.shared.setHandler(nil)
        devices.removeAll()
        dlclose(h)
        handle = nil
        isRunning = false
    }
}
