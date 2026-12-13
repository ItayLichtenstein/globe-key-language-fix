import AppKit
import ServiceManagement

/// One window that lists every setup step, shows whether it is done, and has a
/// button that opens the exact System Settings page. macOS does not let an app
/// grant itself these permissions, so the user flips the switches.
@MainActor
final class SetupWindow: NSObject, NSWindowDelegate {
    struct Step {
        let title: String
        let detail: String
        let isDone: () -> Bool?
        let buttonTitle: String
        let action: () -> Void
    }

    private let steps: [Step]
    private var window: NSWindow?
    private var statusLabels: [NSTextField] = []
    private var timer: Timer?
    private let onTick: () -> Void

    init(switcher: Switcher, onTick: @escaping () -> Void) {
        self.onTick = onTick
        steps = [
            Step(
                title: "1. Input Monitoring",
                detail: "Lets FnSwitcher see when fn goes down.",
                isDone: { CGPreflightListenEventAccess() },
                buttonTitle: "Open Settings",
                action: {
                    _ = CGRequestListenEventAccess()
                    SetupWindow.openSettings("Privacy_ListenEvent")
                }
            ),
            Step(
                title: "2. Accessibility",
                detail: "Lets FnSwitcher hold back and replay keys typed during a switch.",
                isDone: { CGPreflightPostEventAccess() },
                buttonTitle: "Open Settings",
                action: {
                    _ = CGRequestPostEventAccess()
                    SetupWindow.openSettings("Privacy_Accessibility")
                }
            ),
            Step(
                title: "3. Keyboard → \"Press 🌐 key to\" → Do Nothing",
                detail: "Otherwise macOS switches a second time when fn goes up.",
                isDone: { switcher.systemAlsoSwitches ? false : nil },
                buttonTitle: "Open Settings",
                action: {
                    switcher.resetSystemSwitchWarning()
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
                }
            ),
            Step(
                title: "4. Open at login (optional)",
                detail: "Starts FnSwitcher automatically.",
                isDone: { SMAppService.mainApp.status == .enabled },
                buttonTitle: "Turn On / Off",
                action: { SetupWindow.toggleOpenAtLogin() }
            ),
        ]
        super.init()
    }

    var allRequiredDone: Bool {
        steps.prefix(3).allSatisfy { $0.isDone() != false }
    }

    func show() {
        if window == nil { build() }
        refresh()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
                MainActor.assumeIsolated {
                    self.onTick()
                    self.refresh()
                }
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
    }

    private func build() {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)

        let intro = NSTextField(wrappingLabelWithString:
            "FnSwitcher switches the language the moment fn goes down. It needs the steps below once.")
        intro.preferredMaxLayoutWidth = 460
        stack.addArrangedSubview(intro)

        for (index, step) in steps.enumerated() {
            let status = NSTextField(labelWithString: "")
            status.font = .systemFont(ofSize: 16)
            statusLabels.append(status)

            let title = NSTextField(labelWithString: step.title)
            title.font = .boldSystemFont(ofSize: 13)
            let detail = NSTextField(wrappingLabelWithString: step.detail)
            detail.textColor = .secondaryLabelColor
            detail.preferredMaxLayoutWidth = 300
            let texts = NSStackView(views: [title, detail])
            texts.orientation = .vertical
            texts.alignment = .leading
            texts.spacing = 2

            let button = NSButton(title: step.buttonTitle, target: self, action: #selector(buttonPressed(_:)))
            button.tag = index

            let row = NSStackView(views: [status, texts, button])
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 10
            texts.setContentHuggingPriority(.defaultLow, for: .horizontal)
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40).isActive = true
        }

        let reveal = NSButton(title: "FnSwitcher not in the list? Show it in Finder, then drag it in",
                              target: self, action: #selector(revealApp))
        reveal.isBordered = false
        reveal.contentTintColor = .linkColor
        stack.addArrangedSubview(reveal)

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 380),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "FnSwitcher Setup"
        window.contentView = stack
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        self.window = window
    }

    private func refresh() {
        for (step, label) in zip(steps, statusLabels) {
            switch step.isDone() {
            case true?: label.stringValue = "✅"
            case false?: label.stringValue = "⚠️"
            case nil: label.stringValue = "•"
            }
        }
    }

    @objc private func buttonPressed(_ sender: NSButton) {
        steps[sender.tag].action()
        refresh()
    }

    @objc private func revealApp() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    private static func openSettings(_ anchor: String) {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!
        NSWorkspace.shared.open(url)
    }

    private static func toggleOpenAtLogin() {
        let service = SMAppService.mainApp
        if service.status == .enabled {
            try? service.unregister()
        } else {
            try? service.register()
        }
    }
}
