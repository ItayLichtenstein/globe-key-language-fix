# Security

GlobeMeter needs Input Monitoring, the same permission a keylogger needs. This document states what it does with it and how to verify that.

## Threat model

| Risk | Mitigation |
| --- | --- |
| Keystrokes written to disk | The on-disk record type has no field that can hold a key code or character. A key code is reduced to a category (`letter`, `arrow`…) inside the tap callback and discarded. A unit test fails if the record gains a field. |
| Keystrokes leaving the machine | No networking code. The app is sandboxed with no network entitlement, so the OS blocks network access. |
| Modifying or injecting input | The event tap is created with `.listenOnly`; it cannot alter, block or post events. |
| Code injection inheriting the permission | Hardened Runtime with library validation; no third-party dependencies, plugins or auto-update. |
| Passwords | In secure text fields macOS enables Secure Input and withholds key events from taps. |
| Data at rest | Records stay in the app's sandbox container. They contain timings, counts, input source IDs and the frontmost app's bundle ID. |

## Out of scope

An attacker with root or the ability to bypass SIP can read any process's memory or install their own keylogger; this app adds nothing to that.

## Verify it yourself

```bash
# Entitlements: only the sandbox, nothing else
codesign -d --entitlements - build/GlobeMeter.app

# Hardened runtime flag ("runtime") is set
codesign -dv build/GlobeMeter.app 2>&1 | grep flags

# No networking APIs in the source
grep -rnE "URLSession|Network|socket|NWConnection" Sources/

# What is actually stored
cat ~/Library/Containers/local.globe-key-language-fix.GlobeMeter/Data/Library/Application\ Support/GlobeMeter/records.jsonl
```

## Reporting

Open a GitHub issue, or a private security advisory for anything sensitive.
