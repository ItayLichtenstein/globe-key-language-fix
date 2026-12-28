import AppKit
import Carbon
import GlobeMeterCore

/// Runs `FnSwitchPolicy` against the real keyboard, and its commands become
/// input-source changes.
///
/// Two event taps. A listen-only tap sees modifier changes only (fn, Shift...),
/// never a letter, and cannot delay or change anything. When fn goes down it
/// turns on the active tap, which can hold keys back. That one is turned off
/// again as soon as nothing is in flight, usually a few dozen milliseconds
/// after fn goes up. So the rest of the time typing does not pass through
/// FnFix: if macOS pauses FnFix then (a busy Mac), no key is lost or delayed.
/// If FnFix is paused when fn goes down, the active tap stays off and macOS
/// behaves as it does without FnFix.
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
    /// How long after a tap to keep checking that the new language stays.
    private static let watchMs = 3000.0
    /// macOS normally announces a change at once. One still unannounced after
    /// this long is handled without waiting for the announcement.
    private static let unannouncedMs = 30.0
    private let sourceObserver = SourceObserver()

    /// The active tap: on only while a switch is in flight.
    private var port: CFMachPort?
    private var activeOn = false
    /// Turning the tap off while an event is on its way through lets the next event
    /// overtake it (a letter's release arrived before its press). So the tap goes
    /// off only once replayed keys have come through and it has been quiet a moment.
    private static let quietMs = 30.0
    private static let replayTimeoutMs = 500.0
    private var turnOff: Timer?
    private var lastActiveEventAt = 0.0
    private var replaysOnTheWay = 0
    /// The listen-only tap: modifier changes only.
    private var listenPort: CFMachPort?
    /// The newest event handled, by its timestamp: both taps see fn and the
    /// other modifiers, so each such event is handled once.
    private var lastHandled: (time: UInt64, type: CGEventType, keyCode: UInt16)?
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
    /// Checks after a tap that the new language stays.
    private var tapWatch: Timer?
    private var watchingBackup = false
    private var changedSince: Double?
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
    /// fn+Shift was pressed and released with nothing else: convert the selection.
    var onConvertShortcut: (() -> Void)?
    private var shiftWithFn = false

    /// Layouts, most recently used first.
    var recentLayouts: [String] { order.recent }

    func switchTo(_ id: String) {
        guard id != Self.currentID(),
              let source = Self.keyboardSources().first(where: { Self.id(of: $0) == id }) else { return }
        stopWatchingTap()
        select(source)
    }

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
        let keys = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
        let modifiers = 1 << CGEventType.flagsChanged.rawValue
        let me = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: CGEventMask(keys | modifiers), callback: activeCallback, userInfo: me)
        else { return false }
        guard let listenPort = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
            eventsOfInterest: CGEventMask(modifiers), callback: listenCallback, userInfo: me)
        else {
            CFMachPortInvalidate(port)
            return false
        }
        for tap in [port, listenPort] {
            CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        }
        CGEvent.tapEnable(tap: port, enable: false)
        CGEvent.tapEnable(tap: listenPort, enable: true)
        self.port = port
        self.listenPort = listenPort
        // macOS can turn a tap off on a slow Mac without the event that says so.
        let timer = Timer(timeInterval: 2, repeats: true) { _ in
            MainActor.assumeIsolated {
                if let port = self.port, self.activeOn, !CGEvent.tapIsEnabled(tap: port) {
                    self.resumeAfterPause()
                }
                if let listen = self.listenPort, !CGEvent.tapIsEnabled(tap: listen) {
                    CGEvent.tapEnable(tap: listen, enable: true)
                }
            }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        watchdog = timer
        return true
    }

    /// macOS turned the active tap off, so events were lost.
    private func resumeAfterPause() {
        guard let port else { return }
        CGEvent.tapEnable(tap: port, enable: true)
        policy.eventsLost()
        counts.pausedByMacOS += 1
        updateActiveTap()
    }

    /// The active tap is on only while something is in flight.
    private func updateActiveTap() {
        guard let port else { return }
        let wanted = !policy.isIdle || !held.isEmpty || macOSWait != nil
        if wanted {
            turnOff?.invalidate()
            turnOff = nil
            guard !activeOn else { return }
            activeOn = true
            CGEvent.tapEnable(tap: port, enable: true)
        } else if activeOn, turnOff == nil {
            let timer = Timer(timeInterval: 0.01, repeats: true) { _ in
                MainActor.assumeIsolated { self.turnOffWhenQuiet() }
            }
            RunLoop.main.add(timer, forMode: .common)
            turnOff = timer
        }
    }

    private func turnOffWhenQuiet() {
        let quiet = SystemClock.nowMs() - lastActiveEventAt
        guard let port, quiet >= Self.quietMs, replaysOnTheWay == 0 || quiet >= Self.replayTimeoutMs else { return }
        turnOff?.invalidate()
        turnOff = nil
        replaysOnTheWay = 0
        activeOn = false
        CGEvent.tapEnable(tap: port, enable: false)
    }

    /// Whether fn is down right now (keyboard state; nothing is recorded).
    private static func isFnDown() -> Bool {
        CGEventSource.flagsState(.hidSystemState).contains(.maskSecondaryFn)
    }

    // MARK: - Events

    fileprivate enum Verdict { case pass, passWithoutFn, swallow }

    fileprivate func handle(type: CGEventType, keyCode: UInt16, flags: CGEventFlags,
                            isRepeat: Bool, isOurs: Bool, time: UInt64, fromListener: Bool) -> Verdict {
        if !fromListener { lastActiveEventAt = SystemClock.nowMs() }
        if isOurs {
            replaysOnTheWay = max(0, replaysOnTheWay - 1)
            return .pass
        }
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if fromListener {
                if let listenPort { CGEvent.tapEnable(tap: listenPort, enable: true) }
            } else if activeOn, let port, !CGEvent.tapIsEnabled(tap: port) {
                // Not a late notice of FnFix turning the tap off itself.
                resumeAfterPause()
            }
            return .pass
        }
        if let last = lastHandled,
           time < last.time || (time == last.time && type == last.type && keyCode == last.keyCode) {
            return .pass
        }
        lastHandled = (time, type, keyCode)
        defer { updateActiveTap() }
        switch type {
        case .flagsChanged where keyCode == Self.fnKeyCode:
            if flags.contains(.maskSecondaryFn) {
                // Seen late (FnFix was paused) and fn is already up again:
                // macOS has handled this press on its own, so leave it be.
                if fromListener, !activeOn, !Self.isFnDown() {
                    counts.seenTooLate += 1
                    return .pass
                }
                endTapWatch()
                if macOSSwitchedAt != nil {
                    finishMacOSSwitch()
                } else if policy.isAwaitingMacOS {
                    counts.pressedAgain += 1
                }
                stopWaitingForMacOS()
                stopWatchingTap()
                run(policy.fnPressed(keyAlreadyDown: Self.isNonModifierKeyDown()))
                let others: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand]
                shiftWithFn = flags.contains(.maskShift) && flags.isDisjoint(with: others)
                if !flags.isDisjoint(with: others.union(.maskShift)) { policy.modifierPressedWithFn() }
                // This press starts clean: what macOS does from here on is its
                // answer to this press.
                switchedThisPress = false
                backedUp = false
                sourceAtPress = targetID ?? Self.currentID()
                fnDownAt = SystemClock.nowMs()
            } else {
                run(policy.fnReleased())
                fnUpAt = SystemClock.nowMs()
                if shiftWithFn {
                    shiftWithFn = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                        MainActor.assumeIsolated { self?.onConvertShortcut?() }
                    }
                }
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
                if flags.contains(.maskShift), flags.isDisjoint(with: [.maskControl, .maskAlternate, .maskCommand]) {
                    shiftWithFn = true
                } else {
                    shiftWithFn = false
                }
            }
            return .pass

        case .keyDown, .keyUp:
            if type == .keyDown, !isRepeat { shiftWithFn = false }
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
        // A backup counts from the language at the press: if macOS switches at this
        // very moment, counting from the current one would switch straight back.
        let baseID = targetID ?? (backedUp ? sourceAtPress : nil) ?? Self.id(of: current)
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
                    self.updateActiveTap()
                    return
                }
                self.backedUp = true
                self.counts.backups += 1
                self.run(self.policy.macOSTimedOut())
                self.watchTap(backup: true)
                self.updateActiveTap()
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
        updateActiveTap()
        watchTap(backup: false)
        onChange?()
    }

    // MARK: - After a tap

    /// Looks at the language for a while after a tap. After a backup, a late macOS
    /// switch that was not announced is undone here. Either way, a tap that ends
    /// in the old language is counted.
    private func watchTap(backup: Bool) {
        stopWatchingTap()
        watchingBackup = backup
        let timer = Timer(timeInterval: 0.01, repeats: true) { _ in
            MainActor.assumeIsolated { self.checkTap() }
        }
        RunLoop.main.add(timer, forMode: .common)
        tapWatch = timer
    }

    private func checkTap() {
        let now = SystemClock.nowMs()
        guard now - fnUpAt < Self.watchMs else {
            endTapWatch()
            return
        }
        guard backedUp, targetID == nil, let current = Self.currentID(), current != lastSelectedID else {
            changedSince = nil
            return
        }
        let since = changedSince ?? now
        changedSince = since
        guard now - since >= Self.unannouncedMs else { return }
        let undone = counts.lateSwitchesUndone
        sourceChanged()
        counts.undoneByLooking += counts.lateSwitchesUndone - undone
    }

    /// The tap is over: count it if the old language is back.
    private func endTapWatch() {
        guard tapWatch != nil else { return }
        stopWatchingTap()
        guard targetID == nil, Self.currentID() == sourceAtPress else { return }
        if watchingBackup { counts.backInOldAfterBackup += 1 } else { counts.backInOldAfterMacOS += 1 }
        onChange?()
    }

    private func stopWatchingTap() {
        tapWatch?.invalidate()
        tapWatch = nil
        changedSince = nil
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
        } else if confirmedAt != nil, now - waitingSince <= Self.confirmTimeoutMs,
                  let source = Self.keyboardSources().first(where: { Self.id(of: $0) == targetID }) {
            // Our switch was active and something replaced it before it settled:
            // macOS's own late switch. Put ours back before the held keys go out.
            if backedUp { noteLateSwitchUndone() }
            select(source)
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
        updateActiveTap()
        onChange?()
    }

    private func replayHeld() {
        let source = CGEventSource(stateID: .privateState)
        for key in held {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: key.keyCode, keyDown: key.down)
            else { continue }
            event.flags = key.flags
            event.setIntegerValueField(.eventSourceUserData, value: Self.marker)
            replaysOnTheWay += 1
            lastActiveEventAt = SystemClock.nowMs()
            event.post(tap: .cgSessionEventTap)
        }
        held.removeAll()
    }

    /// macOS switches once per tap, so its late switch is undone once: a later
    /// change is the user's own.
    private func noteLateSwitchUndone() {
        counts.lateSwitchesUndone += 1
        backedUp = false
        switchedThisPress = false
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
                noteLateSwitchUndone()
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

private func activeCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    handleTapEvent(type: type, event: event, refcon: refcon, fromListener: false)
}

/// A listen-only tap's answer is ignored: it cannot change or hold the event.
private func listenCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    _ = handleTapEvent(type: type, event: event, refcon: refcon, fromListener: true)
    return Unmanaged.passUnretained(event)
}

private func handleTapEvent(
    type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?, fromListener: Bool
) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let switcher = Unmanaged<Switcher>.fromOpaque(refcon).takeUnretainedValue()
    let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
    let flags = event.flags
    let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
    let isOurs = event.getIntegerValueField(.eventSourceUserData) == Switcher.marker
    let time = event.timestamp
    // The tap's run loop source is on the main run loop.
    let verdict = MainActor.assumeIsolated {
        switcher.handle(type: type, keyCode: keyCode, flags: flags, isRepeat: isRepeat, isOurs: isOurs,
                        time: time, fromListener: fromListener)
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
