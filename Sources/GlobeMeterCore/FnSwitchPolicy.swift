/// Decides what FnFix does with each keyboard event. Pure logic with no
/// system calls, so every rule is unit-tested.
///
/// FnFix works together with macOS's own 🌐/fn switching instead of against it.
/// macOS switches the language when fn is released, but cancels that switch
/// if another key was down at any moment fn was held. Now and then it also
/// switches late, or not at all, after a clean tap. So:
/// - fn tapped alone: macOS switches (with its own bubble). Typing that starts
///   before it has switched is held back, and replayed in the new language.
///   If macOS has not switched by a deadline, FnFix switches instead.
/// - A typing key pressed while fn is held: macOS will cancel, so FnFix
///   switches right away. The key is held back and replayed once the new
///   layout is active, so it comes out in the new language, without the fn
///   flag (no fn+letter shortcut). This can be turned off.
/// - Another key (arrow, Delete, F-key, a modifier) with fn: an fn shortcut.
///   FnFix does nothing, and macOS cancels its switch as usual.
/// - A key was still held down when fn went down (fast typing), and nothing
///   else was pressed: macOS will cancel, so FnFix switches when fn is released.
public struct FnSwitchPolicy: Sendable {
    public enum Command: Equatable, Sendable {
        case switchToNext
    }

    public enum Disposition: Equatable, Sendable {
        /// Deliver the event unchanged.
        case pass
        /// Deliver the event without the fn flag.
        case passWithoutFn
        /// Keep it until the switch is confirmed, then replay it.
        case hold(stripFn: Bool)
        /// Discard it (an auto-repeat while a switch is in flight).
        case drop
    }

    public struct Decision: Equatable, Sendable {
        public var disposition: Disposition
        public var command: Command?
    }

    /// When true, fn+letter switches the language and types the letter.
    /// When false, fn+letter keeps its macOS shortcut meaning.
    public var typesLettersInNewLanguage = true

    /// True between a switch command and `switchConfirmed()`.
    public private(set) var isSwitching = false

    /// fn was tapped alone and macOS has not switched yet.
    public private(set) var isAwaitingMacOS = false
    /// Typing started while waiting, so every key is held to keep their order.
    private var holdingForMacOS = false

    private var fnDown = false
    private var comboDecided = false

    /// Nothing in flight: fn is up, no switch pending, nothing awaited. Keys
    /// typed now pass unchanged, so FnFix need not see them at all.
    public var isIdle: Bool { !fnDown && !isSwitching && !isAwaitingMacOS }
    private var keyDownAtPress = false

    public init() {}

    /// fn went down. `keyAlreadyDown`: a non-modifier key was still held.
    ///
    /// If the previous tap is still waiting for macOS, the wait ends here. Keys
    /// typed since then were meant for the new language, so FnFix switches for
    /// them; with none typed, this is just the user trying again.
    public mutating func fnPressed(keyAlreadyDown: Bool) -> Command? {
        guard !fnDown else { return nil }
        let command = holdingForMacOS ? startSwitch() : nil
        stopWaiting()
        fnDown = true
        comboDecided = false
        keyDownAtPress = keyAlreadyDown
        return command
    }

    public mutating func fnReleased() -> Command? {
        guard fnDown else { return nil }
        fnDown = false
        guard !comboDecided else { return nil }
        guard keyDownAtPress else {
            isAwaitingMacOS = true
            return nil
        }
        return startSwitch()
    }

    /// macOS switched after a clean tap: held keys can be replayed.
    public mutating func macOSSwitched() {
        stopWaiting()
    }

    /// macOS did not switch in time after a clean tap: FnFix switches instead.
    public mutating func macOSTimedOut() -> Command? {
        guard isAwaitingMacOS else { return nil }
        stopWaiting()
        return startSwitch()
    }

    private mutating func stopWaiting() {
        isAwaitingMacOS = false
        holdingForMacOS = false
    }

    /// Control, Option, Command or Shift went down while fn is held.
    public mutating func modifierPressedWithFn() {
        if fnDown { comboDecided = true }
    }

    public mutating func key(_ kind: KeyClass, isDown: Bool, isRepeat: Bool, fnFlag: Bool) -> Decision {
        let typesInNewLanguage = kind.isTyping && typesLettersInNewLanguage
        var command: Command?
        if isDown, !isRepeat, fnDown, !comboDecided {
            comboDecided = true
            if typesInNewLanguage { command = startSwitch() }
        }
        if isAwaitingMacOS, isDown, !isRepeat, kind.isTyping { holdingForMacOS = true }
        let stripFn = typesInNewLanguage && fnFlag
        let disposition: Disposition
        if isSwitching || holdingForMacOS {
            disposition = isRepeat ? .drop : .hold(stripFn: stripFn)
        } else {
            disposition = stripFn ? .passWithoutFn : .pass
        }
        return Decision(disposition: disposition, command: command)
    }

    /// macOS paused the event tap (a slow Mac), so events were lost, possibly fn
    /// going up. Forget the current press: otherwise the next letter would look
    /// like fn+letter and switch the language by itself.
    public mutating func eventsLost() {
        fnDown = false
    }

    /// The layout requested by the last command is now active.
    public mutating func switchConfirmed() {
        isSwitching = false
    }

    private mutating func startSwitch() -> Command {
        isSwitching = true
        return .switchToNext
    }
}
