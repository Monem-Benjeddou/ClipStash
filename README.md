# ClipStash

[![Build](https://github.com/Monem-Benjeddou/ClipStash/actions/workflows/build.yml/badge.svg)](https://github.com/Monem-Benjeddou/ClipStash/actions/workflows/build.yml)
[![Release](https://img.shields.io/github/v/release/Monem-Benjeddou/ClipStash)](https://github.com/Monem-Benjeddou/ClipStash/releases/latest)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-lightgrey)

A clipboard history app for macOS. Search everything you've copied and paste it again from anywhere with one shortcut. It keeps everything on your Mac.

![ClipStash's library window with history filtered by type and source app, and a preview of a copied code snippet](docs/screenshots/library.jpg)

| Quick Paste (⇧⌘V) | |
|---|---|
| ![The Quick Paste panel with search, filters, and keyboard shortcuts](docs/screenshots/quick-paste.jpg) | Opens over any app. Type to search, use ↑↓ to choose an item, and press ↩ to paste it where you were working. |

## Why not just Spotlight's clipboard?

macOS 26 keeps a short clipboard history in Spotlight. ClipStash is private by default (it skips passwords and deletes secrets on its own), keeps your history as long as you want, lets you pin and name things, and pastes several items in order.

## Features

- **Quick Paste (⇧⌘V).** A Spotlight-style panel opens over any app. Type to search, press ↩ to paste. ⌘K shows every action with its shortcut.
- **Paste several items in order.** ⌘-click or ⇧↑/⇧↓ to pick items, then ↩ pastes them one after another with Tab between them (good for forms and spreadsheets), or ⌥↩ with a new line.
- **Paste as…** trimmed, a link without its tracking junk (`utm_`, `fbclid`, `si`…), upper or lower case, title case, pretty or one-line JSON.
- **Secrets delete themselves.** API keys, one-time codes and card numbers that apps don't mark as concealed are hidden in lists and deleted after 10 minutes (change it in Settings › Privacy). Pin one to keep it.
- **Finds text inside images.** Screenshots are searchable by the words in them, and you can copy that text. Recognition runs on your Mac.
- **Named items.** Give a pinned item a name ("Home address") and search for it like a snippet.
- **Library window.** Browse by type (Text, Links, Images, Files), by pinned items, or by the app you copied from. Each item has a full preview and Quick Look (Space).
- **Keeps what you copy.** Plain and formatted text, links, images, and files, each with the app it came from. Copying the same thing again moves it to the top instead of creating a duplicate.
- **Pinned items** are never removed automatically. Deletes can be undone with ⌘Z.
- **Shortcuts actions.** Get Latest Clip, Search Clipboard History, Copy Clip, Pause or Resume Capturing, and Open Quick Paste, for the Shortcuts app and Spotlight. Clips that look like secrets are never handed to a shortcut.
- **Liquid Glass on macOS 26** when built with the macOS 26 SDK. On macOS 14 and 15 it keeps the standard look.
- **Lives in the menu bar.** Close the window and ClipStash leaves the Dock but keeps capturing; reopen it from the menu bar.
- **Privacy.**
  - Anything an app marks as concealed (passwords from password managers, per the [nspasteboard.org](http://nspasteboard.org) markers) is never saved.
  - You can ignore specific apps entirely. Common password managers are ignored by default.
  - You can pause capturing at any time (⌥⌘P), or skip just the next copy (**Ignore Next Copy** in the menu bar menu).
  - Nothing leaves your Mac.
- **Settings.**
  - history size (100 items up to unlimited)
  - the Quick Paste shortcut
  - launch at login
  - showing the app in the Dock while its window is open
  - auto-paste
  - the menu bar menu's size (Compact, Standard or Large: how many clips it lists and how wide it gets)

## Keyboard shortcuts

Every shortcut is also listed in the menus (the **Item** menu in the library, ⌘K in Quick Paste).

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

## Install

**Quickest:** paste this into Terminal. It downloads the latest release, checks its checksum and signature, and installs it into Applications without the "unidentified developer" warning ([read the script first](install.sh)):

```sh
curl -fsSL https://raw.githubusercontent.com/Monem-Benjeddou/ClipStash/main/install.sh | bash
```

Run the same command again later to update.

**Or install it yourself:**

1. Download `ClipStash-mac.zip` from the [latest release](https://github.com/Monem-Benjeddou/ClipStash/releases/latest) and unzip it.
2. Move `ClipStash.app` to `/Applications`.
3. Open it. ClipStash isn't notarized by Apple (that requires a paid developer account), so macOS blocks the first launch:
   - **macOS 15 or later:** close the warning, open **System Settings › Privacy & Security**, scroll down, and click **Open Anyway** next to ClipStash.
   - **macOS 14:** right-click ClipStash.app, choose **Open**, then click **Open** again.
   - **Or**, in Terminal: `xattr -dr com.apple.quarantine /Applications/ClipStash.app`
4. Optional: to have ClipStash paste into the active app for you, grant **Accessibility** access in **Settings › General**. Without it, choosing an item copies it and you press ⌘V yourself.

## Where your data lives

Your history is stored in `~/Library/Application Support/ClipStash/`:

- `history.json` holds the index and text.
- `images/` holds copied images as PNG files.

To delete everything, quit ClipStash and remove that folder.

## Reliability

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

[`build.yml`](.github/workflows/build.yml) builds and verifies the universal app on every push and pull request. When you push a version tag, it also publishes a GitHub Release with `ClipStash-mac.zip` and its SHA-256 checksum:

```sh
git tag v1.1 && git push origin v1.1
```

To sign releases with your own certificate (for example, a Developer ID), add these repository secrets:

- `MAC_CERT_P12`: the base64-encoded `.p12`
- `MAC_CERT_PASSWORD`: its password

Without them, the build is signed ad hoc and the workflow shows a warning.

## License

Proprietary. All rights reserved. See [LICENSE](LICENSE).
