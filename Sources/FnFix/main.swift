import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let lettersKey = "typesLettersInNewLanguage"
    private static let launchedBeforeKey = "launchedBefore"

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
        #endif
        UserDefaults.standard.register(defaults: [Self.lettersKey: true])
        switcher.typesLettersInNewLanguage = UserDefaults.standard.bool(forKey: Self.lettersKey)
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

    private func switcherChanged() {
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
            let s = switcher.stats
            info("Switches \(s.switches) · reverted \(s.reverts) · replayed keys \(s.replayed)")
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

        if switcher.systemAlsoSwitches {
            let tip = NSMenuItem(title: "Smoother: set 🌐 key to “Do Nothing”…",
                                 action: #selector(openKeyboardSettings), keyEquivalent: "")
            tip.target = self
            menu.addItem(tip)
        }

        let setupItem = NSMenuItem(title: "Setup…", action: #selector(showSetup), keyEquivalent: "")
        setupItem.target = self
        menu.addItem(setupItem)
        menu.addItem(.separator())
        // FnFix never connects to the network: this only opens the download
        // page in the browser, where the latest version is shown.
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        info("FnFix \(version)")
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

    @objc private func openKeyboardSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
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
