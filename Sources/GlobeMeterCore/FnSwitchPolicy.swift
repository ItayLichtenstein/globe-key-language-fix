/// Decides what FnSwitcher does with each keyboard event. Pure logic with no
/// system calls, so every rule is unit-tested.
///
/// Rules:
/// - fn going down switches to the next layout immediately.
/// - While a switch (or revert) is in flight, keys are held back and replayed
///   once the new layout is active, so they come out in the right language.
/// - If the first thing pressed with fn is not a typing key (arrow, Delete,
///   F-key, a modifier), the switch is reverted: that was an fn shortcut.
/// - A typing key pressed with fn loses the fn flag, so it types instead of
///   triggering an fn+letter system shortcut. This can be turned off.
public struct FnSwitchPolicy: Sendable {
    public enum Command: Equatable, Sendable {
        case switchToNext
        case revert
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

    /// True between a switch/revert command and `switchConfirmed()`.
    public private(set) var isSwitching = false

    private var fnDown = false
    private var switchedThisPress = false
    private var comboDecided = false

    public init() {}

    public mutating func fnPressed() -> Command? {
        guard !fnDown else { return nil }
        fnDown = true
        comboDecided = false
        switchedThisPress = true
        isSwitching = true
        return .switchToNext
    }

    public mutating func fnReleased() {
        fnDown = false
    }

    /// Control, Option, Command or Shift went down while fn is held.
    public mutating func modifierPressedWithFn() -> Command? {
        guard fnDown, !comboDecided else { return nil }
        comboDecided = true
        return revertIfSwitched()
    }

    public mutating func key(_ kind: KeyClass, isDown: Bool, isRepeat: Bool, fnFlag: Bool) -> Decision {
        let typesInNewLanguage = kind.isTyping && typesLettersInNewLanguage
        var command: Command?
        if isDown, !isRepeat, fnDown, !comboDecided {
            comboDecided = true
            if !typesInNewLanguage { command = revertIfSwitched() }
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

    private mutating func revertIfSwitched() -> Command? {
        guard switchedThisPress else { return nil }
        switchedThisPress = false
        isSwitching = true
        return .revert
    }
}
