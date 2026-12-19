import AppKit

/// Services menu item "Convert to the Right Language": the user selects text typed
/// with the wrong layout, and gets back what they meant. macOS hands FnFix
/// only the selected text, and only when the user picks the item; FnFix
/// converts it in memory and hands it straight back. Nothing is kept.
@MainActor
final class ConvertService: NSObject {
    var recentLayouts: () -> [String] = { [] }
    var switchTo: (String) -> Void = { _ in }

    @objc func convertLanguage(_ pasteboard: NSPasteboard, userData: String?,
                               error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let text = pasteboard.string(forType: .string),
              let result = SelectionConverter.convert(text, recent: recentLayouts()) else {
            error.pointee = "Nothing to convert." as NSString
            return
        }
        pasteboard.clearContents()
        pasteboard.setString(result.text, forType: .string)
        switchTo(result.target)
    }
}
