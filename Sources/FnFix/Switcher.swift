import AppKit
import Carbon
import GlobeMeterCore

/// Runs `FnSwitchPolicy` against the real keyboard: an active event tap feeds
/// it events, and its commands become input-source changes.
///
/// Key codes are needed here to replay held keys. They live in memory only
/// while a switch is in flight (milliseconds) and are never stored or sent.
@MainActor
final class Switcher {
    private static let fnKeyCode: UInt16 = 63
    /// Marks events we post ourselves so the tap lets them through.
    nonisolated static let marker: Int64 = 0x676B_6C66
    /// Usually takes 5-10 ms. The limit is generous because on a slow Mac,
    /// giving up early would type the held keys in the old language.
    private static let confirmTimeoutMs = 1000.0
    /// The app being typed in hears of a switch a little after FnFix does. Held
    /// keys wait this much longer, or the first would come out in the old language.
    private static let settleMs = 50.0
    /// A layout change this soon after fn goes up, not made by us, means
    /// macOS is still switching on fn as well.
    private static let systemSwitchWindowMs = 600.0
    /// After fn is tapped alone, macOS has this long to switch, or FnFix
    /// switches instead. In real use macOS took about 20 ms, and 63 of 65
    /// on-time switches came within 200 ms. If macOS does switch later, FnFix
    /// undoes that second switch.
    private static let macOSDeadlineMs = 200.0
    /// fn held longer than this was probably not meant as a tap: no backup.
    private static let longestTapMs = 1000.0
    /// After a backup, macOS's own switch may still arrive (seen: 1.7 s).
    private static let lateSwitchWindowMs = 2500.0
    private let sourceObserver = SourceObserver()

    private var port: CFMachPort?
    private var policy = FnSwitchPolicy()
    private var order = InputSourceOrder()
    /// FnFix switched during the current or last fn press (macOS should have
    /// cancelled its own switch; if it did not, FnFix puts its choice back).
    private var switchedThisPress = false
    /// FnFix switched because macOS did not, and macOS has not switched since.
    private var backedUp = false
    private var sourceAtPress: String?
    private var fnDownAt = 0.0
    private var macOSWait: Timer?
    private var macOSSwitchedAt: Double?
    private var confirmedAt: Double?
    private var watchdog: Timer?
    private var targetID: String?
    private var lastSelectedID: String?
    private var waitingSince = 0.0
    private var fnUpAt = -Double.infinity
    private var held: [(keyCode: CGKeyCode, down: Bool, flags: CGEventFlags)] = []
    private var poll: Timer?

    /// Counts for the report (see `SwitchCounts`).
    var counts = SwitchCounts()
    var onChange: (() -> Void)?

    var isRunning: Bool { port != nil }

    var typesLettersInNewLanguage: Bool {
        get { policy.typesLettersInNewLanguage }
        set { policy.typesLettersInNewLanguage = newValue }
    }

    init() {
        // FnFix is never the active app, and AppKit holds back distributed
        // notifications for inactive apps unless they ask for immediate delivery.
        // Without this, macOS's own switch on fn release went unnoticed.
        sourceObserver.onChange = { [weak self] in self?.sourceChanged() }
        DistributedNotificationCenter.default().addObserver(
            sourceObserver, selector: #selector(SourceObserver.changed),
            name: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil, suspensionBehavior: .deliverImmediately)
    }

    func start() -> Bool {
        if port != nil { return true }
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: switcherCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        self.port = port
        // macOS can turn the tap off on a slow Mac without the event that says so.
        let timer = Timer(timeInterval: 2, repeats: true) { _ in
            MainActor.assumeIsolated {
                if let port = self.port, !CGEvent.tapIsEnabled(tap: port) { self.resumeAfterPause() }
            }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        watchdog = timer
        return true
    }

    /// macOS turned the tap off, so events were lost.
    private func resumeAfterPause() {
        guard let port else { return }
        CGEvent.tapEnable(tap: port, enable: true)
        policy.eventsLost()
        counts.pausedByMacOS += 1
    }

    // MARK: - Events

    fileprivate enum Verdict { case pass, passWithoutFn, swallow }

    fileprivate func handle(type: CGEventType, keyCode: UInt16, flags: CGEventFlags,
                            isRepeat: Bool, isOurs: Bool) -> Verdict {
        if isOurs { return .pass }
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            resumeAfterPause()
            return .pass

        case .flagsChanged where keyCode == Self.fnKeyCode:
            if flags.contains(.maskSecondaryFn) {
                if macOSSwitchedAt != nil {
                    finishMacOSSwitch()
                } else if policy.isAwaitingMacOS {
                    counts.pressedAgain += 1
                }
                stopWaitingForMacOS()
                run(policy.fnPressed(keyAlreadyDown: Self.isNonModifierKeyDown()))
                // This press starts clean: what macOS does from here on is its
                // answer to this press.
                switchedThisPress = false
                backedUp = false
                sourceAtPress = targetID ?? Self.currentID()
                fnDownAt = SystemClock.nowMs()
            } else {
                run(policy.fnReleased())
                fnUpAt = SystemClock.nowMs()
                if policy.isAwaitingMacOS { waitForMacOS() }
                // Backup for the notification: look again while macOS may still
                // apply its own switch.
                for delay in [0.1, 0.3, 0.55] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                        MainActor.assumeIsolated { self?.sourceChanged() }
                    }
                }
            }
            return .pass

        case .flagsChanged:
            let modifiers: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand, .maskShift]
            if flags.contains(.maskSecondaryFn), !flags.isDisjoint(with: modifiers) {
                policy.modifierPressedWithFn()
            }
            return .pass

        case .keyDown, .keyUp:
            let commandOrControl = !flags.isDisjoint(with: [.maskCommand, .maskControl])
            let kind = KeyClass.classify(keyCode: keyCode, commandOrControl: commandOrControl)
            let decision = policy.key(kind, isDown: type == .keyDown, isRepeat: isRepeat,
                                      fnFlag: flags.contains(.maskSecondaryFn))
            run(decision.command)
            switch decision.disposition {
            case .pass:
                return .pass
            case .passWithoutFn:
                return .passWithoutFn
            case .drop:
                return .swallow
            case .hold(let stripFn):
                let kept = stripFn ? flags.subtracting(.maskSecondaryFn) : flags
                held.append((CGKeyCode(keyCode), type == .keyDown, kept))
                return .swallow
            }

        default:
            return .pass
        }
    }

    // MARK: - Switching

    /// Whether a key other than a modifier is held right now (read from the
    /// keyboard state; nothing is recorded).
    private static func isNonModifierKeyDown() -> Bool {
        (0..<128).contains { code in
            !(54...63).contains(code)
                && CGEventSource.keyState(.hidSystemState, key: CGKeyCode(code))
        }
    }

    private func run(_ command: FnSwitchPolicy.Command?) {
        switch command {
        case .switchToNext:
            if switchToNext() {
                if !backedUp { counts.rescued += 1 }
            } else {
                finishSwitch()
            }
        case nil:
            break
        }
    }

    private func switchToNext() -> Bool {
        let sources = Self.keyboardSources()
        guard let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return false }
        let baseID = targetID ?? Self.id(of: current)
        guard
            let nextID = order.target(current: baseID, available: sources.map(Self.id(of:)),
                                      now: SystemClock.nowMs()),
            let next = sources.first(where: { Self.id(of: $0) == nextID })
        else { return false }
        select(next)
        switchedThisPress = true
        return true
    }

    /// fn was tapped alone. Watch for macOS's switch, and stand in for it if it
    /// does not come by the deadline.
    private func waitForMacOS() {
        _ = macOSHasSwitched()
        let timer = Timer(timeInterval: 0.005, repeats: true) { _ in
            MainActor.assumeIsolated {
                guard !self.macOSHasSwitched() else { return }
                let now = SystemClock.nowMs()
                guard now - self.fnUpAt > Self.macOSDeadlineMs else { return }
                self.stopWaitingForMacOS()
                // One keyboard layout, or a long hold: nothing to back up.
                guard self.fnUpAt - self.fnDownAt < Self.longestTapMs, Self.keyboardSources().count > 1 else {
                    self.policy.macOSSwitched()
                    self.replayHeld()
                    return
                }
                self.backedUp = true
                self.counts.backups += 1
                self.run(self.policy.macOSTimedOut())
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        macOSWait = timer
    }

    private func stopWaitingForMacOS() {
        macOSWait?.invalidate()
        macOSWait = nil
        macOSSwitchedAt = nil
    }

    /// Whether the layout has changed. If so, also ends the wait and lets the
    /// held keys out, once the app being typed in has had time to notice.
    private func macOSHasSwitched() -> Bool {
        guard policy.isAwaitingMacOS, let current = Self.currentID(), current != sourceAtPress else {
            macOSSwitchedAt = nil
            return false
        }
        let now = SystemClock.nowMs()
        let switchedAt = macOSSwitchedAt ?? now
        macOSSwitchedAt = switchedAt
        if now - switchedAt >= Self.settleMs { finishMacOSSwitch() }
        return true
    }

    private func finishMacOSSwitch() {
        guard let switchedAt = macOSSwitchedAt else { return }
        stopWaitingForMacOS()
        counts.macOSSwitched(afterMs: max(0, switchedAt - fnUpAt))
        policy.macOSSwitched()
        replayHeld()
        onChange?()
    }

    private func select(_ source: TISInputSource) {
        if targetID == nil { waitingSince = SystemClock.nowMs() }
        confirmedAt = nil
        targetID = Self.id(of: source)
        lastSelectedID = targetID
        TISSelectInputSource(source)
        if poll == nil {
            let timer = Timer(timeInterval: 0.001, repeats: true) { _ in
                MainActor.assumeIsolated { self.checkConfirmed() }
            }
            RunLoop.main.add(timer, forMode: .common)
            poll = timer
        }
    }

    private func checkConfirmed() {
        guard let targetID else { return }
        let now = SystemClock.nowMs()
        if Self.currentID() == targetID {
            let since = confirmedAt ?? now
            confirmedAt = since
            if now - since >= Self.settleMs { finishSwitch() }
        } else if now - waitingSince > Self.confirmTimeoutMs {
            counts.unconfirmed += 1
            finishSwitch()
        }
    }

    private func finishSwitch() {
        targetID = nil
        confirmedAt = nil
        poll?.invalidate()
        poll = nil
        policy.switchConfirmed()
        replayHeld()
        onChange?()
    }

    private func replayHeld() {
        let source = CGEventSource(stateID: .privateState)
        for key in held {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: key.keyCode, keyDown: key.down)
            else { continue }
            event.flags = key.flags
            event.setIntegerValueField(.eventSourceUserData, value: Self.marker)
            event.post(tap: .cgSessionEventTap)
        }
        held.removeAll()
    }

    /// FnFix switched because macOS was going to cancel its own switch. If macOS
    /// switched anyway, that second switch undoes ours, so put ours back.
    /// Switches macOS makes on its own (fn tapped alone) are left alone.
    private func sourceChanged() {
        _ = macOSHasSwitched()
        guard targetID == nil, let current = Self.currentID() else { return }
        let now = SystemClock.nowMs()
        let window = backedUp ? Self.lateSwitchWindowMs : Self.systemSwitchWindowMs
        if switchedThisPress, let expected = lastSelectedID, current != expected,
           now - fnUpAt < window,
           let source = Self.keyboardSources().first(where: { Self.id(of: $0) == expected }) {
            if backedUp {
                // macOS switches once per tap, so do this once: a later change
                // is the user's own.
                counts.lateSwitchesUndone += 1
                backedUp = false
                switchedThisPress = false
            }
            select(source)
            return
        }
        order.noteActive(current, now: now)
    }

    // MARK: - Input sources

    static func keyboardSources() -> [TISInputSource] {
        let filter = [
            kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as String,
            kTISPropertyInputSourceIsSelectCapable as String: true,
        ] as CFDictionary
        return TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource] ?? []
    }

    private static func currentID() -> String? {
        TISCopyCurrentKeyboardInputSource().map { id(of: $0.takeRetainedValue()) }
    }

    private static func id(of source: TISInputSource) -> String {
        guard let pointer = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return "" }
        return Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String
    }
}

/// Receives input-source change notifications (selector-based, so delivery
/// can be immediate).
/// Delivered on the main thread, whose run loop the center was registered on.
@MainActor
final class SourceObserver: NSObject {
    var onChange: (() -> Void)?
    @objc func changed() { onChange?() }
}

enum SystemClock {
    static func nowMs() -> Double { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1_000_000 }
}

private func switcherCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let switcher = Unmanaged<Switcher>.fromOpaque(refcon).takeUnretainedValue()
    let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
    let flags = event.flags
    let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
    let isOurs = event.getIntegerValueField(.eventSourceUserData) == Switcher.marker
    // The tap's run loop source is on the main run loop.
    let verdict = MainActor.assumeIsolated {
        switcher.handle(type: type, keyCode: keyCode, flags: flags, isRepeat: isRepeat, isOurs: isOurs)
    }
    switch verdict {
    case .pass:
        return Unmanaged.passUnretained(event)
    case .passWithoutFn:
        event.flags = flags.subtracting(.maskSecondaryFn)
        return Unmanaged.passUnretained(event)
    case .swallow:
        return nil
    }
}
