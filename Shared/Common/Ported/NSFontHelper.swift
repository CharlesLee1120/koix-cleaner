// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXUICommon `NSFontHelper`.
final class NSFontHelper {
    static func getLightPingFangFont(_ fontsize: CGFloat) -> NSFont {
        NSFont(name: "PingFangSC-Light", size: fontsize) ?? getLightSystemFont(fontsize)
    }

    static func getRegularPingFangFont(_ fontsize: CGFloat) -> NSFont {
        NSFont(name: "PingFangSC-Regular", size: fontsize) ?? getRegularSystemFont(fontsize)
    }

    static func getMediumPingFangFont(_ fontsize: CGFloat) -> NSFont {
        NSFont(name: "PingFangSC-Medium", size: fontsize) ?? getMediumSystemFont(fontsize)
    }

    static func getLightSystemFont(_ fontsize: CGFloat) -> NSFont {
        .systemFont(ofSize: fontsize, weight: .light)
    }

    static func getRegularSystemFont(_ fontsize: CGFloat) -> NSFont {
        .systemFont(ofSize: fontsize, weight: .regular)
    }

    static func getMediumSystemFont(_ fontsize: CGFloat) -> NSFont {
        .systemFont(ofSize: fontsize, weight: .medium)
    }
}

/// Port of `NSFont+LineHeight`.
extension NSFont {
    var lineHeight: CGFloat {
        ceil(ascender + abs(descender) + leading)
    }
}
