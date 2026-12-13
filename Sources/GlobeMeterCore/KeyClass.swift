/// The category of a key press. This is the only information about a regular
/// key that ever leaves the event tap: the key code itself is discarded.
public enum KeyClass: String, Codable, Sendable, CaseIterable {
    case letter
    case punctuation
    case digit
    case space
    case enter
    case tab
    case backspace
    case forwardDelete
    case arrow
    case navigation
    case function
    case escape
    case shortcut
    case other

    /// Keys whose output depends on the active layout (Hebrew vs. English).
    public var isLayoutDependent: Bool {
        self == .letter || self == .punctuation
    }

    /// Keys that type text: layout keys plus digits and space.
    public var isTyping: Bool {
        isLayoutDependent || self == .digit || self == .space
    }

    /// Classifies a macOS virtual key code (ANSI layout, see `Events.h`).
    /// A key pressed with Command or Control is a shortcut, not text.
    public static func classify(keyCode: UInt16, commandOrControl: Bool) -> KeyClass {
        if commandOrControl { return .shortcut }
        if letterCodes.contains(keyCode) { return .letter }
        if punctuationCodes.contains(keyCode) { return .punctuation }
        if digitCodes.contains(keyCode) { return .digit }
        if arrowCodes.contains(keyCode) { return .arrow }
        if navigationCodes.contains(keyCode) { return .navigation }
        if functionCodes.contains(keyCode) { return .function }
        switch keyCode {
        case 49: return .space
        case 36, 76: return .enter
        case 48: return .tab
        case 51: return .backspace
        case 117: return .forwardDelete
        case 53: return .escape
        default: return .other
        }
    }

    private static let letterCodes: Set<UInt16> = [
        0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 14, 15, 16, 17,
        31, 32, 34, 35, 37, 38, 40, 45, 46,
    ]
    // In the Hebrew layout most of these produce letters (e.g. ',' -> ת).
    private static let punctuationCodes: Set<UInt16> = [10, 24, 27, 30, 33, 39, 41, 42, 43, 44, 47, 50]
    private static let digitCodes: Set<UInt16> = [18, 19, 20, 21, 22, 23, 25, 26, 28, 29]
    private static let arrowCodes: Set<UInt16> = [123, 124, 125, 126]
    private static let navigationCodes: Set<UInt16> = [115, 116, 119, 121]
    private static let functionCodes: Set<UInt16> = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
    ]
}
