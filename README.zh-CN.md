<img src="KoiXCleaner/Resources/Assets.xcassets/AppIcon.appiconset/appIcon256.png" alt="KoiX Cleaner" width="128" />

# KoiX Cleaner (Swift)

[English](README.md) | 简体中文

KoiX Cleaner 的 Swift 重写版。

- 最低系统：macOS 13
- 语言：Swift 6（语言模式 6，严格并发检查）+ AppKit，无第三方依赖

## 功能
1. 智能清理：按规则库扫描缓存、日志等，可逐项勾选后清理。
2. 大文件清理：查找超过 50 MB 的文件，支持自定义扫描文件夹。
3. 重复文件清理：按内容比对重复文件。
4. 相似照片清理：按画面相似度分组。
5. 磁盘空间分析：按文件夹查看空间分布。
6. 应用卸载：连同残留文件一起卸载；移入废纸篓时提示清理残留。
7. 开机启动项管理。
8. 浏览器隐私清理：Safari、Chrome、Firefox 等。
9. 文件搬家：把聊天软件的文件迁移到外置磁盘。
10. 智能提醒（状态栏）：磁盘空间不足、内存压力过高、CPU 温度过高或下载了大文件时发通知提醒。
11. 状态栏：实时显示内存、磁盘、CPU 温度、风扇、网速等。

## 构建
```bash
xcodebuild -project KoiXCleaner.xcodeproj -scheme KoiXCleaner -configuration Debug build
```
也可以直接用 Xcode 打开 `KoiXCleaner.xcodeproj` 运行。

## 目录
- `KoiXCleaner/`：主程序（`App/` 启动与菜单，`Dashboard/` 主界面，`Modules/` 各功能模块，`Resources/` 资源）。
- `KoiXCleanerHelper/`：状态栏程序（KoiX Cleaner Helper.app），内嵌在主程序 `Contents/Library/LoginItems` 中。
- `Shared/`：两个程序共用的代码与资源（多语言、格式化、KoiX 界面组件、通用控件）。
- `Config/`：Info.plist 与 entitlements。
- `Scripts/`：开发用脚本（见「多语言」）。

## 多语言
支持简体中文（`zh-Hans`）、繁体中文（台湾，`zh-Hant`）和英文（`en`）。可在偏好设置中选择，未选择时跟随系统。查找与回退规则写在 `Shared/KXLanguage.swift` 开头的注释里。

- 字符串表：`<target>/Resources/<lang>.lproj/<模块>.strings`，通过 `KXL(key, table)` 读取。`en.lproj` 是最完整的一套；`zh-Hans` 很多条目是有意省略的，因为 key 本身就是简体原文。
- 内联文本：`KXText("中文", "English")`。简体和英文以外的语言在 `Shared/Resources/<lang>.lproj/Inline.strings` 中翻译，key 为其中的中文。`zh-Hant` 的这张表只放修正，其余由简体自动转换（`Shared/KXHant.swift`）。同一段中文需要不同译文时（英文不同），给调用加上 `context:`，例如 `KXText("关闭", "Disable", context: "停用启动项")`，表里的 key 变成 `关闭|停用启动项`，显示的文字不变。

新增一种语言：
1. 在 `KXLanguage.supported`、`PREFGeneralViewController` 的语言菜单和 Xcode 工程的 `knownRegions` 中加上语言代码。
2. 以 `en.lproj/*.strings` 为底稿，在同级新建 `<lang>.lproj` 并逐表翻译。
3. 生成内联文本表并翻译其中的值；之后 `KXText` 调用有增改时再运行一次：
   ```bash
   swift Scripts/inline-strings.swift update <lang>
   ```
   `check <lang>` 列出缺失和过期的条目（有则退出码为 1）；`list` 以 TSV 输出全部内联文本对。
