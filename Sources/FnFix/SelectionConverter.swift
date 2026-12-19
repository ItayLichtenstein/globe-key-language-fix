import AppKit
import Carbon
import GlobeMeterCore

/// Converts text typed with the wrong layout, in any app: fn+Shift, or the
/// menu item. It copies the selection (Command-C), converts it, pastes the
/// result (Command-V), then puts back what was on the clipboard before and
/// switches to the language the text was meant for. With nothing selected,
/// it selects back from the cursor to where the language changes (at most
/// to the start of the line) and converts that.
///
/// The clipboard's earlier contents are kept in memory for about half a
/// second and put back unchanged. The converted text is marked as transient,
/// so clipboard history apps do not record it. Nothing is written to disk.
@MainActor
final class SelectionConverter {
    /// Most recently used layouts first, and a way to switch to one.
    var recentLayouts: () -> [String] = { [] }
    var switchTo: (String) -> Void = { _ in }
    private var busy = false

    func convertSelection() {
        guard !busy else { return }
        busy = true
        let pasteboard = NSPasteboard.general
        let saved = Self.contents(of: pasteboard)
        let layouts = Self.installedLayouts()
        let done: @MainActor () -> Void = { [self] in
            Self.restore(saved, to: pasteboard)
            busy = false
        }
        copy { [self] selected in
            if let selected {
                replaceSelection(with: selected, layouts: layouts, then: done)
                return
            }
            // Nothing selected: select back to the start of the line, then
            // keep only the end that was typed in one language. In a
            // right-to-left line (Hebrew) "back" is the right arrow.
            selectToLineStart(rightToLeft: false) { [self] line, _ in
                guard let line else { return done() }
                // Paste the whole selection back: the start unchanged, the end
                // converted. Arrow keys cannot select just the end reliably
                // when Hebrew and English share a line.
                let length = LayoutConverter.lengthOfLastRun(in: line, among: layouts)
                let start = String(line.dropLast(length))
                let result = LayoutConverter.convert(String(line.suffix(length)), layouts: layouts,
                                                     recent: recentLayouts())
                paste(start + (result?.text ?? String(line.suffix(length))), switchingTo: result?.target.id,
                      then: done)
            }
        }
    }

    /// Selects from the cursor to the start of the line and copies it. Tries
    /// Shift-Command-Left first; if that copies nothing, the line runs right
    /// to left, so Shift-Command-Right.
    private func selectToLineStart(rightToLeft: Bool, then: @escaping (String?, Bool) -> Void) {
        Self.press(key: rightToLeft ? Self.rightArrow : Self.leftArrow, flags: [.maskShift, .maskCommand])
        after(0.05) { [self] in
            copy { [self] line in
                if line == nil, !rightToLeft {
                    selectToLineStart(rightToLeft: true, then: then)
                } else {
                    then(line, rightToLeft)
                }
            }
        }
    }

    private static let leftArrow: CGKeyCode = 123
    private static let rightArrow: CGKeyCode = 124

    /// Pastes the converted text over the selection, which holds `text`.
    private func replaceSelection(with text: String, layouts: [KeyLayout], then done: @escaping @MainActor () -> Void) {
        guard let result = LayoutConverter.convert(text, layouts: layouts, recent: recentLayouts()) else {
            return done()
        }
        paste(result.text, switchingTo: result.target.id, then: done)
    }

    private func paste(_ text: String, switchingTo target: String?, then done: @escaping @MainActor () -> Void) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        pasteboard.writeObjects([item])
        Self.press(key: 9, flags: .maskCommand)  // Command-V
        if let target { switchTo(target) }
        // The app reads the clipboard when it handles the paste.
        after(0.5, done)
    }

    /// Command-C, then the copied text, or nil if nothing was copied.
    private func copy(then: @escaping (String?) -> Void) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let before = pasteboard.changeCount
        Self.press(key: 8, flags: .maskCommand)
        waitForCopy(since: before, startedAt: Date(), then: then)
    }

    private func after(_ seconds: Double, _ work: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            work()
        }
    }

    /// Text converted by the Services menu item (no copy or paste needed).
    static func convert(_ text: String, recent: [String]) -> (text: String, target: String)? {
        LayoutConverter.convert(text, layouts: installedLayouts(), recent: recent)
            .map { ($0.text, $0.target.id) }
    }

    private func waitForCopy(since count: Int, startedAt: Date, then: @escaping (String?) -> Void) {
        let pasteboard = NSPasteboard.general
        if pasteboard.changeCount != count {
            then(pasteboard.string(forType: .string))
        } else if Date().timeIntervalSince(startedAt) > 0.3 {
            then(nil)  // Nothing was selected, or the app does not copy.
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { [self] in
                waitForCopy(since: count, startedAt: startedAt, then: then)
            }
        }
    }

    private static func press(key: CGKeyCode, flags: CGEventFlags = []) {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { continue }
            event.flags = flags
            event.setIntegerValueField(.eventSourceUserData, value: Switcher.marker)
            event.post(tap: .cgSessionEventTap)
        }
    }

    private static func contents(of pasteboard: NSPasteboard) -> [[(NSPasteboard.PasteboardType, Data)]] {
        (pasteboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in item.data(forType: type).map { (type, $0) } }
        }
    }

    private static func restore(_ saved: [[(NSPasteboard.PasteboardType, Data)]], to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        let items = saved.map { entries in
            let item = NSPasteboardItem()
            for (type, data) in entries { item.setData(data, forType: type) }
            return item
        }
        if !items.isEmpty { pasteboard.writeObjects(items) }
    }

    /// What each key types in every keyboard layout installed on this Mac.
    static func installedLayouts() -> [KeyLayout] {
        Switcher.keyboardSources().compactMap { source in
            guard let idPointer = TISGetInputSourceProperty(source, kTISPropertyInputSourceID),
                  let dataPointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
            else { return nil }
            let id = Unmanaged<CFString>.fromOpaque(idPointer).takeUnretainedValue() as String
            let data = Unmanaged<CFData>.fromOpaque(dataPointer).takeUnretainedValue() as Data
            var characters: [KeyPress: Character] = [:]
            data.withUnsafeBytes { raw in
                guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return }
                for code in UInt16(0)...50 {
                    for shift in [false, true] {
                        var deadKeys: UInt32 = 0
                        var length = 0
                        var chars = [UniChar](repeating: 0, count: 4)
                        let status = UCKeyTranslate(
                            layout, code, UInt16(kUCKeyActionDown), shift ? UInt32(shiftKey >> 8) : 0,
                            UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit),
                            &deadKeys, chars.count, &length, &chars)
                        guard status == noErr, length == 1,
                              let scalar = Unicode.Scalar(chars[0]), scalar.value >= 0x20, scalar.value != 0x7F
                        else { continue }
                        characters[KeyPress(code: code, shift: shift)] = Character(scalar)
                    }
                }
            }
            return characters.isEmpty ? nil : KeyLayout(id: id, characters: characters)
        }
    }
}
