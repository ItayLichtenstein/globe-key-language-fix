import CoreGraphics
import Foundation

/// `--double-check`: taps fn, then types one letter, against the running FnFix, and
/// lists what would reach an app. A tap at the very end swallows those letters, so
/// nothing is typed anywhere, no window opens and focus stays where it is. Runs only
/// while the keyboard and mouse are not in use, and stops as soon as they are.
@MainActor
enum DoubleCheck {
    static let flag = "--double-check"
    private static let letter: Int64 = 8
    private static let ours: Int64 = 0x4454_5354
    private static let fnFixMarker: Int64 = 0x676B_6C66
    private static var log: [String] = []
    private static var downs = 0
    private static var start = 0.0
    private static var trialOn = false
    /// A key that is not the test's was pressed: the person is typing.
    private static var inUse = false

    static func run() {
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .defaultTap,
            eventsOfInterest: CGEventMask(mask), callback: { _, type, event, _ in
                let tag = event.getIntegerValueField(.eventSourceUserData)
                let key = event.getIntegerValueField(.keyboardEventKeycode)
                let again = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
                let swallow = MainActor.assumeIsolated {
                    DoubleCheck.saw(type, key: key, tag: tag, isRepeat: again)
                }
                return swallow ? nil : Unmanaged.passUnretained(event)
            }, userInfo: nil)
        else { print("no permission"); return }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        let began = now()
        while idle() < 8 {
            if now() - began > 240_000 { print("the keyboard stayed in use"); return }
            pump(0.5)
        }
        inUse = false
        let language = Layout.currentID()
        for hold in [70, 330] {
            for gap in [-40, 15, 100, 185, 215, 245, 265] {
                guard !inUse, CGEvent.tapIsEnabled(tap: port) else { print("stopped: keyboard in use"); break }
                trial(gap: gap, hold: hold)
            }
        }
        Layout.select(language)
        pump(0.3)
        print("language restored: \(Layout.currentID() == language)")
    }

    private static func saw(_ type: CGEventType, key: Int64, tag: Int64, isRepeat: Bool) -> Bool {
        guard key == letter, tag == ours || tag == fnFixMarker else {
            inUse = true
            return false
        }
        guard trialOn else { return true }
        if type == .keyDown { downs += 1 }
        log.append("\(type == .keyDown ? "down" : "up")\(isRepeat ? "(repeat)" : "") \(tag == ours ? "original" : "FnFix") @\(Int(now() - start))")
        return true
    }

    /// `gap`: from fn going up to the letter going down.
    private static func trial(gap: Int, hold: Int) {
        log = []; downs = 0; trialOn = true; start = now()
        var steps: [(Int, () -> Void)] = [
            (0, { fn(down: true) }), (100, { fn(down: false) }),
            (100 + gap, { post(down: true) }), (100 + gap + hold, { post(down: false) }),
        ]
        steps.sort { $0.0 < $1.0 }
        for (at, step) in steps {
            while now() - start < Double(at) { pump(0.002) }
            step()
        }
        while now() - start < 1_100 { pump(0.01) }
        trialOn = false
        print("letter \(gap) ms after fn, held \(hold) ms: \(downs != 1 ? "\(downs) LETTERS" : log.first?.hasPrefix("down") == true ? "ok" : "WRONG ORDER") | \(log.joined(separator: ", "))")
    }

    private static func fn(down: Bool) {
        let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState),
                            virtualKey: Keyboard.fn, keyDown: down)
        event?.type = .flagsChanged
        event?.flags = down ? .maskSecondaryFn : []
        event?.post(tap: .cghidEventTap)
    }

    private static func post(down: Bool) {
        let event = CGEvent(keyboardEventSource: CGEventSource(stateID: .hidSystemState),
                            virtualKey: CGKeyCode(letter), keyDown: down)
        event?.setIntegerValueField(.eventSourceUserData, value: ours)
        event?.post(tap: .cghidEventTap)
    }

    /// Seconds since the keyboard or mouse was last used (asked before the test only,
    /// because its own keys count too).
    private static func idle() -> Double {
        [CGEventType.keyDown, .flagsChanged, .leftMouseDown, .mouseMoved].map {
            CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0)
        }.min() ?? 0
    }

    private static func now() -> Double { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1_000_000 }
    private static func pump(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }
}
