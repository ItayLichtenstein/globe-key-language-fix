# FnFix: a fix for the fn (🌐) language key on Mac

You press fn/🌐 to change language, start typing, and the text still comes out in the wrong language. FnFix is a small, free Mac app that fixes that.

![Without FnFix: fn was ignored and "akuo" was typed. With FnFix: the Hebrew word was typed.](docs/before-after.svg)

### [⬇️ Download FnFix](https://github.com/ItayLichtenstein/globe-key-language-fix/releases/latest/download/FnFix.dmg)

Free · macOS 14 or later, Apple silicon or Intel · [How to install or update](https://itaylichtenstein.github.io/globe-key-language-fix/#en)

- **Nothing to learn.** Press fn as usual. FnFix runs quietly in the menu bar and opens with your Mac.
- **Private.** FnFix never connects to the internet and never saves what you type. It can't see what you type in password fields: macOS hides it. [How to check that](SECURITY.md)
- **What you see is what you download.** GitHub builds the file automatically from the code on this page, and it is scanned for viruses every week. [Scan results](https://github.com/ItayLichtenstein/globe-key-language-fix/actions/workflows/safety.yml)
- **Why does macOS warn about it?** FnFix is not checked by Apple, so macOS asks you to approve it when you install it. It doesn't mean that anything dangerous was found.

<div dir="rtl">

### בעברית

לוחצים fn/🌐 כדי להחליף שפה, מתחילים לכתוב, והטקסט עדיין יוצא בשפה הלא נכונה? FnFix היא אפליקציה קטנה וחינמית למק שמתקנת את זה.

**[⬇️ להורדת FnFix](https://github.com/ItayLichtenstein/globe-key-language-fix/releases/latest/download/FnFix.dmg)** · חינם, לכל מק עם macOS 14 ומעלה · [הוראות התקנה ועדכון](https://itaylichtenstein.github.io/globe-key-language-fix/#he)

- **אין מה ללמוד.** לוחצים fn כרגיל. FnFix פועלת ברקע ונפתחת עם המק.
- **פרטית.** FnFix לא מתחברת לאינטרנט ולא שומרת את מה שכותבים. היא גם לא רואה מה כותבים בשדות סיסמה, כי המק מסתיר את זה. [איך אפשר לוודא?](https://itaylichtenstein.github.io/globe-key-language-fix/#he)
- **מה שרואים זה מה שמורידים.** GitHub מכין את הקובץ אוטומטית מהקוד שגלוי בדף הזה, והוא נסרק לווירוסים כל שבוע. [לתוצאות הסריקה](https://github.com/ItayLichtenstein/globe-key-language-fix/actions/workflows/safety.yml)
- **למה המק מציג אזהרה?** המק מציג אותה על אפליקציות שלא עברו בדיקה של אפל. היא לא אומרת שנמצא משהו מסוכן.

</div>

---

# Technical details

[![CI](https://github.com/ItayLichtenstein/globe-key-language-fix/actions/workflows/ci.yml/badge.svg)](https://github.com/ItayLichtenstein/globe-key-language-fix/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![Open source](https://img.shields.io/badge/open%20source-100%25-brightgreen)
![Dependencies: none](https://img.shields.io/badge/dependencies-none-brightgreen)

## How FnFix works

macOS switches the layout when fn is released, but cancels the switch if another key was down at any moment fn was held. When typing fast that happens often. Now and then macOS also switches late, or not at all, after a clean tap. FnFix steps in only then:

- **fn tapped alone:** macOS switches as usual, with its own language bubble. If you start typing before it has switched, the letters are held back and come out in the new language. If macOS has not switched after half a second, FnFix switches instead.
- **fn + letter** (pressed together): macOS would cancel, so FnFix switches right away. The letter is held back for the few milliseconds the switch takes and comes out in the new language, instead of running an fn+letter shortcut (e.g. fn+N). To keep the shortcuts instead, turn on **Help → Allow fn + letter keyboard shortcuts** in the menu.
- **A key still held when fn goes down** (fast typing): macOS would cancel, so FnFix switches when fn is released.
- **fn + arrow, Delete, F-keys, or fn + Control/Option/Command/Shift** are shortcuts: FnFix does nothing and they keep their meaning.
- With 3 or more layouts, FnFix picks the previously used layout, like macOS does.
- If FnFix is quit, the key simply behaves as stock macOS.

### Report

**Help → Report a problem…** opens a short Google form in the browser, with a report already filled in: how many fn presses switched on time, late, or only thanks to FnFix. It contains counts only (no keys, text or app names). FnFix itself has no network access; the browser opens the form, and nothing is opened unless you choose this item. In 0.3.5 and earlier the item is called **Something wrong? Copy report** and copies the same text.

### Limitations

- If 🌐 is set to something other than Change Input Source (emoji, dictation, nothing), FnFix still switches the language half a second after an fn tap.
- Works with macOS's 🌐 key setting **Press 🌐 key to: Change Input Source** (the usual setting when you have more than one language). FnFix rescues the switches that setting misses.
- Unless **Allow fn + letter keyboard shortcuts** is on, fn + letter system shortcuts (fn+N, fn+E, fn+F…) do not run.
- Needs a keyboard whose fn key reaches macOS as fn (Apple keyboards do; many third-party keyboards handle fn in hardware).
- Tested with Hebrew and English layouts. Input methods for Chinese, Japanese and Korean are untested.
- Does not change Caps Lock or Control-Space switching.
- macOS 14 or later.

## Findings so far

In a typing test of 142 fn presses, 77% did not switch the language. Every miss came from key overlap: a letter pressed before fn was released (82%), or a key still held when fn went down (17%). When macOS did switch, it took about 29 ms after release, so the system is not slow; it is the release-only, cancel-on-overlap rule. Real-use numbers will replace these.

Existing tools ([GlobeSwitch](https://github.com/sic1987/GlobeSwitch), [Globe](https://github.com/coolswood/globe), Karabiner-Elements `to_if_alone`) also switch on release and cancel on overlap, so they miss the same cases.

### Verify the download

The disk image is built by [GitHub Actions](https://github.com/ItayLichtenstein/globe-key-language-fix/actions/workflows/release.yml) from the tagged commit, not on a personal machine, and comes with a signed [build provenance attestation](https://docs.github.com/actions/security-for-github-actions/using-artifact-attestations). To check that a download was built from this source:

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
