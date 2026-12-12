/// Counts keys currently held down without knowing which keys they are.
/// A key still held when fn goes down also cancels the system's switch.
public struct HeldKeyCounter {
    /// A missed key-up (e.g. while Secure Input hid it) would leave the count
    /// stuck, so the count is ignored once the keyboard has been quiet this long.
    public static let staleAfterMs = 2_000.0

    private var count = 0
    private var lastEventAt: Double?

    public init() {}

    public mutating func keyDown(at t: Double) {
        if isStale(at: t) { count = 0 }
        count += 1
        lastEventAt = t
    }

    /// Auto-repeat means a key is still held, so the count stays fresh.
    public mutating func keyRepeat(at t: Double) {
        lastEventAt = t
    }

    public mutating func keyUp(at t: Double) {
        if isStale(at: t) { count = 0 }
        count = max(0, count - 1)
        lastEventAt = t
    }

    public func held(at t: Double) -> Int {
        isStale(at: t) ? 0 : count
    }

    private func isStale(at t: Double) -> Bool {
        lastEventAt.map { t - $0 >= Self.staleAfterMs } ?? true
    }
}
