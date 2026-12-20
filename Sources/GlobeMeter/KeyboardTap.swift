import CoreGraphics
import Foundation
import GlobeMeterCore

/// Listen-only event tap. It can observe key events but cannot change,
/// block or inject them. A key code is reduced to a `KeyClass` here and
/// never stored or passed on.
@MainActor
final class KeyboardTap {
    enum Event {
        case fnDown
        case fnUp
        case modifierChanged
        case key(KeyClass)
        case keyRepeat
        case keyUp
        case tapDisabled
    }

    private static let fnKeyCode: UInt16 = 63

    private let handler: (Event) -> Void
    private var port: CFMachPort?
    private var fnIsDown = false
    private var wanted = true
    private var watchdog: Timer?
    /// Set once an outage is logged, so a tap that stays off is logged once, not every check.
    private var outageLogged = false

    init(handler: @escaping (Event) -> Void) {
        self.handler = handler
    }

    /// Returns false while Input Monitoring permission is missing.
    func start() -> Bool {
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: CGEventMask(mask),
            callback: tapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }

        let source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        self.port = port
        // macOS can turn a tap off without telling it. Check and turn it back on.
        watchdog = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            MainActor.assumeIsolated { self.resumeIfStopped() }
        }
        return true
    }

    private func resumeIfStopped() {
        guard wanted, let port else { return }
        if CGEvent.tapIsEnabled(tap: port) { outageLogged = false; return }
        CGEvent.tapEnable(tap: port, enable: true)
        fnIsDown = false
        if !outageLogged { outageLogged = true; handler(.tapDisabled) }
    }

    func setEnabled(_ enabled: Bool) {
        wanted = enabled
        if let port { CGEvent.tapEnable(tap: port, enable: enabled) }
        fnIsDown = false
    }

    fileprivate func handle(type: CGEventType, keyCode: UInt16, flags: CGEventFlags, isRepeat: Bool) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let port { CGEvent.tapEnable(tap: port, enable: true) }
            handler(.tapDisabled)
        case .flagsChanged where keyCode == Self.fnKeyCode:
            let down = flags.contains(.maskSecondaryFn)
            guard down != fnIsDown else { return }
            fnIsDown = down
            handler(down ? .fnDown : .fnUp)
        case .flagsChanged:
            handler(.modifierChanged)
        case .keyDown where isRepeat:
            handler(.keyRepeat)
        case .keyUp:
            handler(.keyUp)
        case .keyDown:
            let commandOrControl = !flags.isDisjoint(with: [.maskCommand, .maskControl])
            handler(.key(KeyClass.classify(keyCode: keyCode, commandOrControl: commandOrControl)))
        default:
            break
        }
    }
}

private func tapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if let refcon {
        let tap = Unmanaged<KeyboardTap>.fromOpaque(refcon).takeUnretainedValue()
        let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        let flags = event.flags
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        // The tap's run loop source is on the main run loop.
        MainActor.assumeIsolated {
            tap.handle(type: type, keyCode: keyCode, flags: flags, isRepeat: isRepeat)
        }
    }
    return Unmanaged.passUnretained(event)
}
