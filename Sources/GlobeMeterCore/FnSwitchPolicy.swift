/// Decides what FnFix does with each keyboard event. Pure logic with no
/// system calls, so every rule is unit-tested.
///
/// FnFix works together with macOS's own 🌐/fn switching instead of against it.
/// macOS switches the language when fn is released, but cancels that switch
/// if another key was down at any moment fn was held. Every missed switch we
/// measured was such an overlap. So:
/// - fn tapped alone: FnFix does nothing; macOS switches (with its own bubble).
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

    private var fnDown = false
    private var comboDecided = false
    private var keyDownAtPress = false

    public init() {}

    /// fn went down. `keyAlreadyDown`: a non-modifier key was still held.
    public mutating func fnPressed(keyAlreadyDown: Bool) {
        guard !fnDown else { return }
        fnDown = true
        comboDecided = false
        keyDownAtPress = keyAlreadyDown
    }

    public mutating func fnReleased() -> Command? {
        guard fnDown else { return nil }
        fnDown = false
        guard !comboDecided, keyDownAtPress else { return nil }
        return startSwitch()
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
        let stripFn = typesInNewLanguage && fnFlag
        let disposition: Disposition
        if isSwitching {
            disposition = isRepeat ? .drop : .hold(stripFn: stripFn)
        } else {
            disposition = stripFn ? .passWithoutFn : .pass
        }
        return Decision(disposition: disposition, command: command)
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
