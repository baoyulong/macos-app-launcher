# 应用台 · macOS App Launcher

[English](README.md)

应用台是用 SwiftUI 和 AppKit 开发的原生 macOS 应用启动器。它为 macOS Tahoe 提供熟悉的分页图标网格，并加入可缩放的多格文件夹、应用直达和拼音搜索。

## 下载与安装

[下载 macOS 安装包（DMG）](https://github.com/baoyulong/macos-app-launcher/releases/latest/download/YingYongTai-macOS.dmg) · [版本说明](https://github.com/baoyulong/macos-app-launcher/releases/latest)

通用安装包支持 Apple Silicon 和 Intel Mac，要求 macOS 14 或更高版本。

1. 打开下载的 `YingYongTai-macOS.dmg`。
2. 把「应用台」拖到安装盘里的「Applications」文件夹图标。
3. 从「应用程序」打开「应用台」。

此构建使用 ad hoc 签名，未经过 Apple 公证。如果 macOS 拦截首次启动，尝试打开后前往「系统设置」→「隐私与安全性」，对「应用台」选择「仍要打开」。[Apple 官方说明](https://support.apple.com/en-us/102445)

## 界面预览

![应用台首页，展示分页应用网格和三种多格文件夹](docs/screenshots/launcher.png)

## 功能

- **多格文件夹**支持 1×1 至 3×3 的九种宽高组合。拖动边缘或四角时，图标根据可用空间平滑缩放，相邻应用会让位。
- **直接打开应用**。多格文件夹支持图标和列表显示。点击其中的图标或名称就能打开应用，1×1 文件夹点按后展开。
- **独立翻页**。列表按可用高度安排每页行数。鼠标滚轮和触控板手势会优先翻光标下的多页文件夹，移出文件夹后可翻主界面。
- **搜索和键盘导航**支持中文、英文、拼音和首字母。例如输入 `xtsz` 可查找「系统设置」。
- **批量整理**支持多选、拖拽分组、跨页移动和撤销。可选择三档网格密度，并在设置中启用自定义全局快捷键。

## 从源码运行

需要 macOS 和带有 Swift 6.3 的 Xcode 或 Command Line Tools。应用的最低部署版本为 macOS 14，当前版本已在 Apple Silicon 的 macOS 26.6.2 上验证。构建使用系统框架和 Swift Package Manager。

```sh
git clone https://github.com/baoyulong/macos-app-launcher.git
cd macos-app-launcher
./Scripts/build-app.sh
open 'build/应用台.app'
```

构建脚本会为 `build/应用台.app` 添加本地 ad hoc 签名。可以用 Finder 将它移到「应用程序」并拖入程序坞。

## 常用操作

| 任务 | 操作 |
| --- | --- |
| 打开应用台 | 点击程序坞图标，或在 `⌘,` 打开的设置中启用全局快捷键。建议组合为 `⌃⇧L`，在应用台运行时有效。 |
| 翻主页面 | 滚动鼠标滚轮、双指横滑，或按 `⌘←` / `⌘→`。 |
| 开始整理 | 点击右上角「整理」，或按住一个应用图标约半秒。 |
| 选择多个应用 | 在整理模式中按住 `⌘` 点选，或按 `⌘A` 选择当前可见应用。 |
| 调整文件夹 | 选中文件夹后拖四边或四角，也可以使用底部尺寸按钮。右键标题可切换图标或列表。 |
| 撤销或返回 | 在整理模式下按 `⌘Z` 撤销。按 `Esc` 取消当前操作或返回上一层。 |

## 开发与测试

```sh
swift build
./Scripts/check-layout.sh
./Scripts/build-app.sh debug
```

| 路径 | 用途 |
| --- | --- |
| `Sources/LauncherCore` | 布局、占位、分组和搜索逻辑。 |
| `Sources/LauncherApp` | SwiftUI 界面、AppKit 窗口、输入和本地应用索引。 |
| `Tests/LayoutChecks.swift` | 布局、分组、缩放和搜索的回归检查。 |
| `Scripts` | 构建应用、制作安装盘和运行检查的脚本。 |

运行 `./Scripts/build-dmg.sh` 可以生成 `build/YingYongTai-macOS.dmg`。

## 本地数据

应用台扫描 `/Applications`、`~/Applications` 和 `/System/Applications`，通过 macOS 获取应用图标和名称。应用索引和布局存放在 `~/Library/Application Support/应用台/`，快捷键和网格密度保存在本机的应用设置中。

## 反馈与贡献

欢迎提交 Issue 或 Pull Request。报告问题时，建议提供 macOS 版本、应用台版本和复现步骤。[GitHub Issues](https://github.com/baoyulong/macos-app-launcher/issues) · [应用台设计方案](应用台设计方案.md)

## 许可证

源代码采用 MIT 许可证。界面截图和示意图中的第三方应用图标及商标归各自权利人所有。[查看许可证](LICENSE)
