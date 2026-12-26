/// What "Report a problem" fills in: how fn presses turned out. Counts only; nothing
/// here can hold a key, text or an app name, so it is safe to save and share.
public struct SwitchCounts: Codable, Equatable, Sendable {
    /// A macOS switch slower than this is late (same limit as analysis/analyze.py).
    public static let lateMs = 150.0

    // fn tapped alone, where macOS is expected to switch.
    public var macOSOnTime = 0
    public var macOSLate = 0
    public var slowestMs = 0.0
    /// macOS did not switch, so FnFix did.
    public var backups = 0
    /// macOS switched as well, after the backup, and FnFix put its switch back.
    public var lateSwitchesUndone = 0
    /// Of those, the ones macOS did not announce: FnFix found them by looking.
    public var undoneByLooking = 0
    /// Three seconds after the tap (or at the next one) the old language was back.
    public var backInOldAfterBackup = 0
    public var backInOldAfterMacOS = 0
    /// FnFix heard of the press only after fn was up again, so it left it to macOS.
    public var seenTooLate = 0
    /// fn was pressed again before anything had switched.
    public var pressedAgain = 0

    // fn overlapping another key, where macOS cancels.
    public var rescued = 0

    /// FnFix asked for a layout and macOS did not confirm it in time.
    public var unconfirmed = 0
    /// macOS paused FnFix's event tap because the Mac was too slow to run it.
    public var pausedByMacOS = 0

    public init() {}

    public mutating func macOSSwitched(afterMs ms: Double) {
        if ms > Self.lateMs { macOSLate += 1 } else { macOSOnTime += 1 }
        slowestMs = max(slowestMs, ms)
    }

    public var tapsAlone: Int { macOSOnTime + macOSLate + backups + pressedAgain }
}
