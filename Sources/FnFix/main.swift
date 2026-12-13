import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let lettersKey = "typesLettersInNewLanguage"
    private static let launchedBeforeKey = "launchedBefore"

    private let switcher = Switcher()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private lazy var setup = SetupWindow(switcher: switcher) { [weak self] in self?.tryStart() }
    private var retry: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        UserDefaults.standard.register(defaults: [Self.lettersKey: true])
        switcher.typesLettersInNewLanguage = UserDefaults.standard.bool(forKey: Self.lettersKey)
        switcher.onChange = { [weak self] in self?.switcherChanged() }

        // Open at login is on by default; the setup window can turn it off.
        if !UserDefaults.standard.bool(forKey: Self.launchedBeforeKey) {
            UserDefaults.standard.set(true, forKey: Self.launchedBeforeKey)
            try? SMAppService.mainApp.register()
        }

        tryStart()
        if !switcher.isRunning {
            setup.show()
            retry = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
                MainActor.assumeIsolated { self.tryStart() }
            }
        }
        refresh()
    }

    private func tryStart() {
        guard !switcher.isRunning, switcher.start() else { return }
        retry?.invalidate()
        retry = nil
        refresh()
    }

    private func switcherChanged() {
        if switcher.systemAlsoSwitches { setup.show() }
        refresh()
    }

    private func refresh() {
        let healthy = switcher.isRunning && !switcher.systemAlsoSwitches
        item.button?.title = healthy ? "⌨︎" : "⌨︎ !"

        let menu = NSMenu()
        func info(_ text: String) {
            let entry = NSMenuItem(title: text, action: nil, keyEquivalent: "")
            entry.isEnabled = false
            menu.addItem(entry)
        }
        if !switcher.isRunning {
            info("Waiting for permissions")
        } else if switcher.systemAlsoSwitches {
            info("macOS also switches on fn: set 🌐 to Do Nothing")
        } else {
            let s = switcher.stats
            info("Switches \(s.switches) · reverted \(s.reverts) · replayed keys \(s.replayed)")
            info("Last switch took \(s.lastSwitchMs) ms")
        }
        menu.addItem(.separator())

        let letters = NSMenuItem(title: "fn + letter switches and types the letter",
                                 action: #selector(toggleLetters), keyEquivalent: "")
        letters.target = self
        letters.state = switcher.typesLettersInNewLanguage ? .on : .off
        menu.addItem(letters)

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

    @objc private func showSetup() {
        setup.show()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
