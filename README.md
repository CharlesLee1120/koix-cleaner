<img src="KoiXCleaner/Resources/Assets.xcassets/AppIcon.appiconset/appIcon256.png" alt="KoiX Cleaner" width="128" />

# KoiX Cleaner (Swift)

English | [简体中文](README.zh-CN.md)

A Swift rewrite of KoiX Cleaner.

- Minimum OS: macOS 13
- Language: Swift 6 (language mode 6, strict concurrency checking) + AppKit, no third-party dependencies

## Features
1. Smart Clean: scans caches, logs and more using a rule library; review and select items before cleaning.
2. Large Files: finds files larger than 50 MB, with custom scan folders.
3. Duplicate Files: finds duplicates by comparing file contents.
4. Similar Photos: groups photos by visual similarity.
5. Disk Space Analyzer: shows how space is used, folder by folder.
6. App Uninstaller: removes apps together with their leftover files; offers to clean leftovers when an app is moved to the Trash.
7. Login Items management.
8. Browser Privacy Cleaning: Safari, Chrome, Firefox and more.
9. File Mover: moves chat app files to an external disk.
10. Smart Alerts (menu bar): notifies you when disk space runs low, memory pressure is high, the CPU runs hot, or a large file is downloaded.
11. Menu Bar: live memory, disk, CPU temperature, fan, network speed and more.
12. In-app update: checks GitHub Releases once a day (can be turned off in Preferences) or from the "Check for Updates" menu, then downloads, verifies and installs the new version and reopens the app.

## Build
```bash
xcodebuild -project KoiXCleaner.xcodeproj -scheme KoiXCleaner -configuration Debug build
```
Or open `KoiXCleaner.xcodeproj` in Xcode and run it.

## Releasing
In-app update reads the latest GitHub release of this repository (drafts and pre-releases are ignored):

1. Raise `MARKETING_VERSION` (both targets) and build the Release configuration.
2. Zip the app with `KoiX Cleaner.app` at the top level of the archive, e.g. `ditto -c -k --keepParent "KoiX Cleaner.app" KoiX-Cleaner-<version>.zip`.
3. Publish a release tagged `v<version>` with that zip attached. The release description is shown as the release notes.

Before installing, the app checks the SHA-256 GitHub reports for the zip, the bundle identifier, that the version is newer, and the code signature. Builds are ad-hoc signed, so macOS treats each version as a new app and asks again for permissions such as Full Disk Access after an update.

## Layout
- `KoiXCleaner/`: the main app (`App/` launch and menus, `Dashboard/` main window, `Modules/` feature modules, `Resources/` resources).
- `KoiXCleanerHelper/`: the menu bar app (KoiX Cleaner Helper.app), embedded in the main app at `Contents/Library/LoginItems`.
- `Shared/`: code and resources shared by both apps (localization, formatting, KoiX UI components, common controls).
- `Config/`: Info.plist and entitlements.
- `Scripts/`: development scripts (see Localization).

## Localization
Languages: Simplified Chinese (`zh-Hans`), Traditional Chinese for Taiwan (`zh-Hant`) and English (`en`). The app language can be chosen in Preferences and otherwise follows the system. How lookups and fallbacks work is described at the top of `Shared/KXLanguage.swift`.

- String tables: `<target>/Resources/<lang>.lproj/<Module>.strings`, read with `KXL(key, table)`. `en.lproj` is the most complete set; many `zh-Hans` entries are missing on purpose because the key is the Simplified Chinese text.
- Inline text: `KXText("中文", "English")`. Languages other than Simplified Chinese and English translate it in `Shared/Resources/<lang>.lproj/Inline.strings`, keyed by the Chinese text. For `zh-Hant` that file only holds corrections; everything else is converted from Simplified Chinese automatically (`Shared/KXHant.swift`). When the same Chinese text needs different translations (the English differs), give the call a `context:`, e.g. `KXText("关闭", "Disable", context: "停用启动项")`; the table key becomes `关闭|停用启动项`, and the text shown is unchanged.

To add a language:
1. Add its code to `KXLanguage.supported`, to the language menu in `PREFGeneralViewController` and to `knownRegions` in the Xcode project.
2. Translate each `en.lproj/*.strings` table into a new `<lang>.lproj` folder next to it.
3. Generate its inline table, translate the values, and update it again whenever `KXText` calls change:
   ```bash
   swift Scripts/inline-strings.swift update <lang>
   ```
   `check <lang>` lists missing and obsolete entries (exit 1 if any); `list` prints every inline pair as TSV.
