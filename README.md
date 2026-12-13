# globe-key-language-fix

[![CI](https://github.com/ItayLichtenstein/globe-key-language-fix/actions/workflows/ci.yml/badge.svg)](https://github.com/ItayLichtenstein/globe-key-language-fix/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![Open source](https://img.shields.io/badge/open%20source-100%25-brightgreen)
![Dependencies: none](https://img.shields.io/badge/dependencies-none-brightgreen)

**[⬇️ Download FnFix](https://github.com/ItayLichtenstein/globe-key-language-fix/releases/latest/download/FnFix.dmg)**, free and open source.

On macOS, the fn/🌐 key switches the input language only when it is **released**, and only if no other key was pressed while it was held. When typing fast, the next key often goes down before fn comes up, so the switch is cancelled (or a fn shortcut fires) and text comes out in the wrong language.

This project measures the problem, then fixes it.

## Status

| Stage | State |
| --- | --- |
| **GlobeMeter**: measure how often and why the switch fails | ✅ working |
| **FnFix**: switch on press, handle fn + letter | ✅ released, in daily testing |

## Findings so far

In a typing test of 142 fn presses, 77% did not switch the language. Every miss came from key overlap: a letter pressed before fn was released (82%), or a key still held when fn went down (17%). When macOS did switch, it took about 29 ms after release, so the system is not slow; it is the release-only, cancel-on-overlap rule. Real-use numbers will replace these.

Existing tools ([GlobeSwitch](https://github.com/sic1987/GlobeSwitch), [Globe](https://github.com/coolswood/globe), Karabiner-Elements `to_if_alone`) also switch on release and cancel on overlap, so they miss the same cases.

## FnFix

A menu bar app that switches the keyboard layout the moment fn goes **down**.

- **One tap** goes back to the previously used layout; **quick repeated taps** walk through the rest, like Command-Tab. With two layouts this is a plain toggle.

- Keys typed while the switch is in flight (1–30 ms) are held back and replayed once the new layout is active, so they come out in the new language.
- **fn + letter** switches and types the letter instead of running the fn shortcut (e.g. fn+N). This can be turned off in the menu.
- **fn + arrow, Delete, F-keys, or fn + Control/Option/Command/Shift** keep their meaning: the switch is reverted and the keys pass through unchanged.
- If macOS is still set to switch on fn as well, FnFix undoes that second switch, so no settings change is required.

### Limitations

- With the fn + letter option on, fn + letter system shortcuts (fn+N, fn+E, fn+F…) do not run.
- Needs a keyboard whose fn key reaches macOS as fn (Apple keyboards do; many third-party keyboards handle fn in hardware).
- Tested with Hebrew and English layouts. Input methods for Chinese, Japanese and Korean are untested.
- Does not change Caps Lock or Control-Space switching.
- macOS 14 or later.

### Install

1. [Download FnFix.dmg](https://github.com/ItayLichtenstein/globe-key-language-fix/releases/latest/download/FnFix.dmg) and open it.
2. Drag **FnFix** onto **Applications**.
3. Double-click **Open FnFix** in the same window. The app is not notarized by Apple, so macOS shows a warning the first time: click **Done**.
4. Double-click **Privacy & Security** in the same window, scroll down and click **Open Anyway**.
5. A short setup, in English or Hebrew, asks for two permissions one at a time: **Input Monitoring** (to see fn) and **Accessibility** (to replay keys). macOS does not let apps grant themselves these.

**Updating:** in FnFix's menu, **Check for Updates…** opens the download page (FnFix itself never connects to the network). Quit FnFix, download the new version, drag it to Applications and click **Replace**. Releases are signed with the project's own certificate, so macOS keeps FnFix's permissions across updates.

FnFix then starts with your Mac (switch it off in the menu).

### Verify the download

The disk image is built by [GitHub Actions]({R}/actions/workflows/release.yml) from the tagged commit, not on a personal machine, and comes with a signed [build provenance attestation](https://docs.github.com/actions/security-for-github-actions/using-artifact-attestations). To check that a download was built from this source:

```bash
gh attestation verify FnFix.dmg --repo ItayLichtenstein/globe-key-language-fix
```

Every push also runs [`scripts/security-check.sh`](scripts/security-check.sh), which fails the build unless: there are no dependencies and no networking APIs, FnFix has no file-writing code, the App Sandbox is the only entitlement, the hardened runtime is on, and only system libraries are linked. See [SECURITY.md](SECURITY.md).

### Build from source

```bash
scripts/make-dmg.sh        # app + disk image in build/
scripts/build-app.sh FnFix && open build/FnFix.app   # app only
```

## GlobeMeter

A menu bar app that records, for every fn press, only timings and counts:

- whether the input source changed, and how long after press/release
- whether another key or modifier was pressed while fn was held, and the key's category (letter, arrow, digit…)
- how many letter keys were typed before the switch (i.e. in the wrong language)
- backspaces afterwards, retries, the frontmost app

It never records which key was pressed. See [SECURITY.md](SECURITY.md).

### Build and run

Requires macOS 14+ and the Xcode Command Line Tools (full Xcode not needed).

```bash
scripts/build-app.sh GlobeMeter
open build/GlobeMeter.app
```

Grant **Input Monitoring** when asked (System Settings → Privacy & Security). Builds from source are ad-hoc signed and must be re-approved after each rebuild; released builds are signed with the project certificate and keep their approval.

Menu: a press counter, **Mark a missed switch** (ground truth for when a miss is noticed), pause, open data folder.

### Analyse

```bash
python3 analysis/analyze.py
```

### Test

```bash
scripts/test.sh
```

## Project layout

```
Sources/GlobeMeterCore   pure logic: key categories, episode state machine, record format, switch policy
Sources/GlobeMeter       measurement app: listen-only event tap, input source, log file, menu
Sources/FnFix       switcher app: active event tap, input source switching, setup window
Tests/                   unit tests (Swift Testing)
analysis/                analysis script (Python, standard library only)
scripts/                 build and test scripts
```

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## License

[MIT](LICENSE)
