<img src="KoiXCleaner/Resources/Assets.xcassets/AppIcon.appiconset/appIcon256.png" alt="KoiX Cleaner" width="128" />

# KoiX Cleaner (Swift)

English | [简体中文](README.zh-CN.md)

A Swift rewrite of KoiX Cleaner. Features and UI match the Objective-C version ([koix-cleaner](https://github.com/CharlesLee1120/koix-cleaner)).

- App name: KoiX Cleaner
- Bundle ID: `org.koix.cleaner` (menu bar app: `org.koix.cleaner.monitor`)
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
10. Privacy Protection: alerts when the camera or microphone is in use.
11. Menu Bar: live memory, disk, CPU temperature, fan, network speed and more.

## Build
```bash
xcodebuild -project KoiXCleaner.xcodeproj -scheme KoiXCleaner -configuration Debug build
```
Or open `KoiXCleaner.xcodeproj` in Xcode and run it.

## Layout
- `KoiXCleaner/`: the main app (`App/` launch and menus, `Dashboard/` main window, `Modules/` feature modules, `Resources/` resources).
- `KoiXMonitor/`: the menu bar app, embedded in the main app at `Contents/Library/LoginItems`.
- `Shared/`: code and resources shared by both apps (localization, formatting, KoiX UI components, common controls).
- `Config/`: Info.plist and entitlements.
