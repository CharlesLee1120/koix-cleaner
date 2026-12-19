<img src="KoiXCleaner/Resources/Assets.xcassets/AppIcon.appiconset/appIcon256.png" alt="KoiX Cleaner" width="128" />

# KoiX Cleaner (Swift)

KoiX Cleaner 的 Swift 重写版。功能与界面与 Objective-C 版本（[koix-cleaner](https://github.com/CharlesLee1120/koix-cleaner)）保持一致。

- 应用名称：KoiX Cleaner
- Bundle ID：`org.koix.cleaner`（状态栏：`org.koix.cleaner.monitor`）
- 最低系统：macOS 13
- 语言：Swift 5 + AppKit，无第三方依赖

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
10. 隐私保护：摄像头、麦克风使用提醒。
11. 状态栏：实时显示内存、磁盘、CPU 温度、风扇、网速等。

## 构建
```bash
xcodebuild -project KoiXCleaner.xcodeproj -scheme KoiXCleaner -configuration Debug build
```
也可以直接用 Xcode 打开 `KoiXCleaner.xcodeproj` 运行。

## 目录
- `KoiXCleaner/`：主程序（`App/` 启动与菜单，`Dashboard/` 主界面，`Modules/` 各功能模块，`Resources/` 资源）。
- `KoiXMonitor/`：状态栏程序，内嵌在主程序 `Contents/Library/LoginItems` 中。
- `Shared/`：两个程序共用的代码与资源（多语言、格式化、KoiX 界面组件、通用控件）。
- `Config/`：Info.plist 与 entitlements。

## 与 Objective-C 版本的差异
Swift 版本不再安装 root 守护进程（LemonDaemon）。所有操作以当前用户权限执行；遇到需要管理员权限的文件时，会弹出一次系统授权框。

## License
KoiX Cleaner is a fork of the open-source Lemon Cleaner by Tencent. This Swift port is licensed under the GNU General Public License v3.0 (see `LICENSE.txt`).
