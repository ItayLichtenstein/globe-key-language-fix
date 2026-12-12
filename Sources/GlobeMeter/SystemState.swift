import AppKit
import Carbon

/// Read-only queries about the system. None of these need a permission.
enum SystemState {
    /// The active keyboard layout, e.g. "com.apple.keylayout.Hebrew".
    static func inputSourceID() -> String {
        guard
            let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
            let pointer = TISGetInputSourceProperty(source, kTISPropertyInputSourceID)
        else { return "unknown" }
        return Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String
    }

    @MainActor
    static func frontAppBundleID() -> String? {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }

    /// True while a password field is focused; the system then hides keys from taps.
    static func secureInputEnabled() -> Bool {
        IsSecureEventInputEnabled()
    }

    /// Monotonic clock in milliseconds.
    static func nowMs() -> Double {
        Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1_000_000
    }
}
