import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let lettersKey = "typesLettersInNewLanguage"
    private static let launchedBeforeKey = "launchedBefore"

    private let switcher = Switcher()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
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
        // Monochrome template globe, like the 🌐 key; a warning sign while setup is unfinished.
        let symbol = switcher.isRunning ? "globe" : "exclamationmark.triangle"
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "FnFix")
        image?.isTemplate = true
        item.button?.image = image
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
        menu.addItem(NSMenuItem(title: "Quit FnFix", action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: "q"))
        item.menu = menu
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
