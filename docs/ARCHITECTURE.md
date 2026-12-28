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

## FnFix

```
CGEventTap (active) ──► Switcher ──► FnSwitchPolicy ──► command ──► TISSelectInputSource
  keyDown, keyUp,          │          (pure rules)                       │
  flagsChanged             │                                             ▼
                           ◄──── replay held keys ◄──── poll every 1 ms until the layout is active
```

- `FnSwitchPolicy` (Core) decides, per event: pass, pass without the fn flag, hold, or drop; and whether FnFix should switch (when macOS is going to cancel its own switch, or has not switched by the deadline). No system calls, fully unit-tested.
- `InputSourceOrder` (Core) picks the target layout: most recently used order, one tap returns to the previous layout, taps within 400 ms keep walking.
- `Switcher` runs the policy: it owns the tap, selects input sources, holds and replays keys (posted with a marker so the tap ignores them), and watches the system's input-source notification to detect macOS switching a second time.
- `SetupWindow` checks each permission and setting once a second and links to the exact System Settings page.

Why hold and replay instead of passing keys through: a key's character is resolved with the layout that is active when the event is delivered. A letter pressed 5 ms after fn would still come out in the old language.

## Decisions

- **Measure before building the switcher.** The fix depends on whether misses come from key overlap during fn, from system latency, or both. The first tests showed overlap is the whole problem, so the switcher acts exactly on overlaps.
- **Work with macOS, not against it.** An earlier version switched on every fn press and undid macOS's own switch on release. The layout ended right, but macOS's language bubble and menu bar letter showed its own choice, the opposite one. macOS's switching cannot be turned off by an app, and hiding fn from it (at the session tap) or faking an overlap key did not stop it reliably. So FnFix now leaves clean taps to macOS and switches when macOS will cancel.
- **A backup for clean taps.** In two days of real use with 0.3.1, 11 of 119 fn presses still failed: 5 clean taps never switched, 5 switched late (up to 1.7 s), and one had a key held. The cause is unknown. Since 0.3.2, typing after a clean tap is held until macOS switches, and after 500 ms FnFix switches itself. If macOS then switches late as well, that one switch is undone. In 0.3.7 the wait became 200 ms: in two more days of use, macOS missed 48 of 113 clean taps, in streaks (after a miss, the next tap was missed too in 31 of 48 cases), while 63 of its 65 on-time switches came within 200 ms. Four days with 0.3.7 (247 fn presses without another key) left 4 in the wrong language. FnFix ignored a late macOS switch that came in the 50 ms after its own; since 0.3.8 it undoes that one too. Two of the next 53 still switched back without FnFix noticing, so since 0.3.9 it also looks at the language itself for 3 seconds after a tap, and counts taps that end in the old language. From 0.3.7 to 0.3.9 a letter pressed and released during the wait could reach the app release first, because the active tap was turned off while the replayed press was still passing through it. Since 0.3.10 the tap goes off only once replayed keys have come through and no key has passed for 30 ms (`FnFixLoadTest --double-check` tests this). Deleting and retyping wrong letters was rejected (it means remembering text and could delete the wrong thing), and so was reading the screen (it means seeing everything the user writes).
- **Poll the input source instead of only observing the change notification.** Polling at 5 ms during the 3 s window gives a direct latency measurement and works inside the sandbox; outside an fn press nothing is polled.
- **Categories, not key codes.** Enough to tell a fast-typing overlap (letter) from an fn shortcut (arrow, function key).
- **Swift Package Manager and a shell script instead of an Xcode project.** Builds with the Command Line Tools alone and keeps the repository readable.
