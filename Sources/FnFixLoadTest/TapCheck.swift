import CoreGraphics
import Foundation

/// `--tap-check`: is a key delivered twice if the active tap is turned off right
/// after the key is posted? Uses F20, which types nothing, takes no focus and
/// opens no window, so it can run while the Mac is in use.
@MainActor
enum TapCheck {
    static let flag = "--tap-check"
    private static let key: CGKeyCode = 90
    private static let trials = 40
    private static var port: CFMachPort?
    private static var arrivals: [Int64: Int] = [:]
    /// Keys the active tap keeps back, like FnFix, to be posted again.
    private static var holding = false
    private static var held: [(tag: Int64, down: Bool)] = []
    private static let replayed: Int64 = 1_000
    private static var pauses = 0

    static func run() {
        let keys = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
        func tap(_ place: CGEventTapPlacement, _ options: CGEventTapOptions, _ callback: @escaping CGEventTapCallBack) -> CFMachPort? {
            guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: place, options: options,
                                              eventsOfInterest: CGEventMask(keys), callback: callback, userInfo: nil)
            else { return nil }
            CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
            return port
        }
        // Downstream of the active tap: what an app would get.
        let counter = tap(.tailAppendEventTap, .listenOnly) { _, type, event, _ in
            if type == .keyDown, event.getIntegerValueField(.keyboardEventKeycode) == 90 {
                let tag = event.getIntegerValueField(.eventSourceUserData)
                MainActor.assumeIsolated { TapCheck.arrivals[tag, default: 0] += 1 }
            }
            return Unmanaged.passUnretained(event)
        }
        port = tap(.headInsertEventTap, .defaultTap) { _, type, event, _ in
            let tag = event.getIntegerValueField(.eventSourceUserData)
            let isKey = event.getIntegerValueField(.keyboardEventKeycode) == 90
            let keep = MainActor.assumeIsolated {
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { TapCheck.pauses += 1 }
                guard isKey, TapCheck.holding, tag < TapCheck.replayed else { return false }
                TapCheck.held.append((tag, type == .keyDown))
                return true
            }
            return keep ? nil : Unmanaged.passUnretained(event)
        }
        guard counter != nil, let port else { print("no permission"); return }
        for wait in [0.0, 0.002, 0.05, 0.0] {
            arrivals = [:]
            for trial in 1...trials {
                CGEvent.tapEnable(tap: port, enable: true)
                pump(0.02)
                let source = CGEventSource(stateID: .privateState)
                for down in [true, false] {
                    let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
                    event?.setIntegerValueField(.eventSourceUserData, value: Int64(trial))
                    event?.post(tap: .cgSessionEventTap)
                }
                if wait > 0 { pump(wait) }
                CGEvent.tapEnable(tap: port, enable: false)
                pump(0.05)
            }
            let counts = (1...trials).map { arrivals[Int64($0)] ?? 0 }
            print("tap off \(Int(wait * 1000)) ms after posting: once \(counts.filter { $0 == 1 }.count), "
                + "twice \(counts.filter { $0 > 1 }.count), lost \(counts.filter { $0 == 0 }.count)")
        }
        // A key is held back and posted again, while FnFix is busy for a while.
        for busy in [0, 100, 250, 500, 900, 1_300] {
            arrivals = [:]
            pauses = 0
            let count = busy > 300 ? 6 : 20
            for trial in 1...count {
                CGEvent.tapEnable(tap: port, enable: true)
                holding = true
                pump(0.02)
                post(tag: Int64(trial), down: true)
                post(tag: Int64(trial), down: false)
                usleep(UInt32(busy) * 1_000)
                pump(0.06)
                holding = false
                for key in held { post(tag: replayed + key.tag, down: key.down) }
                held = []
                CGEvent.tapEnable(tap: port, enable: false)
                pump(0.05)
            }
            let counts = (1...count).map { (arrivals[Int64($0)] ?? 0) + (arrivals[replayed + Int64($0)] ?? 0) }
            print("busy \(busy) ms while holding a key: once \(counts.filter { $0 == 1 }.count), "
                + "twice \(counts.filter { $0 > 1 }.count), lost \(counts.filter { $0 == 0 }.count), paused \(pauses)")
        }
    }

    private static func post(tag: Int64, down: Bool) {
        let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .privateState), virtualKey: key, keyDown: down)
        event?.setIntegerValueField(.eventSourceUserData, value: tag)
        event?.post(tap: .cgSessionEventTap)
    }

    private static func pump(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }
}
