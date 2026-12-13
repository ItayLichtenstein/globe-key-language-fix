## [⬇️ Download FnFix](https://github.com/ItayLichtenstein/globe-key-language-fix/releases/latest/download/FnFix.dmg)

1. Open the downloaded **FnFix.dmg** and drag **FnFix** to **Applications**.
2. Double-click **Open FnFix** in the same window. macOS shows a warning the first time: click **Done**.
3. Double-click **Privacy & Security** in the same window, scroll down and click **Open Anyway**.
4. FnFix opens a short setup (two switches) and tells you when it is ready.

<details>
<summary>For developers: verify the file (not needed to install)</summary>

FnFix is open source. This file is built by GitHub Actions from the tagged source code. In Terminal, from the folder with the downloaded file:

```bash
cd ~/Downloads
gh attestation verify FnFix.dmg --repo ItayLichtenstein/globe-key-language-fix
```

This needs the [GitHub CLI](https://cli.github.com) and a GitHub login.
</details>

The *Source code* files below are for developers.
