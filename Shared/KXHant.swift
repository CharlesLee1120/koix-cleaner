// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Simplified Chinese → Traditional Chinese (Taiwan) conversion.
///
/// The zh-Hant string tables are the primary source of Traditional Chinese text.
/// This converter is the fallback for text that has no zh-Hant entry: inline
/// `KXText` strings, keys missing from a zh-Hant table, and the cleaning rule XML.
///
/// Taiwan vocabulary is replaced first (longest phrase wins, one pass, so a
/// replacement is never converted again); the remaining text goes through ICU's
/// character-level Hans→Hant transform.
enum KXHant {
    /// Simplified phrase → Taiwan Traditional phrase.
    static let phrases: [String: String] = [
        // Files and storage
        "文件夹": "資料夾", "文件名": "檔名", "扩展名": "副檔名", "文件": "檔案", "文稿": "文件",
        "⽂件": "檔案", "文档": "文件", "配置文件": "設定檔", "安装包": "安裝檔", "压缩包": "壓縮檔",
        "导出": "匯出", "导入": "匯入", "只读": "唯讀", "本地": "本機", "外部存储": "外接儲存裝置",
        "云盘": "雲端硬碟", "外设": "外接裝置", "设备": "裝置",
        "磁盘": "磁碟", "硬盘": "硬碟", "移动硬盘": "外接硬碟", "外置": "外接", "光盘": "光碟", "U盘": "隨身碟",
        "内存": "記憶體", "缓存": "快取", "存储空间": "儲存空間", "存储": "儲存", "保存": "儲存",
        "数据库": "資料庫", "元数据": "後設資料", "数据": "資料", "字节": "位元組",
        "废纸篓": "垃圾桶", "回收站": "垃圾桶", "剪贴板": "剪貼簿",
        // Software and system
        "软件": "軟體", "硬件": "硬體", "应用程序": "應用程式", "程序坞": "Dock", "程序": "程式",
        "守护进程": "背景常駐程式", "内核扩展": "核心延伸功能", "进程": "處理程序", "线程": "執行緒", "内核": "核心", "插件": "外掛程式", "组件": "元件", "模块": "模組",
        "服务器": "伺服器", "网络连接": "網路連線", "连接超时": "連線逾時", "超时": "逾時", "网络": "網路", "互联网": "網際網路", "局域网": "區域網路", "带宽": "頻寬",
        "信息": "資訊", "消息": "訊息", "默认": "預設", "设置": "設定", "首选项": "偏好設定", "常规": "一般",
        "高级": "進階", "用户": "使用者", "会话": "工作階段", "自动填充": "自動填寫", "社区": "社群",
        "点击": "按一下", "调用": "使用", "自带": "內建", "自启项": "自動啟動項目", "自启": "自動啟動",
        "最小化": "縮到最小", "重复": "重複", "录制": "錄製", "临时文件": "暫存檔案", "更改": "變更",
        // "应用" meaning "apply"
        "应用更改": "套用變更", "应用启动项更改": "套用啟動項目變更", "应用后": "套用後", "待应用": "待套用",
        "正在应用": "正在套用", "自定义": "自訂", "重置": "重設", "智能": "智慧", "优化": "最佳化", "兼容": "相容",
        "访达": "Finder", "后台": "背景", "前台": "前景", "实时": "即時", "运行": "執行",
        "激活": "啟用", "禁用": "停用", "重启": "重新啟動", "卸载": "解除安裝", "加载": "載入",
        "退出登录": "登出", "登录项": "登入項目", "启动项": "啟動項目", "登录": "登入", "退出": "結束",
        "账户": "帳號", "帐户": "帳號", "账号": "帳號", "帐号": "帳號",
        "隐私与安全性": "隱私權與安全性", "隐私政策": "隱私權政策", "服务协议": "服務條款",
        "完全磁盘访问权限": "完整磁碟取用權限", "访问权限": "取用權限", "访问过": "瀏覽過", "访问": "存取",
        "辅助功能": "輔助使用", "接口": "介面", "界面": "介面", "终端": "終端機", "端口": "連接埠",
        "官网网站": "官方網站", "官网": "官方網站", "反馈": "意見回饋",
        // Devices and media
        "屏幕录制": "螢幕錄製", "截屏": "截圖", "录屏": "螢幕錄影", "全屏": "全螢幕", "屏幕": "螢幕",
        "摄像头": "相機", "鼠标": "滑鼠", "光标": "游標", "打印": "列印", "芯片": "晶片", "显卡": "顯示卡",
        "传感器": "感測器", "主板": "主機板", "序列号": "序號", "内置": "內建", "笔记本": "筆電",
        "刘海屏": "瀏海", "显存": "顯示記憶體", "视频": "影片", "音频": "音訊", "相册": "相簿", "分辨率": "解析度", "质量": "品質", "缩略图": "縮圖",
        // UI
        "菜单栏": "選單列", "菜单": "選單", "状态栏": "狀態列", "工具栏": "工具列", "窗口": "視窗",
        "图标": "圖示", "链接": "連結", "搜索": "搜尋", "查找": "尋找", "支持": "支援", "字段": "欄位",
        "拖拽": "拖曳", "快捷键": "快速鍵", "弹窗": "彈出視窗", "刷新": "重新整理", "文本": "文字",
        "添加": "加入", "新建": "新增", "创建": "建立", "获取": "取得", "通过": "透過", "当前": "目前",
        "查看": "檢視", "选中": "選取", "复制": "拷貝", "粘贴": "貼上", "剪切": "剪下",
        "在线": "線上", "离线": "離線", "屏蔽": "封鎖",
        // Characters ICU leaves alone or converts differently from Taiwan usage
        "了解": "了解", "余": "餘", "周围": "周圍", "周": "週", "启": "啟",
    ]

    /// ICU output characters → the forms standard in Taiwan; quotes → corner brackets.
    static let characters: [Character: Character] = [
        "啓": "啟", "衆": "眾", "裏": "裡", "綫": "線", "爲": "為", "僞": "偽", "羣": "群", "峯": "峰",
        "敎": "教", "吿": "告", "尙": "尚", "汙": "污", "“": "「", "”": "」",
    ]

    private static let maxPhraseLength = phrases.keys.map(\.count).max() ?? 1
    private static let transform = StringTransform("Hans-Hant")

    /// Converts Simplified Chinese text to Traditional Chinese with Taiwan vocabulary.
    static func convert(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: { $0.value >= 0x2E80 }) else { return text }
        let chars = Array(text)
        var result = ""
        var pending = "" // text still to run through ICU
        var i = 0
        func flush() {
            guard !pending.isEmpty else { return }
            let converted = pending.applyingTransform(transform, reverse: false) ?? pending
            result += String(converted.map { characters[$0] ?? $0 })
            pending = ""
        }
        while i < chars.count {
            var matched = false
            var length = min(maxPhraseLength, chars.count - i)
            while length > 0 {
                if let replacement = phrases[String(chars[i..<(i + length)])] {
                    flush()
                    result += replacement
                    i += length
                    matched = true
                    break
                }
                length -= 1
            }
            if !matched {
                pending.append(chars[i])
                i += 1
            }
        }
        flush()
        return result
    }
}
