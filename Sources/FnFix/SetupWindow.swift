import AppKit

/// A guided setup: one step at a time, each with one button, in English or
/// Hebrew. It advances by itself once macOS reports the permission granted.
/// macOS does not let an app grant itself these permissions, so the user
/// flips one switch per step.
@MainActor
final class SetupWindow: NSObject, NSWindowDelegate {
    enum Step: Int {
        case inputMonitoring, accessibility, restart, done
        /// Opened from the menu once FnFix works: explains how to use it.
        case howTo

        /// Has the field for trying fn.
        var canTry: Bool { self == .done || self == .howTo }
    }

    enum Language: String {
        case english, hebrew
    }

    private static let languageKey = "setupLanguage"
    private static let width: CGFloat = 440

    private var window: NSWindow?
    private var timer: Timer?
    private var shownStep: Step?
    private var requested: Set<Step> = []
    private let onTick: () -> Void
    private let isRunning: () -> Bool
    static let completedKey = "setupCompleted"

    private let languagePicker = NSSegmentedControl(labels: ["English", "עברית"], trackingMode: .selectOne,
                                                    target: nil, action: nil)
    private let progress = NSTextField(labelWithString: "")
    private let titleLabel = NSTextField(wrappingLabelWithString: "")
    private let bodyLabel = NSTextField(wrappingLabelWithString: "")
    private let button = NSButton(title: "", target: nil, action: nil)
    private let helpLink = NSButton(title: "", target: nil, action: nil)
    /// On the last step: a place to try fn right away.
    private let tryField = NSTextField()
    private let note = NSTextField(wrappingLabelWithString: "")
    private var header: NSView?
    var onLanguageChange: (() -> Void)?
    private var showsHowTo = false
    /// Whether fn + letter switches the language (it can be turned off).
    var lettersSwitch: () -> Bool = { true }
    #if DEBUG
    var snapshotDone = false
    #endif

    var language: Language {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: Self.languageKey)
            render(step: currentStep)
            onLanguageChange?()
        }
    }

    init(isRunning: @escaping () -> Bool, onTick: @escaping () -> Void) {
        self.isRunning = isRunning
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
        #if DEBUG
        if snapshotDone { return showsHowTo ? .howTo : .done }
        #endif
        if !CGPreflightListenEventAccess() { return .inputMonitoring }
        // The Accessibility switch is what the user turns on; either check
        // can lag behind it, so accept whichever reports it first.
        if !(CGPreflightPostEventAccess() || AXIsProcessTrusted()) { return .accessibility }
        // Both granted, but macOS sometimes applies them only after a restart.
        if !isRunning() { return .restart }
        return showsHowTo ? .howTo : .done
    }

    func show(howTo: Bool = false) {
        showsHowTo = howTo
        if window == nil { build() }
        render(step: currentStep)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        if shownStep?.canTry == true { window?.makeFirstResponder(tryField) }
        if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
                MainActor.assumeIsolated { self.tick() }
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
        tryField.stringValue = ""
        // Closing the last step in any way finishes setup.
        if shownStep == .done { UserDefaults.standard.set(true, forKey: Self.completedKey) }
    }

    private func tick() {
        onTick()
        let step = currentStep
        if step != shownStep {
            render(step: step)
            if step.canTry { window?.makeFirstResponder(tryField) }
        }
    }

    // MARK: - Layout

    private func build() {
        languagePicker.target = self
        languagePicker.action = #selector(languageChanged)

        progress.textColor = .secondaryLabelColor
        progress.font = .systemFont(ofSize: 12, weight: .medium)
        titleLabel.font = .systemFont(ofSize: 20, weight: .semibold)
        bodyLabel.font = .systemFont(ofSize: 14)
        bodyLabel.textColor = .secondaryLabelColor

        button.target = self
        button.action = #selector(primaryPressed)
        button.bezelStyle = .push
        button.controlSize = .large

        tryField.font = .systemFont(ofSize: 16)
        tryField.controlSize = .large
        tryField.bezelStyle = .roundedBezel
        note.textColor = .secondaryLabelColor
        note.font = .systemFont(ofSize: 12)

        helpLink.target = self
        helpLink.action = #selector(revealApp)
        helpLink.isBordered = false
        helpLink.contentTintColor = .linkColor
        helpLink.font = .systemFont(ofSize: 12)

        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.widthAnchor.constraint(equalToConstant: 26).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 26).isActive = true
        let name = NSTextField(labelWithString: "FnFix")
        name.font = .systemFont(ofSize: 15, weight: .semibold)
        let top = NSStackView(views: [icon, name, NSView(), languagePicker])
        top.orientation = .horizontal
        top.spacing = 8
        // The header keeps its left-to-right order in both languages.
        header = top

        let stack = NSStackView(views: [top, progress, titleLabel, bodyLabel, tryField, note, button, helpLink])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.setCustomSpacing(22, after: bodyLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false

        // Pin everything to a fixed-width container so long (or right-to-left)
        // text wraps inside the window instead of running past its edge.
        let container = NSView()
        container.addSubview(stack)
        let inset: CGFloat = 22
        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: Self.width),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: inset),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -inset),
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 18),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -20),
        ])
        stack.setCustomSpacing(18, after: top)
        stack.setCustomSpacing(4, after: progress)
        for view in [top, progress, titleLabel, bodyLabel, tryField, note, helpLink] {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        for label in [titleLabel, bodyLabel, note] {
            label.preferredMaxLayoutWidth = Self.width - 2 * inset
            label.setContentCompressionResistancePriority(.required, for: .vertical)
        }

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 250),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "FnFix"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.contentView = container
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
        let text = step == .howTo ? Self.howTo(language, letters: lettersSwitch()) : Self.text(step, language)
        languagePicker.selectedSegment = language == .hebrew ? 1 : 0
        progress.stringValue = text.progress
        titleLabel.stringValue = text.title
        bodyLabel.stringValue = text.body
        button.title = text.button
        helpLink.isHidden = text.help.isEmpty
        tryField.isHidden = !step.canTry
        note.isHidden = !step.canTry
        note.stringValue = step == .howTo
            ? Self.howToNote(language)
            : Self.note(language, firstTime: !UserDefaults.standard.bool(forKey: Self.completedKey))
        // On the last step Return belongs to the text being tried, not the button.
        button.keyEquivalent = step.canTry ? "" : "\r"

        let rtl = language == .hebrew
        let alignment: NSTextAlignment = rtl ? .right : .left
        for label in [titleLabel, bodyLabel, note] {
            label.alignment = alignment
            label.baseWritingDirection = rtl ? .rightToLeft : .leftToRight
        }
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.baseWritingDirection = rtl ? .rightToLeft : .leftToRight
        helpLink.attributedTitle = NSAttributedString(string: text.help, attributes: [
            .paragraphStyle: style,
            .foregroundColor: NSColor.linkColor,
            .font: NSFont.systemFont(ofSize: 12),
        ])
        func setDirection(_ view: NSView) {
            view.userInterfaceLayoutDirection = rtl ? .rightToLeft : .leftToRight
            view.subviews.forEach(setDirection)
        }
        if let content = window?.contentView { setDirection(content) }
        header?.userInterfaceLayoutDirection = .leftToRight
        progress.alignment = alignment
        window?.layoutIfNeeded()
        if let window, let content = window.contentView {
            // Grow or shrink the window to fit the text of this step.
            let height = content.fittingSize.height
            var frame = window.frame
            let newHeight = window.frameRect(forContentRect: NSRect(x: 0, y: 0, width: Self.width, height: height)).height
            frame.origin.y += frame.height - newHeight
            frame.size.height = newHeight
            window.setFrame(frame, display: true)
        }
    }

    // MARK: - Actions

    #if DEBUG
    /// Debug builds only: prints a PNG of the window as base64, for layout checks.
    func snapshotBase64(hebrew: Bool, howTo: Bool) -> String? {
        show(howTo: howTo)
        window?.appearance = NSAppearance(named: .aqua)
        language = hebrew ? .hebrew : .english
        guard let view = window?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)
        else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.white.setFill()
        view.bounds.fill()
        NSGraphicsContext.restoreGraphicsState()
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep.representation(using: .png, properties: [:])?.base64EncodedString()
    }
    #endif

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
        case .restart:
            Self.relaunch()
        case .done, .howTo:
            window?.close()
        }
    }

    @objc private func revealApp() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    private static func relaunch() {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    private static func openPrivacy(_ anchor: String) {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!
        NSWorkspace.shared.open(url)
    }

    // MARK: - Text

    private struct Text {
        let progress, title, body, button, help: String
    }

    private static func note(_ lang: Language, firstTime: Bool) -> String {
        switch lang {
        case .english:
            return "FnFix is in the menu bar at the top (globe with a check mark) and opens with your Mac."
                + (firstTime ? "\nYou can close the install window and delete FnFix.dmg from Downloads." : "")
        case .hebrew:
            return "FnFix נמצאת בשורת התפריטים למעלה (גלובוס עם וי) ונפתחת לבד עם המק."
                + (firstTime ? "\nאפשר לסגור את חלון ההתקנה ולמחוק את FnFix.dmg מתיקיית ההורדות." : "")
        }
    }

    private static func howTo(_ lang: Language, letters: Bool) -> Text {
        switch lang {
        case .english:
            return Text(progress: "Help",
                        title: "How to use FnFix",
                        body: "1. Press fn/🌐 once, as you always do.\n"
                            + "2. Start typing right away. No need to wait or press again.\n"
                            + "3. If your Mac is slow, the letters wait a moment and then appear in the right language.\n\n"
                            + (letters ? "Tip: you can also hold fn and press a letter. The language changes, and the letter is typed in the new language.\n\n" : "")
                            + "Try it here:",
                        button: "Close",
                        help: "")
        case .hebrew:
            return Text(progress: "עזרה",
                        title: "איך משתמשים ב-FnFix",
                        body: "1. לוחצים על fn/🌐 פעם אחת, כמו תמיד.\n"
                            + "2. מתחילים לכתוב מיד. אין צורך לחכות או ללחוץ שוב.\n"
                            + "3. אם המק איטי, האותיות יחכו רגע ואז יופיעו בשפה הנכונה.\n\n"
                            + (letters ? "טיפ: אפשר גם להחזיק fn וללחוץ על אות. השפה תתחלף, והאות תיכתב בשפה החדשה.\n\n" : "")
                            + "נסו כאן:",
                        button: "סגירה",
                        help: "")
        }
    }

    private static func howToNote(_ lang: Language) -> String {
        switch lang {
        case .english: "To update FnFix, report a problem or turn it off, click the globe with the check mark at the top of the screen."
        case .hebrew: "לעדכון, לדיווח על בעיה או לכיבוי: לוחצים על הגלובוס עם הווי בשורת התפריטים למעלה."
        }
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
                        body: "לחצו על ״אישור״, ואז הדליקו את FnFix בהגדרות המערכת.\nאם macOS מבקש לפתוח מחדש את FnFix, לחצו על ״סיום ופתיחה מחדש״.",
                        button: "אישור",
                        help: "FnFix לא ברשימה? הציגו אותה ב-Finder וגררו אותה אליה.")
        case (.accessibility, .english):
            return Text(progress: "Step 2 of 2",
                        title: "Let FnFix type in the new language",
                        body: "Click Allow, then turn on FnFix in System Settings.",
                        button: "Allow",
                        help: "FnFix isn't in the list? Show it in Finder and drag it in.")
        case (.accessibility, .hebrew):
            return Text(progress: "שלב 2 מתוך 2",
                        title: "לאפשר ל-FnFix להקליד בשפה החדשה",
                        body: "לחצו על ״אישור״, ואז הדליקו את FnFix בהגדרות המערכת.",
                        button: "אישור",
                        help: "FnFix לא ברשימה? הציגו אותה ב-Finder וגררו אותה אליה.")
        case (.restart, .english):
            return Text(progress: "Almost done",
                        title: "Restart FnFix",
                        body: "macOS turns on the new permissions after FnFix restarts.",
                        button: "Restart FnFix",
                        help: "")
        case (.restart, .hebrew):
            return Text(progress: "כמעט סיום",
                        title: "הפעילו מחדש את FnFix",
                        body: "macOS מפעיל את ההרשאות החדשות אחרי ש-FnFix נפתחת מחדש.",
                        button: "הפעלה מחדש",
                        help: "")
        case (.done, .english), (.howTo, .english):
            return Text(progress: "Done",
                        title: "FnFix is ready",
                        body: "Press fn and try typing here:",
                        button: "Close",
                        help: "")
        case (.done, .hebrew), (.howTo, .hebrew):
            return Text(progress: "סיום",
                        title: "FnFix מוכנה",
                        body: "לחצו fn ונסו לכתוב כאן:",
                        button: "סגירה",
                        help: "")
        }
    }
}
