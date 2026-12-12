import Foundation

/// What the app knows about the moment fn was pressed.
public struct FnContext: Sendable {
    public var wallClock: Date
    public var source: String
    public var frontApp: String?
    public var secureInput: Bool
    public var keysHeld: Int

    public init(wallClock: Date, source: String, frontApp: String?, secureInput: Bool, keysHeld: Int = 0) {
        self.wallClock = wallClock
        self.source = source
        self.frontApp = frontApp
        self.secureInput = secureInput
        self.keysHeld = keysHeld
    }
}

/// Turns a stream of timed events into one `EpisodeRecord` per fn press.
/// Pure state machine: times are monotonic milliseconds supplied by the caller.
public struct EpisodeTracker {
    /// How long to keep watching after fn is released.
    public static let windowMs = 3_000.0
    /// Close an episode whose fn release was never seen.
    public static let maxHoldMs = 10_000.0

    private var open: Episode?
    private var lastKeyAt: Double?
    private var lastFnDownAt: Double?

    public init() {}

    public var isObserving: Bool { open != nil }

    /// Starts a new episode. Returns the previous one if it was still open.
    public mutating func fnDown(at t: Double, context: FnContext) -> EpisodeRecord? {
        let finished = open.map { $0.record() }
        open = Episode(
            downAt: t,
            context: context,
            msSinceLastKey: lastKeyAt.map { t - $0 },
            msSincePreviousFn: lastFnDownAt.map { t - $0 }
        )
        lastFnDownAt = t
        return finished
    }

    public mutating func fnUp(at t: Double) {
        if open?.upAt == nil { open?.upAt = t }
    }

    public mutating func modifierChanged() {
        if let episode = open, episode.upAt == nil { open?.modifierDuringFn = true }
    }

    public mutating func key(_ keyClass: KeyClass, at t: Double) {
        lastKeyAt = t
        open?.observe(keyClass, at: t)
    }

    public mutating func source(_ id: String, at t: Double) {
        open?.observe(source: id, at: t)
    }

    /// Closes the episode once its window is over.
    public mutating func tick(at t: Double) -> EpisodeRecord? {
        guard let episode = open else { return nil }
        let windowOver = episode.upAt.map { t - $0 >= Self.windowMs } ?? false
        let heldTooLong = episode.upAt == nil && t - episode.downAt >= Self.maxHoldMs
        guard windowOver || heldTooLong else { return nil }
        open = nil
        return episode.record()
    }
}

private struct Episode {
    let downAt: Double
    let context: FnContext
    let msSinceLastKey: Double?
    let msSincePreviousFn: Double?
    var upAt: Double?
    var currentSource: String
    var keysDuringFn = 0
    var firstKeyDuringFn: KeyClass?
    var firstKeyDuringFnAt: Double?
    var modifierDuringFn = false
    var switchCount = 0
    var firstSwitchAt: Double?
    var layoutKeysBeforeSwitch = 0
    var layoutKeysInWindow = 0
    var backspaces = 0

    init(downAt: Double, context: FnContext, msSinceLastKey: Double?, msSincePreviousFn: Double?) {
        self.downAt = downAt
        self.context = context
        self.msSinceLastKey = msSinceLastKey
        self.msSincePreviousFn = msSincePreviousFn
        self.currentSource = context.source
    }

    mutating func observe(_ keyClass: KeyClass, at t: Double) {
        guard upAt != nil else {
            keysDuringFn += 1
            if firstKeyDuringFn == nil {
                firstKeyDuringFn = keyClass
                firstKeyDuringFnAt = t
            }
            return
        }
        if keyClass == .backspace { backspaces += 1 }
        if keyClass.isLayoutDependent {
            layoutKeysInWindow += 1
            if firstSwitchAt == nil { layoutKeysBeforeSwitch += 1 }
        }
    }

    mutating func observe(source id: String, at t: Double) {
        guard id != currentSource else { return }
        currentSource = id
        switchCount += 1
        if firstSwitchAt == nil { firstSwitchAt = t }
    }

    func record() -> EpisodeRecord {
        EpisodeRecord(
            startedAt: context.wallClock,
            sourceBefore: context.source,
            sourceAfter: currentSource,
            frontApp: context.frontApp,
            secureInput: context.secureInput,
            holdMs: upAt.map { round1($0 - downAt) },
            msSinceLastKey: msSinceLastKey.map(round1),
            msSincePreviousFn: msSincePreviousFn.map(round1),
            keysHeldAtFnDown: context.keysHeld,
            keysDuringFn: keysDuringFn,
            firstKeyDuringFn: firstKeyDuringFn,
            msToFirstKeyDuringFn: firstKeyDuringFnAt.map { round1($0 - downAt) },
            modifierDuringFn: modifierDuringFn,
            switchCount: switchCount,
            switchMsFromDown: firstSwitchAt.map { round1($0 - downAt) },
            switchMsFromUp: firstSwitchAt.flatMap { s in upAt.map { round1(s - $0) } },
            layoutKeysBeforeSwitch: layoutKeysBeforeSwitch,
            layoutKeysInWindow: layoutKeysInWindow,
            backspacesInWindow: backspaces
        )
    }
}

private func round1(_ value: Double) -> Double {
    (value * 10).rounded() / 10
}
