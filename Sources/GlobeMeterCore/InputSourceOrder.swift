/// Chooses which layout an fn tap goes to, like Command-Tab for apps:
///
/// - One tap goes back to the previously used layout.
/// - Quick repeated taps (each within `walkWindowMs` of the last) keep
///   walking through the rest, most recently used first.
///
/// With two layouts this is a plain toggle. Pure logic: the caller passes
/// input source IDs and monotonic times.
public struct InputSourceOrder: Sendable {
    public static let walkWindowMs = 400.0

    /// Most recently used first.
    public private(set) var recent: [String] = []

    private var walk: [String] = []
    private var walkIndex = 0
    private var lastTapAt = -Double.infinity
    private var recentBeforeTap: [String] = []

    public init() {}

    /// The layout an fn tap at `now` should switch to, or nil if there is
    /// nothing to switch to.
    public mutating func target(current: String, available: [String], now: Double) -> String? {
        sync(available)
        guard recent.count >= 2 else { return nil }
        recentBeforeTap = recent

        if now - lastTapAt < Self.walkWindowMs, walk.count >= 2 {
            walkIndex = (walkIndex + 1) % walk.count
        } else {
            walk = [current] + recent.filter { $0 != current }
            walkIndex = 1
        }
        lastTapAt = now

        let target = walk[walkIndex]
        // The layout the walk started from stays second, so the next
        // single tap returns there.
        let origin = walk[0]
        recent = [target] + (target == origin ? [] : [origin])
            + walk.filter { $0 != target && $0 != origin }
        return target
    }

    /// The last tap was an fn shortcut, not a language switch.
    public mutating func revertLastTap() {
        if !recentBeforeTap.isEmpty { recent = recentBeforeTap }
        walk = []
        lastTapAt = -Double.infinity
    }

    /// The layout changed by other means (menu bar, another shortcut).
    public mutating func noteActive(_ id: String, now: Double) {
        guard now - lastTapAt >= Self.walkWindowMs * 2 else { return }
        recent = [id] + recent.filter { $0 != id }
    }

    private mutating func sync(_ available: [String]) {
        recent = recent.filter(available.contains) + available.filter { !recent.contains($0) }
        walk = walk.filter(available.contains)
    }
}
