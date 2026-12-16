# DS ClipStack

A free clipboard manager for the Mac menu bar, a CopyClip alternative: ⌃⌘V opens your recent copies and saved sets of text and commands for Claude Code, Codex and Grok. Passwords are never kept.

[![Latest release](https://img.shields.io/github/v/release/dstudiolabs/ds-clipstack?label=download&color=C6F43F&labelColor=0E0F12)](https://github.com/dstudiolabs/ds-clipstack/releases)
[![macOS 14.0+](https://img.shields.io/badge/macOS-14.0%2B-0E0F12)](#macos)
[![License: MIT](https://img.shields.io/badge/license-MIT-0E0F12)](LICENSE)

**Download for macOS:** [DS-ClipStack.dmg](https://github.com/dstudiolabs/ds-clipstack/releases/latest/download/DS-ClipStack.dmg) · [all files](https://github.com/dstudiolabs/ds-clipstack/releases)

<p align="center"><img src="docs/demo.gif" width="96%" alt="DS ClipStack in action — animation from dstudio.com.ua/soft"></p>

<p align="center">
  <img src="docs/en-21-clip-set.png" width="46.9%" alt="DS ClipStack — window: command set" title="DS ClipStack — window: command set">
</p>
<p align="center">
  <img src="docs/en-20-clip-history.png" width="46.9%" alt="DS ClipStack — window: history" title="DS ClipStack — window: history">
  <img src="docs/en-24-clip-editor.png" width="46.9%" alt="DS ClipStack — window: new line from a project folder" title="DS ClipStack — window: new line from a project folder">
</p>
<p align="center">
  <img src="docs/en-05-settings-general.png" width="49.1%" alt="DS ClipStack — settings: general" title="DS ClipStack — settings: general">
  <img src="docs/en-02-onboarding-perms.png" width="37.6%" alt="DS ClipStack — first-run setup: permissions" title="DS ClipStack — first-run setup: permissions">
</p>

Press ⌃⌘V and a window opens next to the cursor: history and your sets on the left, entries on the right. Click or press ↩ — the text is pasted into the app you were in.

> **Unofficial app.** Not affiliated with Anthropic, OpenAI or xAI. Claude, ChatGPT, Codex and Grok are trademarks of their owners; the app only pastes the commands you save. By default the commands are the plain `claude`, `codex` and `grok` — the “run without confirmations” flags are opt-in in Settings.

## Features

- **⌃⌘V — window at the cursor** — ↑↓ to select, ↩ to paste, ⌘↩ to copy only, esc to close. The shortcut can be changed in Settings.
- **History without clutter** — Your last 200 copies (or 50, 100, 500, 1000 — your choice). Repeats move to the top, with the source app and time.
- **Sets of entries** — “Folders” of entries: a name plus text or a command. Pin from history in one click; deleted by mistake — hit “Undo”.
- **For AI in the terminal** — Labels for Claude (Claude Code), ChatGPT (Codex CLI) and Grok (Grok CLI). “Choose project folder…” builds cd … && claude for you; “+ ChatGPT” and “+ Grok” make the same folder with another tool.
- **Search everywhere at once** — Looks through history and sets together. Filter by tool to see only Claude, ChatGPT or Grok entries.
- **Move over from CopyClip** — Imports pinned items and history from a copy of the CopyClip database. CopyClip itself stays untouched; password-like items are skipped, duplicates merged.

17 interface languages (follows the system, switchable in Settings), light and dark theme, built-in update check.
Everything runs on your computer — no accounts, no servers of ours.

## Install

### macOS

**Download:** [DS-ClipStack.dmg](https://github.com/dstudiolabs/ds-clipstack/releases/latest/download/DS-ClipStack.dmg) (or [DS-ClipStack.zip](https://github.com/dstudiolabs/ds-clipstack/releases/latest/download/DS-ClipStack.zip)) from the [latest release](https://github.com/dstudiolabs/ds-clipstack/releases) or from
[dstudio.com.ua/soft/ds-clipstack](https://dstudio.com.ua/soft/ds-clipstack/). Open the .dmg and drag **DS ClipStack** to Applications.
The app is signed with a Developer ID and notarized by Apple.

**Homebrew:**

```sh
brew tap dstudiolabs/tap
brew trust dstudiolabs/tap   # Homebrew 5 asks to trust third-party taps once
brew install --cask ds-clipstack
```

Requires macOS 14.0 or later, Apple Silicon or Intel.

## Build from source

This repository holds the macOS app. Needs Xcode Command Line Tools (`xcode-select --install`) and Python 3 —
no Xcode project, no SwiftPM.

```sh
git clone https://github.com/dstudiolabs/ds-clipstack.git
cd ds-clipstack
bin/build.sh clipboard               # → build/clipboard/DS ClipStack.app
bin/build.sh clipboard --universal   # arm64 + x86_64
```

Without a signing certificate the app is signed ad-hoc (`SIGN_ID=-`); set `SIGN_ID="Developer ID Application: …"` to use yours.

Layout: `clipboard/` — the app (`app.conf`, `Sources/`, `i18n/`), `DStudioKit/` — the shared base of DStudio apps
(theme, onboarding, settings, permissions, components, updates), `tools/strings.py` — builds the localizations and stops
the build if a string is missing in any language.

## License

[MIT](LICENSE) © 2026 DStudio. Made in [DStudio](https://dstudio.com.ua) — more free apps: <https://dstudio.com.ua/soft>.

## Українською

**DS ClipStack** — Безкоштовний менеджер буфера обміну для Mac у рядку меню, аналог CopyClip: ⌃⌘V — останні скопійовані рядки й ваші набори тексту та команд для Claude Code, Codex і Grok. Паролі не запам’ятовує.

- macOS 14.0+ (Apple Silicon і Intel): [DS-ClipStack.dmg](https://github.com/dstudiolabs/ds-clipstack/releases/latest/download/DS-ClipStack.dmg) (або [.zip](https://github.com/dstudiolabs/ds-clipstack/releases/latest/download/DS-ClipStack.zip)).
- Через Homebrew: `brew tap dstudiolabs/tap && brew trust dstudiolabs/tap && brew install --cask ds-clipstack`
- Сторінка програми: <https://dstudio.com.ua/soft/ds-clipstack/>

Безкоштовно, відкритий код (MIT). Працює на вашому комп’ютері, без наших серверів.
