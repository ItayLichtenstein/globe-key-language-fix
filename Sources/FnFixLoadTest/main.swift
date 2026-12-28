import AppKit

// Checks FnFix for real on a slow Mac: presses fn, types into its own window
// and compares what appears with what should appear.
//
//   open build/FnFixLoadTest.app --stdout <log> --args [--start] <FnFix.app> [<FnFix.app> ...]
//
// With --control-space it instead checks macOS's own Control-Space shortcut,
// with FnFix closed, and opens the last FnFix.app given when it ends.
// --plain types without fn and without FnFix on a busy Mac: whatever goes wrong
// there is the Mac's doing, not FnFix's.
// --moderate makes the Mac only as busy as heavy everyday use does.
// --calm skips the busy half, --busy the calm one, and --keep tests the FnFix that is already running.
//
// Each FnFix.app given is started and tested in turn; the last one is left
// running. macOS asks for Accessibility once, because this app presses keys.

if CommandLine.arguments.contains(Load.flag) { Load.runUntilParentExits() }
if CommandLine.arguments.contains(TapCheck.flag) { TapCheck.run(); exit(0) }
if CommandLine.arguments.contains(DoubleCheck.flag) { DoubleCheck.run(); exit(0) }
setvbuf(stdout, nil, _IOLBF, 0)

enum Scenario: String, CaseIterable {
    case tap = "fn, then typing"
    case together = "fn and a letter together"
    case frozen = "FnFix frozen 0.4 s right after fn"
    case lostRelease = "fn release lost while FnFix is paused"

    func repeats(busy: Bool) -> Int { busy ? (self == .lostRelease ? 5 : 10) : 3 }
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
        if CommandLine.arguments.contains("--start") { start() }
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
            ? "הבדיקה מקלידה לבד בחלון הזה במשך כ־6 דקות, והמחשב יהיה איטי בזמן הזה.\nאל תיגעו במקלדת ובעכבר עד הסוף. אם חלון אחר קופץ, לחצו על החלון הזה והיא תמשיך."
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
                try await checkPasswordField()
                guard Layout.all().compactMap(Layout.word(in:)).count >= 2 else { throw TestError.needsTwoLanguages }
                let controlSpace = CommandLine.arguments.contains("--control-space")
                if controlSpace {
                    try await checkControlSpace()
                    if let last = apps.last { try await launch(last, focus: false) }
                }
                let plain = CommandLine.arguments.contains("--plain")
                if plain {
                    load = try await checkPlainTyping()
                    load?.terminate()
                    load = nil
                    if let last = apps.last { try await launch(last, focus: false) }
                }
                for app in apps where !controlSpace && !plain {
                    try await launch(app)
                    if !CommandLine.arguments.contains("--calm") {
                        load = try Load.start()
                        try await Keyboard.pause(6000)
                        try await runAll(app, busy: true)
                        if load?.isRunning != true { print("NOTE: the load ended before the trials did") }
                        load?.terminate()
                        load = nil
                        try await Keyboard.pause(5000)
                    }
                    if !CommandLine.arguments.contains("--busy") { try await runAll(app, busy: false) }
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

    // MARK: - Password fields

    private var keysSeen = 0

    /// Confirms the claim in SECURITY.md: a tap like FnFix's gets the keys typed
    /// in an ordinary field, and none of those typed in a password field.
    private func checkPasswordField() async throws {
        let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
            eventsOfInterest: CGEventMask(1 << CGEventType.keyDown.rawValue),
            callback: { _, _, event, refcon in
                let tester = Unmanaged<Tester>.fromOpaque(refcon!).takeUnretainedValue()
                MainActor.assumeIsolated { tester.keysSeen += 1 }
                return Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let tap else { print("RESULT password field | not checked: no tap"); return }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        defer {
            CFMachPortInvalidate(tap)
            text.string = ""
        }
        let field = NSSecureTextField(frame: NSRect(x: 24, y: 70, width: 200, height: 26))
        window.contentView?.addSubview(field)
        defer { field.removeFromSuperview() }

        var seen: [Int] = []
        for target in [text, field] as [NSView] {
            window.makeFirstResponder(target)
            try await Keyboard.pause(400)
            keysSeen = 0
            try await Keyboard.type(Keyboard.word)
            try await Keyboard.pause(400)
            seen.append(keysSeen)
        }
        window.makeFirstResponder(text)
        print("RESULT password field | typed \(field.stringValue.count) characters, the tap saw \(seen[1]) (ordinary field: \(seen[0]))")
    }

    // MARK: - Without FnFix

    private func closeFnFix() async throws {
        let id = "local.globe-key-language-fix.FnFix"
        for running in NSRunningApplication.runningApplications(withBundleIdentifier: id) { running.terminate() }
        try await Keyboard.pause(1500)
    }

    private func checkPlainTyping() async throws -> Process {
        try await closeFnFix()
        let load = try Load.start()
        try await Keyboard.pause(6000)
        var passed = 0
        for _ in 1...35 {
            text.string = ""
            window.makeFirstResponder(text)
            let expected = Layout.word(in: Layout.currentID()) ?? ""
            try await Keyboard.type(Keyboard.word)
            let start = Date()
            while text.string.count < expected.count, Date().timeIntervalSince(start) < 6 { try await Keyboard.pause(20) }
            let waited = Int(Date().timeIntervalSince(start) * 1000)
            try await Keyboard.pause(900)
            let ok = text.string == expected
            if ok { passed += 1 }
            print("  \(ok ? "ok  " : "FAIL") no FnFix | busy Mac | typing only | expected \(expected), got \(text.string.isEmpty ? "nothing" : text.string), waited \(waited) ms")
        }
        print("RESULT no FnFix | busy Mac | typing only | \(passed)/35")
        return load
    }

    // MARK: - Control-Space

    /// How well the built-in shortcut copes with fast typing, without FnFix.
    private func checkControlSpace() async throws {
        try await closeFnFix()
        let load = CommandLine.arguments.contains("--busy") ? try Load.start() : nil
        defer { load?.terminate() }
        if load != nil { try await Keyboard.pause(6000) }
        // Milliseconds from Space going down to the first letter. Space stays
        // down for 80, so at 40 the letter overlaps it.
        for gap in [40, 100, 200, 400] {
            var passed = 0
            for _ in 1...10 {
                text.string = ""
                window.makeFirstResponder(text)
                let before = Layout.currentID()
                guard let other = Layout.all().first(where: { $0 != before && Layout.word(in: $0) != nil }) else {
                    throw TestError.needsTwoLanguages
                }
                try Keyboard.send(Keyboard.control, down: true, flags: .maskControl)
                try await Keyboard.pause(40)
                try Keyboard.send(Keyboard.space, down: true, flags: .maskControl)
                try await Keyboard.pause(25)
                try Keyboard.send(Keyboard.control, down: false, flags: [])
                if gap < 80 {
                    try await Keyboard.pause(gap - 25)
                    try Keyboard.send(Keyboard.word[0], down: true, flags: [])
                    try await Keyboard.pause(80 - gap)
                    try Keyboard.send(Keyboard.space, down: false, flags: [])
                    try Keyboard.send(Keyboard.word[0], down: false, flags: [])
                    try await Keyboard.type(Array(Keyboard.word.dropFirst()))
                } else {
                    try await Keyboard.pause(55)
                    try Keyboard.send(Keyboard.space, down: false, flags: [])
                    try await Keyboard.pause(gap - 80)
                    try await Keyboard.type(Keyboard.word)
                }
                try await Keyboard.pause(load == nil ? 1500 : 4000)
                let expected = Layout.word(in: other) ?? "", after = Layout.currentID()
                let ok = text.string == expected && after == other
                if ok { passed += 1 }
                print("  \(ok ? "ok  " : "FAIL") Control-Space | letter after \(gap) ms | expected \(expected), got \(text.string), language \(after == other ? "right" : "WRONG")")
            }
            print("RESULT Control-Space | letter after \(gap) ms | \(passed)/10")
        }
    }

    // MARK: - FnFix

    private func launch(_ app: URL, focus: Bool = true) async throws {
        let id = "local.globe-key-language-fix.FnFix"
        if CommandLine.arguments.contains("--keep"),
           let running = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
            fnFix = running
            return
        }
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

    private func runAll(_ app: URL, busy: Bool) async throws {
        let load = busy ? "busy Mac" : "calm Mac"
        let version = Bundle(url: app)?.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        for scenario in Scenario.allCases {
            var passed = 0
            let repeats = scenario.repeats(busy: busy)
            for number in 1...repeats {
                status.stringValue = "אל תיגעו במקלדת ובעכבר.\nגרסה \(version) · ניסיון \(number) מתוך \(repeats)"
                var (ok, detail) = try await trialInFront(scenario)
                // On a very busy Mac the test window itself can stop receiving
                // keys. Plain typing, without fn, shows whether that happened.
                if detail.contains("got nothing") {
                    text.string = ""
                    try await Keyboard.pause(3000)
                    try await Keyboard.type(Keyboard.word)
                    try await Keyboard.pause(3000)
                    if text.string.isEmpty { throw TestError.windowStuck("\(version) | \(load) | \(scenario.rawValue) | \(detail)") }
                    detail += ", plain typing afterwards: \(text.string)"
                }
                if ok { passed += 1 }
                print("  \(ok ? "ok  " : "FAIL") \(version) | \(load) | \(scenario.rawValue) | \(detail)")
            }
            print("RESULT \(version) | \(load) | \(scenario.rawValue) | \(passed)/\(repeats)")
        }
    }

    /// Runs a trial, and if another window comes to the front, waits for the
    /// test window to return and runs it again.
    private func trialInFront(_ scenario: Scenario) async throws -> (Bool, String) {
        while true {
            do {
                if !NSApp.isActive || window.attachedSheet != nil { throw TestError.lostFocus }
                window.makeKeyAndOrderFront(nil)
                return try await trial(scenario)
            } catch TestError.lostFocus {
                print("  paused: \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "?") came to the front")
                let before = status.stringValue
                status.stringValue = "הבדיקה ממתינה. לחצו על החלון הזה כדי להמשיך."
                while !NSApp.isActive {
                    guard window.isVisible else { throw TestError.lostFocus }
                    try await Keyboard.pause(200)
                }
                status.stringValue = before
                try await Keyboard.pause(3500)  // let FnFix finish with the dropped trial
            }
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
        var lost = false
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
            // macOS turns off a tap that does not answer. The first event makes
            // it notice; fn is released only once the tap is off, so FnFix never
            // hears of it.
            try freeze(seconds: 6)
            try Keyboard.send(Keyboard.shift, down: true, fnHeld: true)
            let frozenAt = Date()
            while let pid = fnFix?.processIdentifier, Self.hasTap(pid), Date().timeIntervalSince(frozenAt) < 5 {
                try await Keyboard.pause(50)
            }
            lost = !(fnFix.map { Self.hasTap($0.processIdentifier) } ?? false)
            try Keyboard.send(Keyboard.fn, down: false)
            try await Keyboard.pause(max(0, 8000 - Int(Date().timeIntervalSince(frozenAt) * 1000)))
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
        let tap = fnFix.map { Self.hasTap($0.processIdentifier) } == true ? "" : ", FnFix's TAP IS OFF"
        return (ok, "expected \(expected), got \(typed.isEmpty ? "nothing" : typed), language \(after == wanted ? "right" : "WRONG"), waited \(waited) ms\(scenario == .lostRelease ? ", release \(lost ? "lost" : "NOT lost")" : "")\(tap)")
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
