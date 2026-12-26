import AppKit
import GlobeMeterCore
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let lettersKey = "typesLettersInNewLanguage"
    private static let launchedBeforeKey = "launchedBefore"
    private static let countsKey = "switchCounts"
    private static let countsSinceKey = "switchCountsSince"

    let switcher = Switcher()
    private let selectionConverter = SelectionConverter()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

    /// Thin globe with an outlined check badge cut into its lower right.
    static let menuBarIcon: NSImage = {
        let pt: CGFloat = 18
        let image = NSImage(size: NSSize(width: pt, height: pt), flipped: false) { _ in
            let globe = NSImage(systemSymbolName: "globe", accessibilityDescription: nil)!
                .withSymbolConfiguration(.init(pointSize: pt * 0.86, weight: .ultraLight))!
            globe.draw(in: NSRect(x: 0, y: pt - globe.size.height, width: globe.size.width, height: globe.size.height))
            let d = pt * 0.62
            let badge = NSRect(x: pt - d, y: 0, width: d, height: d)
            // Clear the globe lines under the badge so the check stays readable.
            NSGraphicsContext.current!.compositingOperation = .clear
            NSBezierPath(ovalIn: badge.insetBy(dx: d * 0.06, dy: d * 0.06)).fill()
            NSGraphicsContext.current!.compositingOperation = .sourceOver
            NSImage(systemSymbolName: "checkmark.circle", accessibilityDescription: nil)!
                .withSymbolConfiguration(.init(pointSize: d, weight: .regular))!
                .draw(in: badge)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "FnFix"
        return image
    }()
    private lazy var setup = SetupWindow(isRunning: { [weak self] in self?.switcher.isRunning ?? false },
                                         onTick: { [weak self] in self?.tryStart() })
    private var retry: Timer?
    private var countsSave: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if let lang = ProcessInfo.processInfo.environment["FNFIX_SNAPSHOT"] {
            let step = ProcessInfo.processInfo.environment["FNFIX_STEP"]
            setup.snapshotDone = step == "done" || step == "howto"
            print(setup.snapshotBase64(hebrew: lang == "he", howTo: step == "howto") ?? "")
            let menu = NSMenu()
            menuNeedsUpdate(menu)
            menuNeedsUpdate(menu)  // opening it again must not add anything
            for entry in menu.items {
                print("#", entry.isSeparatorItem ? "---" : entry.title, entry.state == .on ? "[on]" : "")
                for sub in entry.submenu?.items ?? [] {
                    print("#    ", sub.isSeparatorItem ? "---" : sub.title, sub.state == .on ? "[on]" : "")
                }
            }
            exit(0)
        }
        if ProcessInfo.processInfo.environment["FNFIX_REPORT"] != nil {
            print(report())
            print(problemFormURL()?.absoluteString ?? "")
            exit(0)
        }
        #endif
        UserDefaults.standard.register(defaults: [Self.lettersKey: true])
        switcher.typesLettersInNewLanguage = UserDefaults.standard.bool(forKey: Self.lettersKey)
        setup.lettersSwitch = { [weak self] in self?.switcher.typesLettersInNewLanguage ?? true }
        loadCounts()
        switcher.onChange = { [weak self] in self?.switcherChanged() }
        selectionConverter.recentLayouts = { [weak self] in self?.switcher.recentLayouts ?? [] }
        selectionConverter.switchTo = { [weak self] in self?.switcher.switchTo($0) }
        switcher.onConvertShortcut = { [weak self] in self?.selectionConverter.convertSelection() }

        // Open at login is on by default; the menu can turn it off.
        if !UserDefaults.standard.bool(forKey: Self.launchedBeforeKey) {
            UserDefaults.standard.set(true, forKey: Self.launchedBeforeKey)
            try? SMAppService.mainApp.register()
        }

        tryStart()
        // Show setup until it has been completed once (including its final
        // "ready" screen after a restart).
        if !switcher.isRunning || !UserDefaults.standard.bool(forKey: SetupWindow.completedKey) {
            setup.show()  // FnFix asks macOS for permissions only from this window.
        }
        if !switcher.isRunning {
            retry = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
                MainActor.assumeIsolated { self.tryStart() }
            }
        }
        showMenuBarItem()
    }

    private func tryStart() {
        // Creating the tap without permission makes macOS show its own dialog;
        // wait until the setup window has walked the user through it.
        guard !switcher.isRunning, CGPreflightListenEventAccess(),
              CGPreflightPostEventAccess() || AXIsProcessTrusted(),
              switcher.start() else { return }
        retry?.invalidate()
        retry = nil
    }

    // MARK: - Report

    /// The counts are kept across restarts, per version, so a report covers
    /// days of use. They are the only thing saved besides settings.
    private func loadCounts() {
        let defaults = UserDefaults.standard
        if defaults.string(forKey: "switchCountsVersion") == Self.version,
           let data = defaults.data(forKey: Self.countsKey),
           let counts = try? JSONDecoder().decode(SwitchCounts.self, from: data) {
            switcher.counts = counts
        } else {
            defaults.set(Self.version, forKey: "switchCountsVersion")
            defaults.set(Date(), forKey: Self.countsSinceKey)
            defaults.removeObject(forKey: Self.countsKey)
        }
    }

    private func saveCounts() {
        UserDefaults.standard.set(try? JSONEncoder().encode(switcher.counts), forKey: Self.countsKey)
    }

    /// Plain text for the user to share if they choose to.
    private func report() -> String {
        let c = switcher.counts
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let since = UserDefaults.standard.object(forKey: Self.countsSinceKey) as? Date ?? Date()
        let hours = Date().timeIntervalSince(since) / 3600
        return """
            FnFix \(Self.version) · macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)
            Counting for \(String(format: "%.1f", hours)) hours · \(Switcher.keyboardSources().count) keyboard languages

            fn pressed alone: \(c.tapsAlone)
            - macOS switched on time: \(c.macOSOnTime)
            - macOS switched late: \(c.macOSLate) (slowest \(Int(c.slowestMs)) ms)
            - macOS did not switch, FnFix did: \(c.backups)
            - then macOS switched too, and FnFix corrected it: \(c.lateSwitchesUndone) (\(c.undoneByLooking) unannounced)
            - the old language came back: \(c.backInOldAfterBackup) after FnFix's switch, \(c.backInOldAfterMacOS) after macOS's
            - fn pressed again before a switch: \(c.pressedAgain)

            fn together with another key, rescued by FnFix: \(c.rescued)
            fn presses FnFix heard of too late: \(c.seenTooLate)
            Switches macOS did not confirm in time: \(c.unconfirmed)
            Times macOS paused FnFix because the Mac was slow: \(c.pausedByMacOS)
            """
    }

    /// Runs on every fn press, on the thread all typing passes through, so it
    /// must not wait for anything: the counts are saved a little later, and the
    /// menu is built when it is opened.
    private func switcherChanged() {
        guard countsSave == nil else { return }
        countsSave = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { _ in
            MainActor.assumeIsolated {
                self.countsSave = nil
                self.saveCounts()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) { saveCounts() }

    /// Monochrome thin globe with a check, like the app icon. If setup is
    /// unfinished, the menu says so and the setup window stays open.
    private func showMenuBarItem() {
        item.button?.image = Self.menuBarIcon
        item.button?.title = ""
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let built = buildMenu()
        let entries = built.items
        built.removeAllItems()
        menu.removeAllItems()
        menu.userInterfaceLayoutDirection = built.userInterfaceLayoutDirection
        entries.forEach(menu.addItem)
    }

    /// The menu answers what a user opens it for: is it working, does it start
    /// by itself, where is help, is there an update, how do I turn it off.
    private func buildMenu() -> NSMenu {
        let he = setup.language == .hebrew
        func t(_ hebrew: String, _ english: String) -> String { he ? hebrew : english }
        func makeMenu() -> NSMenu {
            let menu = NSMenu()
            menu.userInterfaceLayoutDirection = he ? .rightToLeft : .leftToRight
            return menu
        }
        func add(_ title: String, _ action: Selector?, to menu: NSMenu, on: Bool = false) {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
            entry.target = self
            entry.isEnabled = action != nil
            entry.state = on ? .on : .off
            menu.addItem(entry)
        }

        let menu = makeMenu()
        if switcher.isRunning {
            add(t("FnFix פועלת", "FnFix is on"), nil, to: menu)
            let fixed = switcher.counts.rescued + switcher.counts.backups
            if fixed == 1 {
                add(t("תיקנה החלפת שפה אחת", "Fixed 1 language switch"), nil, to: menu)
            } else if fixed > 1 {
                add(t("תיקנה \(fixed) החלפות שפה", "Fixed \(fixed) language switches"), nil, to: menu)
            }
        } else {
            add(t("ההתקנה לא הושלמה", "Setup is not finished"), nil, to: menu)
            add(t("סיום ההתקנה…", "Finish setup…"), #selector(showSetup), to: menu)
        }
        menu.addItem(.separator())

        if switcher.isRunning {
            add(t("המרת הטקסט המסומן לשפה הנכונה  (fn+Shift)", "Convert selected text to the right language  (fn+Shift)"),
                #selector(convertSelection), to: menu)
            menu.items.last?.toolTip = t("טקסט שנכתב בשפה הלא נכונה, למשל akuo, יהפוך ל־שלום.",
                                         "Text typed in the wrong language, such as akuo, becomes שלום.")
            menu.addItem(.separator())
        }

        add(t("פתיחה אוטומטית עם המק", "Open when my Mac starts"), #selector(toggleLogin), to: menu,
            on: SMAppService.mainApp.status == .enabled)

        let help = makeMenu()
        if switcher.isRunning {
            add(t("איך משתמשים", "How to use FnFix"), #selector(showHowTo), to: help)
        }
        add(t("דיווח על בעיה…", "Report a problem…"), #selector(reportProblem), to: help)
        help.items.last?.toolTip = t("ייפתח בדפדפן טופס קצר של Google, עם מספרים על פעולת FnFix, בלי מקשים ובלי טקסט.",
                                     "Opens a short Google form in the browser, with counts of how FnFix did. No keys or text.")
        help.addItem(.separator())
        // Off (the default): fn + letter switches and types the letter.
        add(t("לאפשר קיצורי מקלדת של fn + אות", "Allow fn + letter keyboard shortcuts"),
            #selector(toggleLetters), to: help, on: !switcher.typesLettersInNewLanguage)
        help.items.last?.toolTip = t("למשל fn+N לפתיחת מרכז העדכונים. כשזה כבוי, fn + אות מחליף שפה ומקליד את האות.",
                                     "For example fn+N for Notification Center. When off, fn + letter switches the language and types the letter.")
        add(he ? "Show this menu in English" : "הצגת התפריט הזה בעברית", #selector(switchLanguage), to: help)
        let helpItem = NSMenuItem(title: t("עזרה", "Help"), action: nil, keyEquivalent: "")
        helpItem.submenu = help
        menu.addItem(helpItem)

        // FnFix never connects to the network: this only opens the download
        // page in the browser, where the latest version is shown.
        add(t("בדיקת עדכונים (גרסה \(Self.version))", "Check for updates (version \(Self.version))"),
            #selector(checkForUpdates), to: menu)
        menu.addItem(.separator())
        add(t("כיבוי FnFix", "Turn off FnFix"), #selector(quit), to: menu)
        return menu
    }

    @objc private func quit() { NSApp.terminate(nil) }

    /// From the menu: wait for the menu to close, so the app with the
    /// selection gets the copy.
    @objc private func convertSelection() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.selectionConverter.convertSelection()
        }
    }

    @objc private func switchLanguage() {
        setup.language = setup.language == .hebrew ? .english : .hebrew
    }

    @objc private func checkForUpdates() {
        let language = setup.language == .hebrew ? "he" : "en"
        // The page compares this version with the latest one. What follows #
        // is read by the page itself and is not sent to the web server.
        let page = "https://itaylichtenstein.github.io/globe-key-language-fix/update/"
        NSWorkspace.shared.open(URL(string: "\(page)#\(language)&v=\(Self.version)")!)
    }

    private static let version =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"

    /// Opens the problem form in the browser with the counts filled in. The
    /// user writes what happened and sends it there.
    @objc private func reportProblem() {
        if let url = problemFormURL() { NSWorkspace.shared.open(url) }
    }

    private func problemFormURL() -> URL? {
        var form = URLComponents(string: "https://docs.google.com/forms/d/e/1FAIpQLScWWSUUB86P1a4CI8j_UqkxR4S0hHkTkjy2crQNuorQE8jE9Q/viewform")!
        form.queryItems = [
            URLQueryItem(name: "usp", value: "pp_url"),
            URLQueryItem(name: "entry.1352548593", value: report()),
        ]
        return form.url
    }

    @objc private func toggleLetters() {
        switcher.typesLettersInNewLanguage.toggle()
        UserDefaults.standard.set(switcher.typesLettersInNewLanguage, forKey: Self.lettersKey)
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        if service.status == .enabled { try? service.unregister() } else { try? service.register() }
    }

    @objc private func showSetup() { setup.show() }

    @objc private func showHowTo() { setup.show(howTo: true) }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
let convertService = ConvertService()
convertService.recentLayouts = { delegate.switcher.recentLayouts }
convertService.switchTo = { delegate.switcher.switchTo($0) }
app.servicesProvider = convertService
NSUpdateDynamicServices()
app.run()
