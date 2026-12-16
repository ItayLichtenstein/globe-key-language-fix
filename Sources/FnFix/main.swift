import AppKit
import GlobeMeterCore
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let lettersKey = "typesLettersInNewLanguage"
    private static let launchedBeforeKey = "launchedBefore"
    private static let countsKey = "switchCounts"
    private static let countsSinceKey = "switchCountsSince"

    private let switcher = Switcher()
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

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if let lang = ProcessInfo.processInfo.environment["FNFIX_SNAPSHOT"] {
            print(setup.snapshotBase64(hebrew: lang == "he") ?? "")
            exit(0)
        }
        if ProcessInfo.processInfo.environment["FNFIX_REPORT"] != nil {
            print(report())
            exit(0)
        }
        #endif
        UserDefaults.standard.register(defaults: [Self.lettersKey: true])
        switcher.typesLettersInNewLanguage = UserDefaults.standard.bool(forKey: Self.lettersKey)
        loadCounts()
        switcher.onChange = { [weak self] in self?.switcherChanged() }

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
        refresh()
    }

    private func tryStart() {
        // Creating the tap without permission makes macOS show its own dialog;
        // wait until the setup window has walked the user through it.
        guard !switcher.isRunning, CGPreflightListenEventAccess(),
              CGPreflightPostEventAccess() || AXIsProcessTrusted(),
              switcher.start() else { return }
        retry?.invalidate()
        retry = nil
        refresh()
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
            - then macOS switched too, and FnFix corrected it: \(c.lateSwitchesUndone)
            - fn pressed again before a switch: \(c.pressedAgain)

            fn together with another key, rescued by FnFix: \(c.rescued)
            Switches macOS did not confirm in time: \(c.unconfirmed)
            """
    }

    private func switcherChanged() {
        saveCounts()
        refresh()
    }

    private func refresh() {
        // Monochrome thin globe with a check, like the app icon. If setup is
        // unfinished, the menu says so and the setup window stays open.
        item.button?.image = Self.menuBarIcon
        item.button?.title = ""

        let menu = NSMenu()
        func info(_ text: String) {
            let entry = NSMenuItem(title: text, action: nil, keyEquivalent: "")
            entry.isEnabled = false
            menu.addItem(entry)
        }
        if !switcher.isRunning {
            info("Setup not finished")
        } else {
            info("Switches rescued \(switcher.counts.rescued + switcher.counts.backups)")
        }
        menu.addItem(.separator())

        let letters = NSMenuItem(title: "fn + letter switches and types the letter",
                                 action: #selector(toggleLetters), keyEquivalent: "")
        letters.target = self
        letters.state = switcher.typesLettersInNewLanguage ? .on : .off
        menu.addItem(letters)

        let login = NSMenuItem(title: "Open at login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)

        let setupItem = NSMenuItem(title: "Setup…", action: #selector(showSetup), keyEquivalent: "")
        setupItem.target = self
        menu.addItem(setupItem)

        let report = NSMenuItem(title: "Copy Report", action: #selector(copyReport), keyEquivalent: "")
        report.target = self
        report.toolTip = "Copies counts of fn presses (no keys or text) so you can paste them to someone."
        menu.addItem(report)
        menu.addItem(.separator())
        // FnFix never connects to the network: this only opens the download
        // page in the browser, where the latest version is shown.
        info("FnFix \(Self.version)")
        let updates = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdates), keyEquivalent: "")
        updates.target = self
        menu.addItem(updates)
        menu.addItem(NSMenuItem(title: "Quit FnFix", action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: "q"))
        item.menu = menu
    }

    @objc private func checkForUpdates() {
        NSWorkspace.shared.open(URL(string: "https://github.com/ItayLichtenstein/globe-key-language-fix/releases/latest")!)
    }

    private static let version =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"

    /// Puts the counts on the clipboard. Nothing is sent: the user pastes it.
    @objc private func copyReport() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report(), forType: .string)
    }

    @objc private func toggleLetters() {
        switcher.typesLettersInNewLanguage.toggle()
        UserDefaults.standard.set(switcher.typesLettersInNewLanguage, forKey: Self.lettersKey)
        refresh()
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        if service.status == .enabled { try? service.unregister() } else { try? service.register() }
        refresh()
    }


    @objc private func showSetup() {
        setup.show()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
