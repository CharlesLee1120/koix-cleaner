// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

// Port of LemonFileMove Model/* (LMBaseItem, LMAppCategoryItem, LMFileCategoryItem, LMResultItem)
// and Common/LMFileMoveCommonDefines.h + NSTextAttachment+Addition.

// MARK: - Common defines

let FMStringsTable = "FileMove"

/// LM_LOCALIZED_STRING(key)
func FML(_ key: String) -> String { KXL(key, FMStringsTable) }

/// LM_COLOR_GRAY / LM_COLOR_YELLOW / LM_COLOR_BLUE
let FMColorGray = NSColor(hex: 0x989A9E)
let FMColorYellow = NSColor(hex: 0xFFAA00)
let FMColorBlue = NSColor(hex: 0x057CFF)

/// LM_FILE_MOVE_DID_START_NOTIFICATION
let FMFileMoveDidStartNotification = Notification.Name("lm_file_move_did_start_notification")

/// lm_backgroundColor()
func FMBackgroundColor() -> NSColor {
    LMAppThemeHelper.isDarkMode() ? NSColor(hex: 0x242633) : .white
}

/// lm_localizedCGFloat(zh, en)
func FMLocalizedCGFloat(_ chinese: CGFloat, _ english: CGFloat) -> CGFloat {
    KXLanguage.isChinese ? chinese : english
}

/// LM_IS_CHINESE_LANGUAGE
var FMIsChineseLanguage: Bool { KXLanguage.isChinese }

extension NSMutableAttributedString {
    /// LM_APPEND_ATTRIBUTED_STRING
    func fmAppend(_ string: String, _ color: NSColor, _ fontSize: CGFloat) {
        append(NSAttributedString(string: string, attributes: [.foregroundColor: color,
                                                               .font: NSFont.systemFont(ofSize: fontSize)]))
    }

    /// LM_APPEND_ICON_AND_STRING
    func fmAppendIcon(_ icon: NSImage?, _ iconSize: CGSize, _ string: String, _ font: NSFont, _ color: NSColor) {
        if let icon {
            append(NSAttributedString(attachment: FMAttachment(image: icon, size: iconSize, font: font)))
        }
        append(NSAttributedString(string: string, attributes: [.foregroundColor: color, .font: font]))
    }
}

/// Port of +[NSTextAttachment mqqAttachmentWithImage:size:font:]: image vertically centered on the text.
func FMAttachment(image: NSImage, size: CGSize, font: NSFont) -> NSTextAttachment {
    let y = font.descender + 0.5 * (font.lineHeight - size.height)
    let attachment = NSTextAttachment()
    attachment.image = image
    attachment.bounds = CGRect(x: 0, y: y, width: size.width, height: size.height)
    return attachment
}

// MARK: - Enums

/// LMFileMoveScanType
enum FMScanType: Int {
    case image = 0
    case file
    case video
}

/// LMFileMoveTargetPathType
enum FMTargetPathType: UInt {
    case unknown = 0
    case localPath = 1
    case disk = 2
}

/// LMAppCategoryItemType
enum FMAppCategoryItemType: Int {
    case weChat = 0
    case weCom
    case qq
}

/// LMFileCategoryItemType
enum FMFileCategoryItemType: Int {
    case file90Before = 0
    case file90 = 1
    case image90Before = 2
    case image90 = 3
    case video90Before = 4
    case video90 = 5
}

// MARK: - Items

/// Port of LMBaseItem.
class FMBaseItem: NSObject {
    /// LMAppCategoryItem holds LMFileCategoryItem, LMFileCategoryItem holds LMResultItem.
    var subItems: [FMBaseItem] = []
    /// Mixed = partly selected, On = all selected, Off = none. Result items only use On/Off.
    var selecteState: NSControl.StateValue = .off
    var title = ""
    var fileSize: Int64 = 0
    var isMoveFailed = false
    var moveFailedFileSize: Int64 = 0

    func setStateWithSubItemsIfHave(_ stateValue: NSControl.StateValue) {
        for item in subItems {
            item.setStateWithSubItemsIfHave(stateValue)
        }
        selecteState = stateValue
    }

    @discardableResult
    func updateSelectState() -> NSControl.StateValue { .on }

    /// Part of -copyWithZone:.
    func copyBase(into item: FMBaseItem) {
        item.subItems = subItems
        item.selecteState = selecteState
        item.title = title
        item.fileSize = fileSize
        item.isMoveFailed = isMoveFailed
        item.moveFailedFileSize = moveFailedFileSize
    }

    override var debugDescription: String {
        "\(title), size:\(fileSize), state=\(selecteState.rawValue), isMoveFailed=\(isMoveFailed ? "YES" : "NO"), subItems=\n\(subItems.debugDescription)"
    }
}

/// Port of LMAppCategoryItem.
final class FMAppCategoryItem: FMBaseItem {
    var type: FMAppCategoryItemType
    var des = ""
    var iconName = ""

    init(type: FMAppCategoryItemType) {
        self.type = type
        super.init()
        setupFileArr()
    }

    func copyItem() -> FMAppCategoryItem {
        let item = FMAppCategoryItem(type: type)
        copyBase(into: item)
        item.des = des
        item.iconName = iconName
        return item
    }

    private func setupFileArr() {
        subItems = [FMFileCategoryItem(type: .file90Before),
                    FMFileCategoryItem(type: .file90),
                    FMFileCategoryItem(type: .image90Before),
                    FMFileCategoryItem(type: .image90),
                    FMFileCategoryItem(type: .video90Before),
                    FMFileCategoryItem(type: .video90)]
        switch type {
        case .weChat:
            title = FML("WeChat")
            des = FML("Media from WeChat chat history")
            iconName = "wx_icon"
        case .weCom:
            title = FML("WeCom")
            des = FML("Media from WeCom chat history")
            iconName = "wecom_icon"
        case .qq:
            title = "QQ"
            des = FML("Media from QQ chat history")
            iconName = "qq_icon"
        }
    }

    var fileCategoryItems: [FMFileCategoryItem] { subItems.compactMap { $0 as? FMFileCategoryItem } }

    @discardableResult
    override func updateSelectState() -> NSControl.StateValue {
        guard !subItems.isEmpty else { return selecteState }
        var onCount = 0
        var mixedCount = 0
        for item in subItems {
            item.updateSelectState()
            if item.selecteState == .mixed {
                mixedCount += 1
            } else if item.selecteState == .on {
                onCount += 1
            }
        }
        if onCount == subItems.count {
            selecteState = .on
        } else if mixedCount + onCount == 0 {
            selecteState = .off
        } else {
            selecteState = .mixed
        }
        return selecteState
    }
}

/// Port of LMFileCategoryItem.
final class FMFileCategoryItem: FMBaseItem {
    var type: FMFileCategoryItemType
    var iconName = ""

    init(type: FMFileCategoryItemType) {
        self.type = type
        super.init()
        switch type {
        case .file90Before:
            title = FML("Documents created before 90 days")
            iconName = "file_icon"
        case .file90:
            title = FML("Documents created within the past 90 days")
            iconName = "file_icon"
        case .image90Before:
            title = FML("Images created before 90 days")
            iconName = "image_icon"
        case .image90:
            title = FML("Images created within the past 90 days")
            iconName = "image_icon"
        case .video90Before:
            title = FML("Videos created before 90 days")
            iconName = "video_icon"
        case .video90:
            title = FML("Videos created within the past 90 days")
            iconName = "video_icon"
        }
    }

    func copyItem() -> FMFileCategoryItem {
        let item = FMFileCategoryItem(type: type)
        copyBase(into: item)
        item.iconName = iconName
        return item
    }

    var resultItems: [FMResultItem] { subItems.compactMap { $0 as? FMResultItem } }

    @discardableResult
    override func updateSelectState() -> NSControl.StateValue {
        guard !subItems.isEmpty else { return selecteState }
        let selected = subItems.filter { $0.selecteState == .on }.count
        if selected == 0 {
            selecteState = .off
        } else if selected < subItems.count {
            selecteState = .mixed
        } else {
            selecteState = .on
        }
        return selecteState
    }
}

/// Port of LMResultItem.
final class FMResultItem: FMBaseItem {
    /// Folder (or file) path; setting it computes the on-disk size.
    var path: String? {
        didSet { fileSize = Int64(clamping: FMFileHelper.calculateSize(path ?? "", diskMode: true)) }
    }

    /// Single file path; setting it reads the file size.
    var originPath: String? {
        didSet {
            let attributes = try? FileManager.default.attributesOfItem(atPath: originPath ?? "")
            fileSize = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        }
    }

    var appType: FMAppCategoryItemType = .weChat
    var fileType: FMScanType = .image

    override init() {
        super.init()
        isMoveFailed = false
    }

    @discardableResult
    override func updateSelectState() -> NSControl.StateValue {
        selecteState == .on ? .on : .off
    }

    /// self.path or self.originPath, whichever is set.
    func availableFilePath() -> String? {
        if let path, !path.isEmpty { return path }
        if let originPath, !originPath.isEmpty { return originPath }
        return nil
    }
}
