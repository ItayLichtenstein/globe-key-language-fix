import AppKit
import GlobeMeterCore

/// Services menu item "Convert Hebrew ⇄ English": the user selects text typed
/// with the wrong layout, and gets back what they meant. macOS hands FnFix
/// only the selected text, and only when the user picks the item; FnFix
/// converts it in memory and hands it straight back. Nothing is kept.
@MainActor
final class ConvertService: NSObject {
    @objc func convertLanguage(_ pasteboard: NSPasteboard, userData: String?,
                               error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let text = pasteboard.string(forType: .string), !text.isEmpty else {
            error.pointee = "No text was selected." as NSString
            return
        }
        pasteboard.clearContents()
        pasteboard.setString(LayoutConverter.convert(text), forType: .string)
    }
}
