# YingYongTai · macOS App Launcher

[简体中文](README.zh-CN.md)

YingYongTai (应用台) is a native macOS app launcher built with SwiftUI and AppKit. It brings a familiar paged app grid to macOS Tahoe, with resizable folders, one-click app launching, and Pinyin search.

## Download and install

[Download the macOS installer (DMG)](https://github.com/baoyulong/macos-app-launcher/releases/latest/download/YingYongTai-macOS.dmg) · [Release notes](https://github.com/baoyulong/macos-app-launcher/releases/latest)

The universal installer supports Apple Silicon and Intel Macs running macOS 14 or later.

1. Open the downloaded `YingYongTai-macOS.dmg`.
2. Drag `应用台` onto the Applications folder icon in the disk image.
3. Open `应用台` from Applications.

This build uses an ad hoc signature and has no Apple notarization. If macOS blocks the first launch, try opening the app, then go to System Settings → Privacy & Security and choose **Open Anyway** for `应用台`. [Apple's instructions](https://support.apple.com/en-us/102445)

## Screenshot

![Launcher home screen showing a paged app grid and three folder sizes](docs/screenshots/launcher.png)

## Features

- **Resizable folders** support nine width and height combinations from 1×1 to 3×3. Drag an edge or corner to resize. Icons scale to fit, and nearby apps make room.
- **One-click app launching** works in both icon and list layouts inside multi-cell folders. Click a 1×1 folder to expand it.
- **Independent paging** gives the folder under the pointer priority when it has multiple pages. Lists use the available height before adding another page. Move the pointer outside the folder to page through the launcher.
- **Search and keyboard navigation** support Chinese, English, Pinyin, and Pinyin initials. For example, `xtsz` finds System Settings by its Chinese name.
- **Batch organization** includes multiple selection, drag-and-drop grouping, moving apps across pages, and undo. Choose from three grid densities and enable a custom global shortcut in Settings.

## Build from source

Use Xcode or Command Line Tools with Swift 6.3. The deployment target is macOS 14. The app was tested on macOS 26.6.2 with Apple Silicon. The build uses system frameworks and Swift Package Manager.

```sh
git clone https://github.com/baoyulong/macos-app-launcher.git
cd macos-app-launcher
./Scripts/build-app.sh
open 'build/应用台.app'
```

The script builds and ad hoc signs `build/应用台.app`. In Finder, you can move the app to Applications and add it to the Dock.

## Common controls

The interface uses Simplified Chinese. The table includes the labels you will see in the app.

| Task | Control |
| --- | --- |
| Open the launcher | Click its Dock icon, or open Settings with `⌘,` and enable the global shortcut. The suggested shortcut is `⌃⇧L` and works while the launcher is running. |
| Change the main page | Use the mouse wheel, swipe horizontally with two fingers, or press `⌘←` / `⌘→`. |
| Enter edit mode | Click `整理` at the top right or hold an app icon for about half a second. |
| Select multiple apps | In edit mode, `⌘`-click apps or press `⌘A` to select the visible apps. |
| Resize or change folder view | Select a folder and drag an edge or corner, or use the preset size buttons along the bottom. Right-click the folder title to choose `图标` (icons) or `列表` (list). |
| Undo or go back | Press `⌘Z` to undo in edit mode. Press `Esc` to cancel the current action or go back. |

## Development and testing

```sh
swift build
./Scripts/check-layout.sh
./Scripts/build-app.sh debug
```

| Path | Purpose |
| --- | --- |
| `Sources/LauncherCore` | Grid layout, placement, grouping, and search logic. |
| `Sources/LauncherApp` | SwiftUI views, AppKit windows, input handling, and the local app catalog. |
| `Tests/LayoutChecks.swift` | Regression checks for layout, grouping, resizing, and search. |
| `Scripts` | Scripts for building the app, packaging a disk image, and running checks. |

Run `./Scripts/build-dmg.sh` to create `build/YingYongTai-macOS.dmg`.

## Local data

The launcher scans `/Applications`, `~/Applications`, and `/System/Applications` and uses macOS to read app names and icons. The app catalog and layout are stored in `~/Library/Application Support/应用台/`. The shortcut and grid density are stored in local app preferences.

## Feedback and contributing

Issues and pull requests are welcome. When reporting a problem, include the macOS version, the launcher version, and steps to reproduce it. [GitHub Issues](https://github.com/baoyulong/macos-app-launcher/issues) · [Design notes in Chinese](应用台设计方案.md)

## License

The source code is licensed under MIT. Third-party icons and trademarks shown in screenshots and mockups belong to their respective owners. [MIT license](LICENSE)
