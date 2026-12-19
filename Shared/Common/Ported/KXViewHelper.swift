// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXUICommon `KXFontType`.
enum KXFontType {
    case light
    case medium
    case regular
}

/// Port of KXUICommon `KXViewHelper` (factory helpers used all over the tool screens).
@MainActor
final class KXViewHelper {
    static func createNormalLabel(_ fontSize: CGFloat, fontColor color: NSColor) -> NSTextField {
        createNormalLabel(fontSize, fontColor: color, fonttype: .regular)
    }

    static func createNormalLabel(_ fontSize: CGFloat, fontColor color: NSColor, fonttype fontType: KXFontType) -> NSTextField {
        innerSetLabel(NSTextField(), size: fontSize, fontColor: color, fonttype: fontType)
    }

    static func createAcceptsFirstMouseLabel(_ fontSize: CGFloat, fontColor color: NSColor, fonttype fontType: KXFontType) -> NSTextField {
        innerSetLabel(ClickableTextField(), size: fontSize, fontColor: color, fonttype: fontType)
    }

    private static func innerSetLabel(_ label: NSTextField, size fontSize: CGFloat, fontColor color: NSColor, fonttype fontType: KXFontType) -> NSTextField {
        label.isBordered = false
        label.isEditable = false
        label.drawsBackground = false
        switch fontType {
        case .light: label.font = NSFontHelper.getLightSystemFont(fontSize)
        case .regular: label.font = NSFontHelper.getRegularSystemFont(fontSize)
        case .medium: label.font = NSFontHelper.getMediumSystemFont(fontSize)
        }
        label.textColor = color
        return label
    }

    static func createNormalTextButton(_ fontSize: CGFloat, title: String, textColor color: NSColor) -> NSButton {
        createNormalTextButton(fontSize, title: title, textColor: color, alignment: .center)
    }

    static func createNormalTextButton(_ fontSize: CGFloat, title: String, textColor color: NSColor, alignment: NSTextAlignment) -> NSButton {
        let button = NSButton()
        button.bezelStyle = .texturedSquare
        button.setButtonType(.momentaryPushIn)
        button.isBordered = false
        button.focusRingType = .none
        // button 不绘制背景.
        button.appearance = NSAppearance(named: .aqua)
        let style = NSMutableParagraphStyle()
        button.alignment = alignment
        style.alignment = alignment
        button.attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFontHelper.getRegularSystemFont(fontSize),
            .paragraphStyle: style,
            .foregroundColor: color,
        ])
        return button
    }

    static func createNormalButton() -> NSButton {
        let button = NSButton()
        button.setButtonType(.momentaryChange)
        button.bezelStyle = .recessed
        button.focusRingType = .none
        button.isBordered = false
        return button
    }

    static func createNormalGreenButton(_ fontSize: CGFloat, title: String) -> NSButton {
        let button = KXRectangleButton(frame: .zero)
        button.imageScaling = .scaleProportionallyUpOrDown
        button.bezelStyle = .texturedSquare
        button.setButtonType(.momentaryPushIn)
        button.imagePosition = .imageOverlaps
        button.isBordered = false
        button.font = .systemFont(ofSize: fontSize)
        button.alignment = .center
        button.title = title
        return button
    }

    static func createSmallGreenButton(_ fontSize: CGFloat, title: String) -> NSButton {
        let button = KXRectangleButton(frame: .zero)
        button.imageScaling = .scaleProportionallyUpOrDown
        button.bezelStyle = .texturedSquare
        button.setButtonType(.momentaryPushIn)
        button.isBordered = false
        button.imagePosition = .imageOverlaps
        let font = NSFont.systemFont(ofSize: fontSize)
        let style = NSMutableParagraphStyle()
        button.alignment = .center
        style.alignment = .center
        button.attributedTitle = NSAttributedString(string: title, attributes: [
            .font: font,
            .foregroundColor: NSColor.white,
            .paragraphStyle: style,
        ])
        return button
    }

    /// All images live in the app's asset catalogs, so bundle lookup is just `NSImage(named:)`.
    static func getImageFromSelfBundle(_ imageName: String) -> NSImage? {
        NSImage(named: imageName)
    }

    static func getImageFromBundleWithObject(_ obj: AnyObject?, imageName: String) -> NSImage? {
        guard let obj else { return nil }
        return Bundle(for: type(of: obj)).image(forResource: imageName) ?? NSImage(named: imageName)
    }

    static func createCheckButtonWithMixedState(_ mixed: Bool) -> NSButton {
        let checkButton = NSButton()
        checkButton.title = ""
        checkButton.setButtonType(.switch)
        checkButton.allowsMixedState = mixed
        return checkButton
    }

    static func createNormalImageView() -> NSImageView {
        let imageView = NSImageView()
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.imageAlignment = .alignCenter
        return imageView
    }

    static func createPureColorView(_ color: NSColor) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = color.cgColor
        return view
    }
}

/// Port of KXUICommon `KXCommonHelper`.
final class KXCommonHelper {
    /// Always true on the macOS 13+ deployment target (AppKit > 1900).
    static func isMacOS11() -> Bool {
        NSAppKitVersion.current.rawValue > 1900
    }
}

/// Port of KXUICommon `KXiCloudPathHelper`.
final class KXiCloudPathHelper {
    private static var containerPath: String { ("~/Library/Mobile Documents" as NSString).expandingTildeInPath }
    private static var cloudPath: String { ("~/Library/Mobile Documents/com~apple~CloudDocs" as NSString).expandingTildeInPath }

    static func isICloudSubPath(_ path: String?) -> Bool {
        guard let path else { return false }
        return path.hasPrefix(containerPath)
    }

    static func isICloudContanierPath(_ path: String?) -> Bool {
        path == containerPath
    }

    static func isICloudPath(_ path: String?) -> Bool {
        path == cloudPath
    }

    static func getICloudContainerPath() -> String { containerPath }
    static func getICloudPath() -> String { cloudPath }
    static func getICloudPathdisplayName() -> String { FileManager.default.displayName(atPath: cloudPath) }
}
