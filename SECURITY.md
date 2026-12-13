# Security

Both apps see every key press, the same access a keylogger has. This document states what they do with it and how to verify that.

## GlobeMeter threat model

GlobeMeter needs Input Monitoring and only observes.

| Risk | Mitigation |
| --- | --- |
| Keystrokes written to disk | The on-disk record type has no field that can hold a key code or character. A key code is reduced to a category (`letter`, `arrow`…) inside the tap callback and discarded. A unit test fails if the record gains a field. |
| Keystrokes leaving the machine | No networking code. The app is sandboxed with no network entitlement, so the OS blocks network access. |
| Modifying or injecting input | The event tap is created with `.listenOnly`; it cannot alter, block or post events. |
| Code injection inheriting the permission | Hardened Runtime with library validation; no third-party dependencies, plugins or auto-update. |
| Passwords | In secure text fields macOS enables Secure Input and withholds key events from taps. |
| Data at rest | Records stay in the app's sandbox container. They contain timings, counts, input source IDs and the frontmost app's bundle ID. |

## FnFix threat model

FnFix needs Input Monitoring and Accessibility, because it must hold back and replay keys. It has more power than GlobeMeter, and stores nothing at all.

| Risk | Mitigation |
| --- | --- |
| Keystrokes written to disk | FnFix has no file-writing code. Its only stored setting is one boolean (the fn + letter option) in its sandboxed preferences. |
| Keystrokes kept in memory | Key codes are kept only for keys typed while a switch is in flight, and the buffer is emptied when the switch completes (or after 200 ms). Outside an fn press nothing is buffered. |
| Keystrokes leaving the machine | No networking code; sandboxed with no network entitlement. |
| Altering what you type | Only three changes are possible, all limited to an fn press: a key is delayed and replayed unchanged, the fn flag is removed from a typing key, or an auto-repeat during a switch is dropped. The rules live in `FnSwitchPolicy` and are unit-tested. |
| Other apps abusing replayed events | Replayed events carry a private marker so FnFix does not process them twice; they are ordinary key events otherwise. |
| Code injection inheriting the permission | Hardened Runtime, no third-party dependencies, plugins or auto-update. |
| Passwords | In secure text fields macOS enables Secure Input and withholds key events from taps. |

## Out of scope

An attacker with root or the ability to bypass SIP can read any process's memory or install their own keylogger; this app adds nothing to that.

## Verify it yourself

`scripts/security-check.sh` runs the checks below automatically and runs in CI on every push. Releases are built in GitHub Actions and carry a build provenance attestation:

```bash
gh attestation verify FnFix-<version>.dmg --repo ItayLichtenstein/globe-key-language-fix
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

## Reporting

Open a GitHub issue, or a private security advisory for anything sensitive.
