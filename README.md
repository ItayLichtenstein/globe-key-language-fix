# globe-key-language-fix

On macOS, the fn/🌐 key switches the input language only when it is **released**, and only if no other key was pressed while it was held. When typing fast, the next key often goes down before fn comes up, so the switch is cancelled (or a fn shortcut fires) and text comes out in the wrong language.

This project measures the problem first, then fixes it.

## Status

| Stage | State |
| --- | --- |
| **GlobeMeter**: measure how often and why the switch fails | ✅ working |
| Switcher: switch on press, handle fn + letter | planned, shaped by the measurements |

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
scripts/build-app.sh
open build/GlobeMeter.app
```

Grant **Input Monitoring** when asked (System Settings → Privacy & Security). Ad-hoc signed builds must be re-approved after each rebuild.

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
Sources/GlobeMeterCore   pure logic: key categories, episode state machine, record format
Sources/GlobeMeter       macOS glue: event tap, input source, log file, menu
Tests/                   unit tests (Swift Testing)
analysis/                analysis script (Python, standard library only)
scripts/                 build and test scripts
```

See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## License

[MIT](LICENSE)
