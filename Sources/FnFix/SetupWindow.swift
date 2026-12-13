import AppKit

/// A guided setup: one step at a time, each with one button, in English or
/// Hebrew. It advances by itself once macOS reports the permission granted.
/// macOS does not let an app grant itself these permissions, so the user
/// flips one switch per step.
@MainActor
final class SetupWindow: NSObject, NSWindowDelegate {
    enum Step: Int {
        case inputMonitoring, accessibility, done
    }

    enum Language: String {
        case english, hebrew
    }

    private static let languageKey = "setupLanguage"

    private var window: NSWindow?
    private var timer: Timer?
    private var shownStep: Step?
    private var requested: Set<Step> = []
    private let onTick: () -> Void

    private let languagePicker = NSSegmentedControl(labels: ["English", "עברית"], trackingMode: .selectOne,
                                                    target: nil, action: nil)
    private let progress = NSTextField(labelWithString: "")
    private let titleLabel = NSTextField(wrappingLabelWithString: "")
    private let bodyLabel = NSTextField(wrappingLabelWithString: "")
    private let button = NSButton(title: "", target: nil, action: nil)
    private let helpLink = NSButton(title: "", target: nil, action: nil)

    private var language: Language {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: Self.languageKey)
            render(step: currentStep)
        }
    }

    init(onTick: @escaping () -> Void) {
        self.onTick = onTick
        if let saved = UserDefaults.standard.string(forKey: Self.languageKey), let lang = Language(rawValue: saved) {
            language = lang
        } else {
            let hebrew = Locale.preferredLanguages.first?.hasPrefix("he") ?? false
            language = hebrew ? .hebrew : .english
        }
        super.init()
    }

    var currentStep: Step {
        if !CGPreflightListenEventAccess() { return .inputMonitoring }
        if !CGPreflightPostEventAccess() { return .accessibility }
        return .done
    }

    func show() {
        if window == nil { build() }
        render(step: currentStep)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
                MainActor.assumeIsolated { self.tick() }
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        onTick()
        let step = currentStep
        if step != shownStep { render(step: step) }
    }

    // MARK: - Layout

    private func build() {
        languagePicker.target = self
        languagePicker.action = #selector(languageChanged)

        progress.textColor = .secondaryLabelColor
        progress.font = .systemFont(ofSize: 12, weight: .medium)
        titleLabel.font = .systemFont(ofSize: 20, weight: .semibold)
        titleLabel.preferredMaxLayoutWidth = 380
        bodyLabel.font = .systemFont(ofSize: 14)
        bodyLabel.textColor = .secondaryLabelColor
        bodyLabel.preferredMaxLayoutWidth = 380

        button.target = self
        button.action = #selector(primaryPressed)
        button.bezelStyle = .push
        button.controlSize = .large
        button.keyEquivalent = "\r"

        helpLink.target = self
        helpLink.action = #selector(revealApp)
        helpLink.isBordered = false
        helpLink.contentTintColor = .linkColor
        helpLink.font = .systemFont(ofSize: 12)

        let top = NSStackView(views: [progress, NSView(), languagePicker])
        top.orientation = .horizontal

        let stack = NSStackView(views: [top, titleLabel, bodyLabel, button, helpLink])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.setCustomSpacing(22, after: bodyLabel)
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 22, bottom: 20, right: 22)
        top.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -44).isActive = true

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 430, height: 250),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "FnFix"
        window.contentView = stack
        window.isReleasedWhenClosed = false
        window.delegate = self
        // Stay above System Settings and away from the center, where macOS
        // shows its own permission dialogs.
        window.level = .floating
        if let screen = NSScreen.main?.visibleFrame {
            window.setFrameTopLeftPoint(NSPoint(x: screen.maxX - 450, y: screen.maxY - 20))
        }
        self.window = window
    }

    private func render(step: Step) {
        shownStep = step
        guard window != nil else { return }
        let text = Self.text(step, language)
        languagePicker.selectedSegment = language == .hebrew ? 1 : 0
        progress.stringValue = text.progress
        titleLabel.stringValue = text.title
        bodyLabel.stringValue = text.body
        button.title = text.button
        helpLink.title = text.help
        helpLink.isHidden = text.help.isEmpty

        let alignment: NSTextAlignment = language == .hebrew ? .right : .left
        for label in [titleLabel, bodyLabel] {
            label.alignment = alignment
            label.baseWritingDirection = language == .hebrew ? .rightToLeft : .leftToRight
        }
        window?.contentView?.userInterfaceLayoutDirection = language == .hebrew ? .rightToLeft : .leftToRight
        window?.layoutIfNeeded()
    }

    // MARK: - Actions

    @objc private func languageChanged() {
        language = languagePicker.selectedSegment == 1 ? .hebrew : .english
    }

    @objc private func primaryPressed() {
        let step = currentStep
        switch step {
        case .inputMonitoring:
            // First press: macOS adds FnFix to the list and offers to open
            // Settings. Later presses (e.g. after "Deny"): open Settings directly.
            if requested.insert(step).inserted {
                _ = CGRequestListenEventAccess()
            } else {
                Self.openPrivacy("Privacy_ListenEvent")
            }
        case .accessibility:
            if requested.insert(step).inserted {
                _ = CGRequestPostEventAccess()
            } else {
                Self.openPrivacy("Privacy_Accessibility")
            }
        case .done:
            window?.close()
        }
    }

    @objc private func revealApp() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    private static func openPrivacy(_ anchor: String) {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!
        NSWorkspace.shared.open(url)
    }

    // MARK: - Text

    private struct Text {
        let progress, title, body, button, help: String
    }

    private static func text(_ step: Step, _ lang: Language) -> Text {
        switch (step, lang) {
        case (.inputMonitoring, .english):
            return Text(progress: "Step 1 of 2",
                        title: "Let FnFix see the fn key",
                        body: "Click Allow, then turn on FnFix in System Settings.\nIf macOS asks to reopen FnFix, click Quit & Reopen.",
                        button: "Allow",
                        help: "FnFix isn't in the list? Show it in Finder and drag it in.")
        case (.inputMonitoring, .hebrew):
            return Text(progress: "שלב 1 מתוך 2",
                        title: "לאפשר ל-FnFix לראות את מקש ה-fn",
                        body: "לחץ אישור, ואז הדלק את FnFix בהגדרות המערכת.\nאם macOS מבקש לפתוח מחדש את FnFix, לחץ ״צא ופתח מחדש״.",
                        button: "אישור",
                        help: "FnFix לא ברשימה? הצג אותו ב-Finder וגרור אותו אליה.")
        case (.accessibility, .english):
            return Text(progress: "Step 2 of 2",
                        title: "Let FnFix type in the new language",
                        body: "Click Allow, then turn on FnFix in System Settings.",
                        button: "Allow",
                        help: "FnFix isn't in the list? Show it in Finder and drag it in.")
        case (.accessibility, .hebrew):
            return Text(progress: "שלב 2 מתוך 2",
                        title: "לאפשר ל-FnFix להקליד בשפה החדשה",
                        body: "לחץ אישור, ואז הדלק את FnFix בהגדרות המערכת.",
                        button: "אישור",
                        help: "FnFix לא ברשימה? הצג אותו ב-Finder וגרור אותו אליה.")
        case (.done, .english):
            return Text(progress: "Done",
                        title: "FnFix is ready",
                        body: "Press fn to switch language. FnFix lives in the menu bar (⌨︎) and starts with your Mac.",
                        button: "Close",
                        help: "")
        case (.done, .hebrew):
            return Text(progress: "סיום",
                        title: "FnFix מוכן",
                        body: "לחץ על fn כדי להחליף שפה. FnFix נמצא בשורת התפריטים למעלה (⌨︎) ונפתח עם המחשב.",
                        button: "סגירה",
                        help: "")
        }
    }
}
