<div align="center">

<img src="Scripts/AgentDust.png" width="108" alt="AgentDust">

# AgentDust

**English** · [简体中文](README.zh-CN.md)

See how much disk space your AI coding tools use on Mac. Track what grew and choose what to clean up.

**[Download for Mac](https://github.com/7inspire/AgentDust/releases/latest)** · Apple Silicon · macOS 14+

</div>

AgentDust scans Codex, Claude Code, Cursor, Antigravity, Gemini CLI, OpenCode and T3 Code. You can also add your own project folders. Scans stay on your Mac, and nothing moves to the Trash without your confirmation.

## A quick tour

The screenshots below use sample data. AgentDust supports English and Simplified Chinese.

### See storage by tool

Select a tool in **Overview** to filter the list. Open a folder to explore it or use the arrow on a row to reveal it in Finder.

![Overview showing disk usage by AI tool and a breakdown by folder](docs/screenshots/overview.png)

### Find out what grew

**Changes** compares two scans and sorts folders by the size of the change. In this example, a backup of Antigravity browser recordings grew by 1.42 GB.

![Changes showing 2 GB of net growth, including 1.42 GB of new browser recordings](docs/screenshots/changes.png)

### Review before cleanup

**Smart Cleanup** compares recording copies byte for byte and keeps the original. Select a copy manually, then choose **Preview** to check the paths before moving anything to the Trash.

![Smart Cleanup with one recording copy selected and the original marked as kept](docs/screenshots/smart-cleanup.png)

## Install

1. Download the versioned ZIP from the [latest release](https://github.com/7inspire/AgentDust/releases/latest).
2. Quit any running copy of AgentDust. Unzip the download and move `AgentDust.app` to Applications.
3. Open AgentDust. By default it scans at launch. Press **⌘R** to rescan. Closing the window leaves AgentDust in the menu bar.

> The current build is ad hoc signed and has not been signed with a Developer ID or notarized by Apple. macOS may block the first launch. You can also [build from source](#build-from-source).

### Updates

If you use 0.5.3 or earlier, install the new version manually once. Starting with 0.5.4, [Sparkle](https://sparkle-project.org/documentation/) checks GitHub Releases daily while AgentDust is running. You decide when to install and relaunch. Both the update feed and ZIP carry EdDSA signatures.

Turn off automatic checks in **Settings → General** or check manually from the app menu, menu bar or **Settings → About**. Requests to GitHub include standard network request information and the app version. They exclude file paths, scan results and cleanup history.

## Scans and settings

Open **Settings** with **⌘,** to change language, appearance, list density and scan frequency. Hourly scans are optional and never trigger cleanup.

- **Scan folders** lets you add a project or a parent folder. Changing the scan scope resets comparisons. Removing a folder from the list leaves its files intact.
- **Projects** lists workspaces from supported tools and the immediate children of custom folders. Custom folders are counted separately.
- **Changes** compares complete scans of the same folders. Switch from the previous scan to the sample closest to 24 hours ago. Check the timestamp below the list for the actual baseline.

### How storage is measured

AgentDust uses allocated blocks (`st_blocks × 512`) and decimal units. Storage scans read file metadata, skip symbolic links and count hard links once per device and inode. The first path encountered gets the allocation. A fresh scan of a subfolder counts independently. APFS clones, shared blocks, metadata and active writes can affect the totals. **Storage used is not an estimate of recoverable space.**

Missing built-in paths are skipped. An access error marks a scan incomplete and pauses comparison. AgentDust keeps up to seven days of local scan summaries, including paths, sources, file counts and sizes. It retains approximately hourly samples and the two most recent scans.

## Cleanup and recovery

Nothing is selected by default. Close related apps and build tasks first. Check each path for unique files and make sure you can reinstall dependencies. AgentDust moves confirmed items to the macOS Trash. It never empties it. Free space usually increases only after you empty the Trash yourself.

| Category | What to expect |
| --- | --- |
| Available | Review eligible dependencies, caches and copies. Old CLI versions, extracted installer files and recording copies require individual selection. |
| After quitting | Quit the related tool and rescan. AgentDust checks executable names and paths without collecting command arguments. |
| Retained | Includes sessions, databases, worktrees and unmatched files. The Protected tab shows only a subset. |

<details>
<summary>Cleanup rules and limitations</summary>

- **Antigravity recordings** are compared with the original session under `~/.gemini/antigravity/browser_recordings`. Only matching copies in the IDE or backup folder qualify. A missing original, recent write, link, nested folder or unexpected file blocks removal. AgentDust checks again before moving a copy. Past tasks that reference the copy may stop playing back.
- **Antigravity projects** can be reviewed for files of at least 50 MB. AgentDust keeps the scratch folder and original recordings. It compares eligible extracted `.dat` files with the corresponding contents of `installer.cab` and retains the archive.
- **Project dependencies and build caches** require recognized markers such as a package manifest and lockfile. Recent writes, nested repositories, certain sensitive files or incomplete scans can block cleanup. Git checks cannot detect every manual edit inside ignored files. Rebuilding may require network access.
- **Worktrees** stay in place even when marked idle after 14 days. Their dependencies and caches are evaluated separately. AgentDust does not remove branches or worktree registrations.
- **Older Claude Code binaries** must be at least 30 days old, older than the active version and pass signature checks. Check for pinned scripts before removal.
- **Python bytecode** is limited to eligible virtual environment caches with corresponding source files.
- AgentDust rechecks paths, directory identity, file metadata and open files visible to `lsof`. These checks cannot catch every background process or concurrent write.

</details>

**History** keeps the last 200 moves. Use **Put Back** before emptying the Trash. Recovery can fail if the parent folder moved, the destination already exists, permissions changed or the item is gone. You can also check Finder.

AgentDust keeps the original AgentDisk data directory for compatibility. Scan summaries and cleanup records live in `~/Library/Application Support/AgentDisk/` as `history.json` and `trash.json`.

## Build from source

Install Xcode with the macOS SDK. Open `Package.swift` in Xcode or run these commands from the repository root.

```sh
swift test
./build.sh
open dist/AgentDust.app
```

The build script generates an ad hoc signed app and ZIP for the current architecture. It builds the app icon from `Scripts/AgentDust.png`.

Optional integration tests use local resources.

- `AGENTDISK_CHECK=1 swift test` runs read-only checks on built-in paths.
- `AGENTDISK_TRASH_CHECK=1 swift test` uses temporary projects to test open-file detection and moving items to and from the actual macOS Trash.

## Release a new version

On an Apple Silicon Mac with the release key, increment both version fields in `Scripts/Info.plist`. Run `swift test` and `./Scripts/release.sh`. The script checks the public key and signs and verifies the ZIP and feed using the Keychain account `dev.agentdisk.mac.AgentDust`. Keep the private key out of the repository.

Write **English first, then Simplified Chinese** in `docs/releases/v<version>.md`. Follow the [0.5.4 example](docs/releases/v0.5.4.md) and cover the same changes and installation notes in both languages. Run `./Scripts/publish.sh --check` to validate the headings and content before publishing.

Push the matching commit and tag, then publish both assets in the same stable release. Do not modify the signed files.

```sh
./Scripts/publish.sh
```
