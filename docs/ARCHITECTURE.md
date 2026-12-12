# Architecture

## GlobeMeter

```
CGEventTap (listen-only) ──► KeyboardTap ──► AppDelegate ──► EpisodeTracker ──► RecordLog
  keyDown, flagsChanged       fn up/down,        │             (pure state        records.jsonl
                              KeyClass only      │              machine)
                                                 └─ polls TIS input source every 5 ms
                                                    while an fn press is open
```

**GlobeMeterCore** has no system dependencies and holds everything testable:

- `KeyClass`: maps a virtual key code to a category. The only key information that leaves the tap.
- `EpisodeTracker`: one episode per fn press. Opens on fn down, closes 3 s after fn up (or on the next fn press). Takes monotonic timestamps from the caller, so tests drive it with plain numbers.
- `EpisodeRecord` / `EventRecord`: the on-disk format, JSON Lines.

**GlobeMeter** is the thin macOS layer:

- `KeyboardTap`: wraps `CGEvent.tapCreate`. fn is detected as a `flagsChanged` event with key code 63. Re-enables the tap if the system disables it.
- `SystemState`: current input source ID (Text Input Sources), frontmost app, Secure Input, monotonic clock.
- `RecordLog`: appends to a file in the sandbox container.
- `StatusMenu`: menu bar UI.

## Decisions

- **Measure before building the switcher.** The fix depends on whether misses come from key overlap during fn, from system latency, or both.
- **Poll the input source instead of only observing the change notification.** Polling at 5 ms during the 3 s window gives a direct latency measurement and works inside the sandbox; outside an fn press nothing is polled.
- **Categories, not key codes.** Enough to tell a fast-typing overlap (letter) from an fn shortcut (arrow, function key).
- **Swift Package Manager and a shell script instead of an Xcode project.** Builds with the Command Line Tools alone and keeps the repository readable.
