import AppKit
import Carbon

/// Presses keys the way a keyboard does, below FnFix's event tap.
@MainActor
enum Keyboard {
    static let fn: CGKeyCode = 63
    static let shift: CGKeyCode = 56
    static let control: CGKeyCode = 59
    static let space: CGKeyCode = 49
    /// The keys A, S and D.
    static let word: [CGKeyCode] = [0, 1, 2]
    private static let source = CGEventSource(stateID: .hidSystemState)

    /// Keys only ever go to the test's own window: if another is in front, the
    /// trial is dropped and tried again later.
    static func send(_ key: CGKeyCode, down: Bool, fnHeld: Bool = false) throws {
        try send(key, down: down, flags: fnHeld ? .maskSecondaryFn : [])
    }

    static func send(_ key: CGKeyCode, down: Bool, flags: CGEventFlags) throws {
        guard NSApp.isActive, NSApp.keyWindow != nil else { throw TestError.lostFocus }
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else {
            throw TestError.noEvent
        }
        if [fn, shift, control].contains(key) { event.type = .flagsChanged }
        event.flags = flags
        event.post(tap: .cghidEventTap)
    }

    static func type(_ keys: [CGKeyCode], gapMs: Int = 40) async throws {
        for key in keys {
            try send(key, down: true)
            try await pause(25)
            try send(key, down: false)
            try await pause(gapMs)
        }
    }

    static func pause(_ ms: Int) async throws { try await Task.sleep(for: .milliseconds(ms)) }
}

enum TestError: Error { case lostFocus, noEvent, needsTwoLanguages, notRunning(String), windowStuck(String) }

@MainActor
enum Layout {
    static func currentID() -> String {
        TISCopyCurrentKeyboardInputSource().map { id($0.takeRetainedValue()) } ?? ""
    }

    static func all() -> [String] {
        let filter = [
            kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as String,
            kTISPropertyInputSourceIsSelectCapable as String: true,
        ] as CFDictionary
        let list = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource] ?? []
        return list.map(id)
    }

    static func select(_ wanted: String) {
        let filter = [kTISPropertyInputSourceID as String: wanted] as CFDictionary
        let list = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource] ?? []
        if let source = list.first { TISSelectInputSource(source) }
    }

    /// What the test word looks like in each layout.
    static func word(in id: String) -> String? {
        if id.hasSuffix(".ABC") || id.hasSuffix(".US") { return "asd" }
        if id.hasSuffix(".Hebrew") { return "שדג" }
        return nil
    }

    private static func id(_ source: TISInputSource) -> String {
        guard let pointer = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return "" }
        return Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String
    }
}
