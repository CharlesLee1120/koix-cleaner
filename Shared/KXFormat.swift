// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Byte count in Finder style (port of KXSize / NSString+Extension sizing helpers).
func KXSize(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

func KXSize(_ bytes: UInt64) -> String {
    KXSize(Int64(clamping: bytes))
}

/// Decimal (1000-based) size split into number and unit, as many original screens
/// show the number and unit in separate labels.
func KXSizeParts(_ bytes: Int64) -> (number: String, unit: String) {
    let units = ["B", "KB", "MB", "GB", "TB", "PB"]
    var value = Double(max(bytes, 0))
    var index = 0
    while value >= 1000, index < units.count - 1 {
        value /= 1000
        index += 1
    }
    let number = index == 0 ? String(format: "%.0f", value) : String(format: value >= 100 ? "%.0f" : "%.1f", value)
    return (number, units[index])
}

extension NSColor {
    /// Port of `+[NSColor colorWithHex:]` (0xRRGGBB, sRGB).
    convenience init(hex: Int, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xff) / 255,
                  green: CGFloat((hex >> 8) & 0xff) / 255,
                  blue: CGFloat(hex & 0xff) / 255,
                  alpha: alpha)
    }
}

func KXRGB(_ hex: Int) -> NSColor { NSColor(hex: hex) }

extension NSAppearance {
    var kxIsDark: Bool {
        bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }
}

extension NSView {
    var kxIsDark: Bool { effectiveAppearance.kxIsDark }
}

/// Run on the main queue (immediately if already there).
func KXMain(_ block: @escaping @MainActor @Sendable () -> Void) {
    if Thread.isMainThread { MainActor.assumeIsolated(block) } else { DispatchQueue.main.async(execute: block) }
}
