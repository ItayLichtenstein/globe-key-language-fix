import AppKit

/// The menu bar icon and its menu.
@MainActor
final class StatusMenu: NSObject {
    struct Actions {
        var markMiss: () -> Void
        var togglePause: () -> Void
        var openData: () -> Void
        var openPrivacySettings: () -> Void
    }

    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let summary = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let health = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let pauseItem = NSMenuItem(title: "Pause recording", action: #selector(togglePause), keyEquivalent: "")
    private let permissionItem = NSMenuItem(
        title: "Grant Input Monitoring…", action: #selector(openPrivacySettings), keyEquivalent: "")
    private let actions: Actions

    init(actions: Actions) {
        self.actions = actions
        super.init()
        let menu = NSMenu()
        summary.isEnabled = false
        menu.addItem(summary)
        health.isEnabled = false
        menu.addItem(health)
        menu.addItem(permissionItem)
        menu.addItem(.separator())
        menu.addItem(target(NSMenuItem(title: "Mark a missed switch", action: #selector(markMiss), keyEquivalent: "")))
        menu.addItem(target(pauseItem))
        menu.addItem(target(NSMenuItem(title: "Open data folder", action: #selector(openData), keyEquivalent: "")))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        permissionItem.target = self
        item.menu = menu
    }

    func update(
        presses: Int, misses: Int, marks: Int, keysSeen: Int, modifiersSeen: Int,
        paused: Bool, hasPermission: Bool
    ) {
        item.button?.title = paused ? "🌐 ⏸" : (hasPermission ? "🌐 \(presses)" : "🌐 !")
        summary.title = "\(presses) fn presses, \(misses) without a switch, \(marks) marked"
        health.title = "Events seen: \(keysSeen) keys, \(modifiersSeen) modifier changes"
        pauseItem.title = paused ? "Resume recording" : "Pause recording"
        permissionItem.isHidden = hasPermission
    }

    private func target(_ menuItem: NSMenuItem) -> NSMenuItem {
        menuItem.target = self
        return menuItem
    }

    @objc private func markMiss() { actions.markMiss() }
    @objc private func togglePause() { actions.togglePause() }
    @objc private func openData() { actions.openData() }
    @objc private func openPrivacySettings() { actions.openPrivacySettings() }
}
