# ClipStash

**A private clipboard history for your Mac. Find anything you've copied and paste it again with one shortcut.**

[![Build](https://github.com/Monem-Benjeddou/ClipStash/actions/workflows/build.yml/badge.svg)](https://github.com/Monem-Benjeddou/ClipStash/actions/workflows/build.yml)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-lightgrey)
![Apple Silicon and Intel](https://img.shields.io/badge/Mac-Apple%20Silicon%20%7C%20Intel-lightgrey)

Your Mac normally remembers only the last thing you copied. ClipStash remembers the rest: text, links, images and files, each with the app it came from. Press **⇧⌘V** in any app, type a word or two, and press Return to paste.

It has no account, no cloud sync and no analytics. Your history stays on your Mac.

![The ClipStash library on macOS 26, with clips grouped by day, filters in the sidebar and a preview of a copied code snippet](docs/screenshots/library.jpg)

[Install](#install) · [Features](#features) · [Keyboard shortcuts](#keyboard-shortcuts) · [Privacy and security](#privacy-and-security) · [Reliability](#reliability) · [Build from source](#build-from-source) · [Help](#help)

## Features

### Paste without leaving your app

![The Quick Paste panel in Liquid Glass, with a search field, type filters, a list of clips and a preview](docs/screenshots/quick-paste.jpg)

- **Quick Paste (⇧⌘V)** opens over whatever you're doing. Search, pick a clip, and it's pasted where you were typing. ⌘K shows everything else you can do with a clip.
- **Paste several clips in order.** Pick a few and ClipStash pastes them one after another, with Tab or a new line between them. Handy for forms and spreadsheets.
- **Paste it the way you need it:** trimmed, in another letter case, as tidy or one-line JSON, or as a link without its tracking parameters.

### Find things again

- **Browse your library** by type, by pinned items or by source app, grouped by day. Press Space for Quick Look.
- **Search the text inside images.** Text recognition runs on your Mac, and you can copy the text it finds.
- **Pin and name** the things you use often, like an office address or a standard reply. Pinned clips are never removed automatically.
- **No duplicates.** Copy the same thing again and it moves to the top. Deleted something by mistake? ⌘Z brings it back.

### Fits in with your Mac

- **Liquid Glass on macOS 26**, and the standard look on macOS 14 and 15.
- **Lives in the menu bar.** Close the window and it keeps working.
- **Works with Shortcuts and Spotlight:** get the latest clip, search your history, copy a clip, pause or resume capturing, or open Quick Paste.
- **Adjustable.** Change the shortcut, history size, menu size, automatic pasting, Dock icon and launch at login in Settings.

## Install

ClipStash needs macOS 14 or later and runs on both Apple Silicon and Intel Macs.

### While this repository is private

You need access to the repository and the [GitHub CLI](https://cli.github.com), signed in with `gh auth login`. This downloads the latest release and checks it before unpacking:

```sh
gh release download -R Monem-Benjeddou/ClipStash -p 'ClipStash-mac.zip*'
shasum -a 256 -c ClipStash-mac.zip.sha256 && ditto -x -k ClipStash-mac.zip .
```

Then move `ClipStash.app` to your Applications folder and open it.

You can also download the zip from the [latest release](https://github.com/Monem-Benjeddou/ClipStash/releases/latest) in your browser.

### If the repository is public

One command installs ClipStash, and running it again updates it. It checks the download's checksum and signature first. You can [read the script](install.sh) before you run it.

```sh
curl -fsSL https://raw.githubusercontent.com/Monem-Benjeddou/ClipStash/main/install.sh | bash
```

### The first time you open it

ClipStash isn't notarized by Apple, so macOS may block the first launch if you downloaded it in a browser.

- **macOS 15 or later:** close the warning, open **System Settings › Privacy & Security**, scroll down and click **Open Anyway**.
- **macOS 14:** right-click the app, choose **Open**, then click **Open** again.

To let ClipStash paste for you, allow **Accessibility** access in **Settings › General**. This is optional. Without it, choosing a clip copies it and you press ⌘V yourself.

## Keyboard shortcuts

You don't need to memorize these. They're also in the app's menus, and ⌘K lists them in Quick Paste.

<details>
<summary><strong>Show all shortcuts</strong></summary>

**Quick Paste**

| Key | Action |
|-----|--------|
| ↩ / ⇧↩ | Paste / paste as plain text |
| ⌘↩ | Copy without pasting |
| ⌘1 to ⌘9 | Paste item 1 to 9 |
| ⌘-click, ⇧↑ / ⇧↓ | Pick items to paste in order; ↩ pastes them with Tab between, ⌥↩ with new lines |
| ⌘K | All actions for the selected item (Paste As, Rename, Copy Text from Image…) |
| Tab / ⇧Tab | Next / previous filter |
| ⌘↑ / ⌘↓ | First / last item |
| ⌘O | Open the link, or show the files in Finder |
| ⌘R | Rename |
| ⌘P | Pin or unpin |
| ⌃X, or ⌘⌫ when the search is empty | Delete |
| ⌘Z | Undo the last delete |
| ⌘, | Settings |
| esc | Clear the search, then close |

**Library**

| Key | Action |
|-----|--------|
| ⌘1 to ⌘6 | All Items, Pinned, Text, Links, Images, Files |
| ↩ or ⌘C | Copy the selected item (⌘C copies selected text instead when there is some) |
| ⇧⌘C | Copy as plain text |
| Space or ⌘Y | Quick Look |
| ⌘O | Open link / show in Finder |
| ⌘R | Rename |
| ⌘P | Pin or unpin |
| ⌘⌫ | Delete (⌘Z undoes it) |
| ⌥⌘P | Pause or resume capturing |

**Menu bar menu:** ⌘1 to ⌘9 paste one of the recent items (5 by default; change the menu size in Settings › General).

</details>

## Privacy and security

| Question | Answer |
|---|---|
| Does anything leave my Mac? | No. The app contains no networking code. If you open a link from your history, it opens in your browser. |
| Are passwords saved? | Not when the app you copy from marks them as concealed, as password managers commonly do (see [nspasteboard.org](http://nspasteboard.org)). Common password managers are also ignored by default. |
| What about API keys and one-time codes? | Clips that look like API keys, one-time codes or card numbers are hidden in lists and deleted after 10 minutes. You can change the time, or pin one to keep it. They are never handed to Shortcuts. |
| Can I keep an app out of my history? | Yes. Add it in **Settings › Privacy**. You can also pause capturing (⌥⌘P) or skip only the next copy from the menu bar. |
| What permissions does it need? | Only Accessibility, and only if you want it to paste for you. |
| Is the history encrypted? | ClipStash doesn't encrypt it. The files are protected by your Mac account, and by FileVault if it's turned on. |

Secret detection works by recognizing common patterns, so it can miss some. For sensitive work, add the app to the ignore list or pause capturing.

### Where your data lives

Everything is in `~/Library/Application Support/ClipStash/`: text and details in `history.json`, and copied images in `images/`. To erase it all, quit ClipStash and delete that folder.

## Reliability

Your history should survive a crash, a full disk or a damaged file. In short: ClipStash reopens itself after a crash, saves in a way that can't leave a half-written file, and tells you when something goes wrong.

<details>
<summary><strong>Show the details</strong></summary>

- **Crashes are caught, and ClipStash comes back.**
  - If ClipStash crashes (a runtime error, a memory error or an uncaught exception), it records what happened and reopens itself, then tells you it was reopened.
  - If it stops responding for 45 seconds, it's restarted the same way. A short freeze is only logged.
  - **Safe mode.** If it crashes twice in a row within two minutes of starting, it starts in safe mode: capturing starts paused until you click **Resume Capturing**. Your history stays as it is.
  - A third quick crash stops the automatic reopening, so a crash loop can't run forever.
- **Only one copy runs.** Opening a second copy (say, one in Downloads) brings the running one forward instead of starting another.
- **Your history is never wiped by a bad file.** If `history.json` can't be read, it's renamed to `history-unreadable-<date>.json` and kept. ClipStash starts a new history and tells you what happened.
- **Saves are crash-safe.** Each write replaces the file in a single step. Writes happen one at a time, so an older save can't overwrite a newer one, and the latest state is saved when you quit.
- **Save failures are shown.** If the disk is full or the folder isn't writable, a banner says so instead of failing silently.
- **Your clipboard is safe on failure.** If an image's file is missing, or none of a copied file list exists anymore, ClipStash reports it and leaves your current clipboard untouched. If only some files are missing, the remaining ones are copied and you get a warning.
- **Shortcut conflicts are shown.** If another app already uses the shortcut, ClipStash says so in the window and in Settings, and you can pick another one.
- **Large images don't freeze the app.** They're converted and fingerprinted on a background queue. Items over the size limits (5 MB of text, 25 MB per image) are skipped.
- **Logging.** Errors are logged to the unified log:
  ```sh
  log stream --predicate 'subsystem == "dev.clipstash.ClipStash"'
  ```

</details>

## Build from source

You need Xcode 26 or later (its SDK brings Liquid Glass and compiles the String Catalog) and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). The tests only need a Swift 6 toolchain, so the Command Line Tools are enough for `swift test`.

`build.sh` generates `ClipStash.xcodeproj` from `project.yml`. To work in Xcode, run `xcodegen generate` and open the project; it isn't committed, so regenerate it after adding files.

```sh
git clone https://github.com/Monem-Benjeddou/ClipStash.git
cd ClipStash
./build.sh            # → build/ClipStash.app (universal: arm64 + x86_64)
./build.sh 1.2.0      # same, with the version number set
```

`build.sh` signs with `$SIGN_IDENTITY` if set. Otherwise it uses a local certificate named "… Local Signing" from your keychain, or falls back to ad-hoc signing. A stable certificate means the Accessibility permission isn't lost after each rebuild.

Run the tests with `swift test`.

### Project layout

| File | Purpose |
|------|---------|
| `HistoryStore.swift` | Watches the clipboard, de-duplicates, and saves history |
| `QuickPanel.swift` | The ⇧⌘V panel, which takes keyboard focus without pulling focus away from the app you're in |
| `LibraryView.swift` | Main window: sidebar, list, and preview |
| `Components.swift` | Shared rows, thumbnails, previews, and icon caches |
| `Transforms.swift` | "Paste as" conversions and secret detection |
| `Intents.swift` | Shortcuts actions (App Intents) |
| `Resources/AppIcon.icon` | The app icon, made of layers Icon Composer can open (Liquid Glass on macOS 26) |
| `project.yml` | The Xcode project (app target), generated with XcodeGen |
| `Resources/Localizable.xcstrings` | String Catalog. `build.sh` adds new strings to it; add a language in Xcode to translate |
| `Tests/` | Unit tests (`swift test`). The store tests use a temporary folder and a private clipboard |
| `Settings.swift` | Preferences and the Settings window |
| `HotKey.swift` | Global shortcut (Carbon) and the auto-paste keystroke |

## Releasing

Every push and pull request is tested and built by [GitHub Actions](.github/workflows/build.yml). Pushing a version tag also publishes a release with the app and its SHA-256 checksum:

```sh
git tag v1.5 && git push origin v1.5
```

To sign releases with your own certificate, add two repository secrets: `MAC_CERT_P12` (the `.p12` file, base64-encoded) and `MAC_CERT_PASSWORD`. Without them, releases are signed ad hoc, and macOS may ask for Accessibility access again after an update.

## Help

Found a bug or have an idea? [Open an issue](https://github.com/Monem-Benjeddou/ClipStash/issues) with your macOS version, your ClipStash version and the steps to reproduce it. Please remove anything private from screenshots and logs first.

## License

Proprietary. All rights reserved. See [LICENSE](LICENSE).
