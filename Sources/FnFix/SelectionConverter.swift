import AppKit
import Carbon
import GlobeMeterCore

/// Converts selected text typed with the wrong layout, in any app: fn+Shift,
/// or the menu item. It copies the selection (Command-C), converts it,
/// pastes the result (Command-V), then puts back what was on the clipboard
/// before and switches to the language the text was meant for.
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
        pasteboard.clearContents()
        let before = pasteboard.changeCount
        Self.press(key: 8)  // Command-C
        waitForCopy(since: before, startedAt: Date()) { [self] copied in
            guard let copied,
                  let result = LayoutConverter.convert(copied, layouts: Self.installedLayouts(),
                                                       recent: recentLayouts()) else {
                Self.restore(saved, to: pasteboard)
                busy = false
                return
            }
            pasteboard.clearContents()
            let item = NSPasteboardItem()
            item.setString(result.text, forType: .string)
            item.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
            pasteboard.writeObjects([item])
            Self.press(key: 9)  // Command-V
            switchTo(result.target.id)
            // The app reads the clipboard when it handles the paste.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
                Self.restore(saved, to: pasteboard)
                busy = false
            }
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
        } else if Date().timeIntervalSince(startedAt) > 0.5 {
            then(nil)  // Nothing was selected, or the app does not copy.
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { [self] in
                waitForCopy(since: count, startedAt: startedAt, then: then)
            }
        }
    }

    private static func press(key: CGKeyCode) {
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { continue }
            event.flags = .maskCommand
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
