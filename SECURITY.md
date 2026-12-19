# Security

Both apps have the permission a keylogger has. GlobeMeter sees every key press; FnFix sees letters only while an fn press is being handled. This document states what they do with what they see and how to verify that.

## GlobeMeter threat model

GlobeMeter needs Input Monitoring and only observes.

| Risk | Mitigation |
| --- | --- |
| Keystrokes written to disk | The on-disk record type has no field that can hold a key code or character. A key code is reduced to a category (`letter`, `arrow`…) inside the tap callback and discarded. A unit test fails if the record gains a field. |
| Keystrokes leaving the machine | No networking code. The app is sandboxed with no network entitlement, so the OS blocks network access. |
| Modifying or injecting input | The event tap is created with `.listenOnly`; it cannot alter, block or post events. |
| Code injection inheriting the permission | Hardened Runtime with library validation; no third-party dependencies, plugins or auto-update. |
| Passwords | In secure text fields macOS enables Secure Input and withholds key events from taps. This covers password fields only: a password typed into an ordinary text field, or one shown with "show password", is typed like any other text. |
| Data at rest | Records stay in the app's sandbox container. They contain timings, counts, input source IDs and the frontmost app's bundle ID. |

## FnFix threat model

FnFix needs Input Monitoring and Accessibility, because it must hold back and replay keys. It has more power than GlobeMeter, and stores no keys or text, only settings and the counts described below.

| Risk | Mitigation |
| --- | --- |
| Keystrokes written to disk | FnFix has no file-writing code. Its sandboxed preferences hold only settings (such as the fn + letter option) and the report's counts. |
| Seeing what you type | Two event taps. A listen-only tap sees only modifier keys (fn, Shift, Control, Option, Command) and cannot change or delay anything. The tap that can hold keys back is turned on when fn goes down and off again once the switch is done, usually within a fraction of a second. The rest of the time FnFix does not see letters at all. |
| Converting selected text | Only when you press fn+Shift or choose the menu item: with nothing selected, FnFix first selects back to the start of the line (Shift-Command-Left, or Right in a right-to-left line) and later pastes that part back with only its end converted. It sends Command-C, converts the copied text in memory (`LayoutConverter`, unit-tested), puts it on the clipboard marked as transient (clipboard history apps skip it), sends Command-V, and half a second later puts back what the clipboard held before. That earlier content is kept in memory for that half second only. The Services item gets only the selected text, only when you choose it. Nothing is written to disk. |
| Keystrokes kept in memory | Key codes are kept only for keys typed while a switch is in flight, and the buffer is emptied when the switch completes (or after one second). After fn is tapped alone, typing is held until macOS switches, for at most 0.2 seconds before FnFix switches instead. At any other time nothing is buffered. |
| Keystrokes leaving the machine | No networking code; sandboxed with no network entitlement. |
| The report | FnFix keeps counts of how fn presses turned out (`SwitchCounts`: switched on time, late, by FnFix, and so on) in its sandboxed preferences. A unit test fails if anything but a number is added. "Report a problem" opens a Google form in the browser with these counts, the number of keyboard languages and the FnFix and macOS versions in its address, so Google receives them when the form opens. That happens only when the user picks the item. FnFix itself cannot connect. |
| Altering what you type | Only three changes are possible, all limited to an fn press and the moment after it: a key is delayed and replayed unchanged, the fn flag is removed from a typing key, or an auto-repeat during a switch is dropped. The rules live in `FnSwitchPolicy` and are unit-tested. |
| Other apps abusing replayed events | Replayed events carry a private marker so FnFix does not process them twice; they are ordinary key events otherwise. |
| Code injection inheriting the permission | Hardened Runtime, no third-party dependencies, plugins or auto-update. |
| Passwords | In secure text fields macOS enables Secure Input and withholds key events from taps. This covers password fields only: a password typed into an ordinary text field, or one shown with "show password", is typed like any other text. |

## Out of scope

An attacker with root or the ability to bypass SIP can read any process's memory or install their own keylogger; this app adds nothing to that.

## Verify it yourself

`scripts/security-check.sh` runs the checks below automatically and runs in CI on every push. Releases are built in GitHub Actions and carry a build provenance attestation:

```bash
gh attestation verify FnFix.dmg --repo ItayLichtenstein/globe-key-language-fix
```

Manual checks:

```bash
# Entitlements: only the sandbox, nothing else
codesign -d --entitlements - build/GlobeMeter.app
codesign -d --entitlements - build/FnFix.app

# Hardened runtime flag ("runtime") is set
codesign -dv build/FnFix.app 2>&1 | grep flags

# FnFix writes no files
grep -rnE "FileManager|FileHandle|write\(" Sources/FnFix/

# No networking APIs in the source
grep -rnE "URLSession|Network|socket|NWConnection" Sources/

# What is actually stored
cat ~/Library/Containers/local.globe-key-language-fix.GlobeMeter/Data/Library/Application\ Support/GlobeMeter/records.jsonl
```

## Code signing

Released apps are signed with the project's self-signed certificate "FnFix Self-Signed" (SHA-1 `13FB51469A00077A8B8DE7A7C032D6D2F3B9D6B1`). It is not an Apple certificate, so macOS still asks for approval the first time; its only job is to keep FnFix's identity the same across versions, so macOS keeps its permissions after an update. The private key is kept as an encrypted GitHub Actions secret. Check a copy with:

```bash
codesign -d -r- /Applications/FnFix.app
```

The designated requirement must name `certificate leaf = H"13fb51469a00077a8b8de7a7c032d6d2f3b9d6b1"`.

## Reporting

Use the [short form](https://docs.google.com/forms/d/e/1FAIpQLScWWSUUB86P1a4CI8j_UqkxR4S0hHkTkjy2crQNuorQE8jE9Q/viewform), a GitHub issue, or a private security advisory for anything sensitive.
