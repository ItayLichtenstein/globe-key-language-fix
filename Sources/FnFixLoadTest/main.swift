import AppKit

// Checks FnFix for real on a slow Mac: presses fn, types into its own window
// and compares what appears with what should appear.
//
//   open build/FnFixLoadTest.app --stdout <log> --args <FnFix.app> [<FnFix.app> ...]
//
// Each FnFix.app given is started and tested in turn; the last one is left
// running. macOS asks for Accessibility once, because this app presses keys.

if CommandLine.arguments.contains(Load.flag) { Load.runUntilParentExits() }
setvbuf(stdout, nil, _IOLBF, 0)

enum Scenario: String, CaseIterable {
    case tap = "fn, then typing"
    case together = "fn and a letter together"
    case frozen = "FnFix frozen 0.4 s right after fn"
    case lostRelease = "FnFix frozen 3 s while fn is released"

    var repeats: Int { self == .lostRelease ? 4 : 10 }
}

@MainActor
final class Tester: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 520, height: 300),
        styleMask: [.titled, .closable], backing: .buffered, defer: false)
    private let status = NSTextField(wrappingLabelWithString: "")
    private let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 472, height: 90))
    private let button = NSButton(title: "התחלה", target: nil, action: nil)
    private let apps = CommandLine.arguments.dropFirst().filter { $0.hasSuffix(".app") }
        .map { URL(fileURLWithPath: $0) }
    private var fnFix: NSRunningApplication?

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.title = "בדיקת FnFix במחשב עמוס"
        window.delegate = self
        window.appearance = NSAppearance(named: .aqua)
        window.isReleasedWhenClosed = false
        text.font = .systemFont(ofSize: 34)
        text.isRichText = false
        text.isAutomaticSpellingCorrectionEnabled = false
        text.isAutomaticTextCompletionEnabled = false
        text.isAutomaticTextReplacementEnabled = false
        status.font = .systemFont(ofSize: 15)
        status.alignment = .right
        button.target = self
        button.action = #selector(start)
        button.bezelStyle = .rounded
        button.controlSize = .large
        let stack = NSStackView(views: [status, text, button])
        stack.orientation = .vertical
        stack.spacing = 18
        stack.edgeInsets = NSEdgeInsets(top: 22, left: 24, bottom: 22, right: 24)
        window.contentView = stack
        status.widthAnchor.constraint(equalToConstant: 472).isActive = true
        text.widthAnchor.constraint(equalToConstant: 472).isActive = true
        text.heightAnchor.constraint(equalToConstant: 90).isActive = true
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        showReady()
        print("ready, may press keys: \(CGPreflightPostEventAccess())")
        if CommandLine.arguments.contains("--snapshot"), let view = window.contentView,
           let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.layoutSubtreeIfNeeded()
            view.cacheDisplay(in: view.bounds, to: image)
            print(image.representation(using: .png, properties: [:])?.base64EncodedString() ?? "")
            exit(0)
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        if button.isEnabled { showReady() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private func showReady() {
        status.stringValue = CGPreflightPostEventAccess()
            ? "הבדיקה מקלידה לבד בחלון הזה במשך כ־6 דקות, והמחשב יהיה איטי בזמן הזה.\nאל תיגעו במקלדת ובעכבר עד הסוף. מעבר לחלון אחר עוצר אותה."
            : "כדי להקליד לבד, הבדיקה צריכה אישור.\nלחצו על הכפתור, ואז הפעילו את FnFixLoadTest ברשימה שתיפתח."
        button.title = CGPreflightPostEventAccess() ? "התחלה" : "בקשת אישור"
    }

    @objc private func start() {
        guard CGPreflightPostEventAccess() else {
            _ = CGRequestPostEventAccess()
            return
        }
        button.isEnabled = false
        Task {
            let original = Layout.currentID()
            var load: Process?
            do {
                guard Layout.all().compactMap(Layout.word(in:)).count >= 2 else { throw TestError.needsTwoLanguages }
                for app in apps {
                    try await launch(app)
                    try await runAll(app, load: "calm Mac")
                    load = try Load.start()
                    try await Keyboard.pause(6000)
                    try await runAll(app, load: "busy Mac")
                    load?.terminate()
                    load = nil
                    try await Keyboard.pause(3000)
                }
                status.stringValue = "הבדיקה הסתיימה. אפשר לסגור את החלון."
                print("DONE")
            } catch {
                status.stringValue = "הבדיקה נעצרה. אפשר ללחוץ שוב על התחלה."
                print("STOPPED: \(error)")
                load?.terminate()
                if let last = apps.last, fnFix?.bundleURL != last { try? await launch(last, focus: false) }
            }
            Layout.select(original)
            button.isEnabled = true
        }
    }

    // MARK: - FnFix

    private func launch(_ app: URL, focus: Bool = true) async throws {
        let id = "local.globe-key-language-fix.FnFix"
        for running in NSRunningApplication.runningApplications(withBundleIdentifier: id) { running.terminate() }
        try await Keyboard.pause(1500)
        let options = NSWorkspace.OpenConfiguration()
        options.activates = false
        options.createsNewApplicationInstance = true
        fnFix = try await NSWorkspace.shared.openApplication(at: app, configuration: options)
        try await Keyboard.pause(4000)
        guard let pid = fnFix?.processIdentifier, Self.hasTap(pid) else { throw TestError.notRunning(app.path) }
        if focus { NSApp.activate(); window.makeKeyAndOrderFront(nil); try await Keyboard.pause(500) }
    }

    private static func hasTap(_ pid: pid_t) -> Bool {
        var count: UInt32 = 0
        CGGetEventTapList(0, nil, &count)
        var taps = [CGEventTapInformation](repeating: .init(), count: Int(count))
        CGGetEventTapList(count, &taps, &count)
        return taps.contains { $0.tappingProcess == pid && $0.enabled }
    }

    /// Stops FnFix for a moment, as happens when macOS has swapped it out.
    /// A separate process wakes it, so it can never stay stopped.
    private func freeze(seconds: Double) throws {
        guard let pid = fnFix?.processIdentifier else { return }
        let waker = Process()
        waker.executableURL = URL(fileURLWithPath: "/bin/sh")
        waker.arguments = ["-c", "sleep \(seconds); kill -CONT \(pid)"]
        try waker.run()
        kill(pid, SIGSTOP)
    }

    // MARK: - Trials

    private func runAll(_ app: URL, load: String) async throws {
        let version = Bundle(url: app)?.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        for scenario in Scenario.allCases {
            var passed = 0
            for number in 1...scenario.repeats {
                status.stringValue = "אל תיגעו במקלדת ובעכבר.\nגרסה \(version) · ניסיון \(number) מתוך \(scenario.repeats)"
                let (ok, detail) = try await trial(scenario)
                if ok { passed += 1 }
                print("  \(ok ? "ok  " : "FAIL") \(version) | \(load) | \(scenario.rawValue) | \(detail)")
            }
            print("RESULT \(version) | \(load) | \(scenario.rawValue) | \(passed)/\(scenario.repeats)")
        }
    }

    private func trial(_ scenario: Scenario) async throws -> (Bool, String) {
        text.string = ""
        window.makeFirstResponder(text)
        let before = Layout.currentID()
        guard let other = Layout.all().first(where: { $0 != before && Layout.word(in: $0) != nil }) else {
            throw TestError.needsTwoLanguages
        }
        var wanted = other
        switch scenario {
        case .tap:
            try await tapFn()
            try await Keyboard.pause(60)
            try await Keyboard.type(Keyboard.word)
        case .together:
            try Keyboard.send(Keyboard.fn, down: true, fnHeld: true)
            try await Keyboard.pause(60)
            try Keyboard.send(Keyboard.word[0], down: true, fnHeld: true)
            try await Keyboard.pause(30)
            try Keyboard.send(Keyboard.fn, down: false)
            try await Keyboard.pause(20)
            try Keyboard.send(Keyboard.word[0], down: false)
            try await Keyboard.pause(40)
            try await Keyboard.type(Array(Keyboard.word.dropFirst()))
        case .frozen:
            try await tapFn()
            try freeze(seconds: 0.4)
            try await Keyboard.pause(60)
            try await Keyboard.type(Keyboard.word)
        case .lostRelease:
            try Keyboard.send(Keyboard.fn, down: true, fnHeld: true)
            try await Keyboard.pause(100)
            try freeze(seconds: 3)
            try Keyboard.send(Keyboard.fn, down: false)
            try await Keyboard.pause(5000)
            // Whatever the press led to, typing now must not change it.
            wanted = Layout.currentID()
            try await Keyboard.type(Keyboard.word)
        }
        let expected = Layout.word(in: wanted) ?? ""
        let start = Date()
        while text.string.count < expected.count, Date().timeIntervalSince(start) < 6 { try await Keyboard.pause(20) }
        let waited = Int(Date().timeIntervalSince(start) * 1000)
        try await Keyboard.pause(900)  // anything extra, or a late switch, shows up now
        let typed = text.string, after = Layout.currentID()
        let ok = typed == expected && after == wanted
        return (ok, "expected \(expected), got \(typed.isEmpty ? "nothing" : typed), language \(after == wanted ? "right" : "WRONG"), waited \(waited) ms")
    }

    private func tapFn() async throws {
        try Keyboard.send(Keyboard.fn, down: true, fnHeld: true)
        try await Keyboard.pause(90)
        try Keyboard.send(Keyboard.fn, down: false)
    }
}

let app = NSApplication.shared
let tester = Tester()
app.delegate = tester
app.setActivationPolicy(.regular)
app.run()
