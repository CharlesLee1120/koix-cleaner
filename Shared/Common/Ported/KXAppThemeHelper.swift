// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXUICommon `KXColor`.
enum KXColor: Int, CaseIterable {
    case theme = 0
    case yellow
    case grayHover
    case greenNormal
    case greenHover
    case greenDisable
    case greenText
    case blueNormal
    case redNormal
    case titleBlack
    case mainTextBlack
    case subTextDark
    case subTextLight
    case textGray
    case border1
    case border2
    case defaultBackground
    case white
    case buttonBackgroundHover
    case buttonBackgroundPress
    case navigationBackground

    /// Colorset name in SharedAssets.xcassets (original `KXColor_xxx` names).
    var assetName: String {
        switch self {
        case .theme: return "KXColor_Theme"
        case .yellow: return "KXColor_Yellow"
        case .grayHover: return "KXColor_Gray_Hover"
        case .greenNormal: return "KXColor_Green_Normal"
        case .greenHover: return "KXColor_Green_Hover"
        case .greenDisable: return "KXColor_Green_Disable"
        case .greenText: return "KXColor_Green_Text"
        case .blueNormal: return "KXColor_Blue_Normal"
        case .redNormal: return "KXColor_Red_Normal"
        case .titleBlack: return "KXColor_Title_Black"
        case .mainTextBlack: return "KXColor_MainText_Black"
        case .subTextDark: return "KXColor_SubText_Dark"
        case .subTextLight: return "KXColor_SubText_Light"
        case .textGray: return "KXColor_Text_Gray"
        case .border1: return "KXColor_Border1"
        case .border2: return "KXColor_Border2"
        case .defaultBackground: return "KXColor_DefaultBackground"
        case .white: return "KXColor_White"
        case .buttonBackgroundHover: return "KXColor_ButtonBackground_Hover"
        case .buttonBackgroundPress: return "KXColor_ButtonBackground_Press"
        case .navigationBackground: return "KXColor_NavigationBackground"
        }
    }

    var lightColor: NSColor {
        switch self {
        case .theme: return NSColor(hex: 0xFFAA00)
        case .yellow: return NSColor(hex: 0xFFD500)
        case .grayHover: return NSColor(hex: 0xF5F5F5)
        case .greenNormal: return NSColor(hex: 0x00D991)
        case .greenHover: return NSColor(hex: 0x57D9A3)
        case .greenDisable: return NSColor(hex: 0x9EEAD4)
        case .greenText: return NSColor(hex: 0x20C57D)
        case .blueNormal: return NSColor(hex: 0x057CFF)
        case .redNormal: return NSColor(hex: 0xF25B3D)
        case .titleBlack: return NSColor(hex: 0x28283C)
        case .mainTextBlack: return NSColor(hex: 0x515151)
        case .subTextDark: return NSColor(hex: 0x696969)
        case .subTextLight: return NSColor(hex: 0x989A9E)
        case .textGray: return NSColor(hex: 0xDBD0C4)
        case .border1: return NSColor(hex: 0x909090, alpha: 0.3)
        case .border2: return NSColor(hex: 0x9A9A9A, alpha: 0.2)
        case .defaultBackground: return NSColor(hex: 0xFAF9F7)
        case .white: return NSColor(hex: 0xFFFFFF)
        case .buttonBackgroundHover: return NSColor(hex: 0, alpha: 0.04)
        case .buttonBackgroundPress: return NSColor(hex: 0, alpha: 0.1)
        case .navigationBackground: return NSColor(hex: 0xFFF1D7)
        }
    }

    var darkColor: NSColor {
        switch self {
        case .theme: return NSColor(hex: 0xFFAA00)
        case .yellow: return NSColor(hex: 0xFFD500)
        case .grayHover: return NSColor(hex: 0x464646)
        case .greenNormal: return NSColor(hex: 0x00D991)
        case .greenHover: return NSColor(hex: 0x57D9A3)
        case .greenDisable: return NSColor(hex: 0x9EEAD4)
        case .greenText: return NSColor(hex: 0x1DB472)
        case .blueNormal: return NSColor(hex: 0x057CFF)
        case .redNormal: return NSColor(hex: 0xF25B3D)
        case .titleBlack: return NSColor(hex: 0xFFFFFF)
        case .mainTextBlack: return NSColor(hex: 0xE6E6E6)
        case .subTextDark: return NSColor(hex: 0xE6E6E6)
        case .subTextLight: return NSColor(hex: 0x989A9E)
        case .textGray: return NSColor(hex: 0xDBD0C4)
        case .border1: return NSColor(hex: 0x909090, alpha: 0.3)
        case .border2: return NSColor(hex: 0x9A9A9A, alpha: 0.2)
        case .defaultBackground: return NSColor(hex: 0x272835)
        case .white: return NSColor(hex: 0xFFFFFF)
        case .buttonBackgroundHover: return NSColor(hex: 0xFFFFFF, alpha: 0.1)
        case .buttonBackgroundPress: return NSColor(hex: 0xFFFFFF, alpha: 0.3)
        case .navigationBackground: return NSColor(hex: 0x9A9A9A, alpha: 0.2)
        }
    }
}

/// Port of KXUICommon `KXAppThemeHelper`. Named colors come from Shared/SharedAssets.xcassets
/// (they carry their own dark variants); the hex fallback is the original pre-10.14 value.
@MainActor final class KXAppThemeHelper {
    private static func named(_ name: String, _ fallback: NSColor) -> NSColor {
        NSColor(named: name) ?? fallback
    }

    static func setTitleColorForTextField(_ textField: NSTextField) {
        setTextColorName("title_color", defaultColor: NSColor(hex: 0x515151), for: textField)
    }

    static func setTextColorName(_ colorName: String, defaultColor: NSColor, for textField: NSTextField) {
        textField.textColor = named(colorName, defaultColor)
    }

    static func isDarkMode() -> Bool {
        (NSApp?.effectiveAppearance ?? NSAppearance.currentDrawing()).kxIsDark
    }

    static func getTableViewRowSelectedColor() -> NSColor {
        named("tableview_selector_bg_color", NSColor(hex: 0xE8E8E8, alpha: 0.6))
    }

    static func setDivideLineColorFor(_ view: NSView) {
        view.wantsLayer = true
        view.layer?.backgroundColor = (isDarkMode() ? NSColor(hex: 0xFFFFFF, alpha: 0.05) : NSColor(hex: 0xEDEDED)).cgColor
    }

    /// Call from `viewWillLayout` (or similar) so a mode switch is picked up.
    static func setLayerBackgroundWithMainBgColorFor(_ view: NSView?) {
        guard let view else { return }
        view.wantsLayer = true
        view.layer?.backgroundColor = (isDarkMode() ? NSColor(hex: 0x242633) : NSColor.white).cgColor
    }

    static func getDivideLineColor() -> NSColor {
        isDarkMode() ? NSColor(hex: 0xFFFFFF, alpha: 0.05) : NSColor(hex: 0xEDEDED)
    }

    /// main_bg_color (dynamic)
    static func getMainBgColor() -> NSColor { named("main_bg_color", .white) }
    /// title_color (dynamic)
    static func getTitleColor() -> NSColor { named("title_color", NSColor(hex: 0x515151)) }

    static func getMonitorTabBottomBgColor() -> NSColor {
        isDarkMode() ? NSColor(hex: 0x3F404C) : NSColor(hex: 0xF5F5F5)
    }

    static func getMonitorMemoryViewFillColor() -> NSColor {
        isDarkMode() ? NSColor(hex: 0x3F404C) : NSColor(hex: 0xF1F1F1)
    }

    static func getTipsTextColor() -> NSColor { named("tips_text_color", NSColor(hex: 0x94979B)) }
    /// tips_bg_color has no colorset in KXUICommon; falls back to white like the original pre-10.14 path.
    static func getTipsViewBgColor() -> NSColor { named("tips_bg_color", NSColor(hex: 0xFFFFFF)) }
    static func getThirdTextColor() -> NSColor { named("third_text_color", NSColor(hex: 0x000000, alpha: 0.85)) }
    static func getSecondTextColor() -> NSColor { named("second_text_color", NSColor(hex: 0x7E7E7E)) }

    /// Fixed (non-dynamic) title color for the current mode.
    static func getFixedTitleColor() -> NSColor {
        isDarkMode() ? NSColor(hex: 0xFFFFFF) : NSColor(hex: 0x515151)
    }

    /// Fixed (non-dynamic) main background color for the current mode.
    static func getFixedMainBgColor() -> NSColor {
        isDarkMode() ? NSColor(hex: 0x242633) : NSColor(hex: 0xFFFFFF)
    }

    static func getRectangleBtnDisabledBgColor() -> NSColor {
        named("rectangle_button_disabled_bg_color", NSColor(hex: 0xD1FAEF))
    }

    static func getRectangleBtnDisabledTextColor() -> NSColor {
        named("rectangle_button_disabled_text_color", NSColor(hex: 0xFFFFFF))
    }

    static func getDragShadowViewBgColor() -> NSColor {
        isDarkMode() ? NSColor(hex: 0x2C2E3F, alpha: 0.8) : NSColor(hex: 0xD2E3FD, alpha: 0.75)
    }

    static func getSmallBtnBorderColor() -> NSColor { named("small_btn_border_color", NSColor(hex: 0xE5E5E5)) }
    static func getScrollbarColor() -> NSColor { named("scrollbar_color", NSColor(hex: 0x000000, alpha: 0.3)) }

    // MARK: 5.2.0

    static func getColor(_ color: KXColor) -> NSColor {
        getColor(color, lightModeOnly: false)
    }

    static func getColor(_ color: KXColor, lightModeOnly: Bool) -> NSColor {
        if lightModeOnly { return color.lightColor }
        return NSColor(named: color.assetName) ?? (isDarkMode() ? color.darkColor : color.lightColor)
    }

    static func getCGColorRef(_ color: KXColor) -> CGColor {
        (isDarkMode() ? color.darkColor : color.lightColor).cgColor
    }
}
