import AppKit
import CoreGraphics
import GlobeMeterCore

/// Wires the event tap, the input source poller, the tracker and the log together.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// How often to check the input source while an fn press is being observed.
    private static let pollInterval = 0.005

    private let log = RecordLog()
    private var tracker = EpisodeTracker()
    private var heldKeys = HeldKeyCounter()
    private var tap: KeyboardTap?
    private var menu: StatusMenu?
    private var poller: Timer?
    private var permissionRetry: Timer?
    private var presses = 0
    private var misses = 0
    private var marks = 0
    /// Health check: events the tap has delivered, of any kind.
    private var keysSeen = 0
    private var modifiersSeen = 0
    private var paused = false
    private var hasPermission = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        menu = StatusMenu(actions: .init(
            markMiss: { [weak self] in self?.markMiss() },
            togglePause: { [weak self] in self?.togglePause() },
            openData: { [weak self] in self?.openData() },
            openPrivacySettings: { [weak self] in self?.openPrivacySettings() }
        ))
        log.append(EventRecord(
            type: .session, at: Date(), osVersion: ProcessInfo.processInfo.operatingSystemVersionString))
        tap = KeyboardTap { [weak self] event in self?.handle(event) }
        startTap()
        refreshMenu()
    }

    // MARK: Event tap

    private func startTap() {
        if !CGPreflightListenEventAccess() { CGRequestListenEventAccess() }
        hasPermission = tap?.start() ?? false
        if !hasPermission {
            // Permission is granted in System Settings while we run; keep trying.
            permissionRetry = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { _ in
                MainActor.assumeIsolated { self.startTap() }
            }
        }
        refreshMenu()
    }

    private func handle(_ event: KeyboardTap.Event) {
        let now = SystemState.nowMs()
        switch event {
        case .fnDown:
            modifiersSeen += 1
            let context = FnContext(
                wallClock: Date(),
                source: SystemState.inputSourceID(),
                frontApp: SystemState.frontAppBundleID(),
                secureInput: SystemState.secureInputEnabled(),
                keysHeld: heldKeys.held(at: now)
            )
            if let finished = tracker.fnDown(at: now, context: context) { save(finished) }
            startPolling()
        case .fnUp:
            tracker.fnUp(at: now)
        case .modifierChanged:
            modifiersSeen += 1
            tracker.modifierChanged()
        case .key(let keyClass):
            keysSeen += 1
            heldKeys.keyDown(at: now)
            tracker.key(keyClass, at: now)
            refreshMenuSoon()
        case .keyRepeat:
            heldKeys.keyRepeat(at: now)
        case .keyUp:
            heldKeys.keyUp(at: now)
        case .tapDisabled:
            log.append(EventRecord(type: .tapDisabled, at: Date()))
        }
    }

    // MARK: Input source polling (only while an fn press is open)

    private func startPolling() {
        guard poller == nil else { return }
        poller = Timer.scheduledTimer(withTimeInterval: Self.pollInterval, repeats: true) { _ in
            MainActor.assumeIsolated { self.poll() }
        }
    }

    private func poll() {
        let now = SystemState.nowMs()
        tracker.source(SystemState.inputSourceID(), at: now)
        if let finished = tracker.tick(at: now) { save(finished) }
        if !tracker.isObserving {
            poller?.invalidate()
            poller = nil
        }
    }

    private func save(_ record: EpisodeRecord) {
        log.append(record)
        presses += 1
        if record.switchCount == 0 { misses += 1 }
        refreshMenu()
    }

    // MARK: Menu actions

    private func markMiss() {
        log.append(EventRecord(type: .mark, at: Date()))
        marks += 1
        refreshMenu()
    }

    private func togglePause() {
        paused.toggle()
        tap?.setEnabled(!paused)
        refreshMenu()
    }

    private func openData() {
        NSWorkspace.shared.activateFileViewerSelecting([log.fileURL])
    }

    private func openPrivacySettings() {
        let url = "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
        if let url = URL(string: url) { NSWorkspace.shared.open(url) }
    }

    private var menuRefreshPending = false

    /// Coalesces menu updates while typing.
    private func refreshMenuSoon() {
        guard !menuRefreshPending else { return }
        menuRefreshPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            MainActor.assumeIsolated {
                self.menuRefreshPending = false
                self.refreshMenu()
            }
        }
    }

    private func refreshMenu() {
        menu?.update(
            presses: presses, misses: misses, marks: marks, keysSeen: keysSeen, modifiersSeen: modifiersSeen,
            paused: paused, hasPermission: hasPermission)
    }
}
