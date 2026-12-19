// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import CoreImage
import CryptoKit

// Ports of the KXCoreFunction categories still used by module code:
// NSString+Extension, NSString+PathExtension, NSImage+Extension, NSTextField+Extension,
// NSButton+Extension, NSColor+Extension (extras), NSEvent+Extension.

/// Port of `KXSafeSTR`.
func KXSafeSTR(_ value: Any?) -> String {
    value as? String ?? ""
}

/// Port of `binary_multiple()` (disk mode: 1000).
func binary_multiple() -> Int { 1000 }

/// Port of `KXTruncatingMode`.
enum KXTruncatingMode {
    case head
    case tail
    case middle
}

// MARK: - NSString(FileSize) / (Speed) / (KXPath)

extension String {
    private static func multiple(_ diskMode: Bool) -> Double { diskMode ? 1000 : 1024 }

    /// "1.23 GB" (1000-based), port of `+stringFromDiskSize:`.
    static func stringFromDiskSize(_ size: UInt64) -> String {
        stringFromDiskSize(size, delimiter: " ")
    }

    static func stringFromDiskSize(_ size: UInt64, delimiter: String) -> String {
        stringFromSize(size, delimiter: delimiter, diskMode: true)
    }

    /// Number part only (no unit).
    static func sizeStringFromSize(_ size: UInt64, diskMode: Bool) -> String {
        stringFromSize(size, delimiter: " ", diskMode: diskMode, needUnit: false)
    }

    /// Unit part only ("B", "KB", "MB", ...). Note the original uses `> 1000` here.
    static func unitStringFromSize(_ size: UInt64, diskMode: Bool) -> String {
        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        var idx = 0
        var floatSize = Double(size)
        while floatSize > 1000, idx < units.count - 1 {
            idx += 1
            floatSize /= multiple(diskMode)
        }
        return units[idx]
    }

    static func stringFromSize(_ size: UInt64, delimiter: String, diskMode: Bool) -> String {
        stringFromSize(size, delimiter: delimiter, diskMode: diskMode, needUnit: true)
    }

    static func stringFromSize(_ size: UInt64, delimiter: String, diskMode: Bool, needUnit: Bool) -> String {
        let units = ["", "K", "M", "G", "T", "P", "E", "Z", "Y"]
        let multiplier = multiple(diskMode)
        var exponent = 0
        var bytes = Double(size)
        while bytes >= multiplier, exponent < units.count - 1 {
            bytes /= multiplier
            exponent += 1
        }
        let formatter = NumberFormatter()
        formatter.maximumFractionDigits = 2
        formatter.maximumIntegerDigits = 3
        formatter.maximumSignificantDigits = 3
        formatter.usesSignificantDigits = true
        formatter.numberStyle = .decimal
        if (1000 - bytes) < 0.1 {
            bytes = 1
            exponent += 1
        }
        let number = formatter.string(from: NSNumber(value: bytes)) ?? "0"
        if needUnit {
            return "\(number)\(delimiter)\(units[Swift.min(exponent, units.count - 1)])B"
        }
        return number
    }

    static func stringFromSize(_ size: UInt64, delimiter: String?, diskMode: Bool, length: UInt8) -> String {
        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        var idx = 0
        var floatSize = Double(size)
        while floatSize > 1000, idx < units.count - 1 {
            idx += 1
            floatSize /= multiple(diskMode)
        }
        let delim = delimiter ?? ""
        if idx == 0 {
            return String(format: "%.0f%@%@", floatSize, delim, units[idx])
        }
        let digits = Swift.max(Int(length) - (Int(log10(floatSize)) + 1), 0)
        return String(format: "%.\(digits)f%@%@", floatSize, delim, units[idx])
    }

    static func stringFromMBSize(_ size: UInt64, delimiter: String?, diskMode: Bool) -> String {
        let units = ["B", "KB", "MB"]
        var idx = 0
        var floatSize = Double(size)
        while floatSize > 1000, idx < units.count - 1 {
            idx += 1
            floatSize /= multiple(diskMode)
        }
        let delim = delimiter ?? ""
        if idx == 0 { return String(format: "%3.0f%@%@", floatSize, delim, units[idx]) }
        if floatSize > 100 { return String(format: "%.0f%@%@", floatSize, delim, units[idx]) }
        return String(format: "%.1f%@%@", floatSize, delim, units[idx])
    }

    /// "1.2 KB/s" (1024-based with 1000 thresholds, like the original).
    static func stringFromNetSpeed(_ value: CGFloat) -> String {
        netSpeed(value, spacing: " ")
    }

    static func stringFromNetSpeedWithoutSpacing(_ value: CGFloat) -> String {
        netSpeed(value, spacing: "")
    }

    private static func netSpeed(_ value: CGFloat, spacing: String) -> String {
        let v: Float
        let unit: String
        if value > 1000 * 1000 {
            v = Float(value) / (1024 * 1024); unit = "MB/s"
        } else if value > 1000 {
            v = Float(value) / 1024; unit = "KB/s"
        } else {
            v = Float(value); unit = "B/s"
        }
        return String(format: "%.1f%@%@", v, spacing, unit)
    }

    /// Port of `-isParentPath:` (self is the parent).
    func isParentPath(_ childPath: String) -> Bool {
        var parent = self
        var child = childPath
        while parent.hasSuffix("/") { parent.removeLast() }
        while child.hasSuffix("/") { child.removeLast() }
        let parentComponents = (parent as NSString).pathComponents
        let childComponents = (child as NSString).pathComponents
        if parentComponents.count >= childComponents.count { return false }
        for i in 0..<parentComponents.count where parentComponents[i] != childComponents[i] {
            return false
        }
        return true
    }

    /// Port of `+getUserHomePath` ("/Users/<name>", even inside a sandbox).
    static func getUserHomePath() -> String {
        let homePath = FileManager.default.homeDirectoryForCurrentUser.path
        let parts = homePath.components(separatedBy: "/")
        if parts.count <= 2 { return "/Users/\(NSUserName())" }
        return "/Users/\(parts[2])"
    }

    /// Port of `-truncatesString:length:`.
    func truncatesString(_ mode: KXTruncatingMode, length: Int) -> String {
        if length <= 0 { return "" }
        let ns = self as NSString
        if ns.length <= length { return self }
        let truncate: String
        switch length {
        case 1: truncate = ""
        case 2: truncate = "."
        case 3: truncate = ".."
        default: truncate = "..."
        }
        let tlen = (truncate as NSString).length
        var range = NSRange(location: 0, length: ns.length + tlen - length)
        switch mode {
        case .head: range.location = 0
        case .tail: range.location = length - tlen
        case .middle: range.location = (length - tlen) / 2
        }
        return ns.replacingCharacters(in: range, with: truncate)
    }

    /// Port of `-versionString` (first `\d+(\.\d+)*` match).
    var versionString: String? {
        guard let r = range(of: "\\d+(\\.\\d+)*", options: .regularExpression) else { return nil }
        return String(self[r])
    }

    /// Port of `-buildVersionString` (version inside parentheses).
    var buildVersionString: String? {
        guard let r = range(of: "(?<=\\().*(?=\\))", options: .regularExpression) else { return nil }
        return String(self[r]).versionString
    }

    /// Port of `-compareVersion:`: true when self is higher than `otherVersion`.
    func compareVersion(_ otherVersion: String?) -> Bool {
        guard let otherVersion, self != otherVersion else { return false }
        let a = components(separatedBy: ".")
        let b = otherVersion.components(separatedBy: ".")
        for i in 0..<a.count {
            if i > b.count - 1 { return true }
            let x = Int(a[i]) ?? 0
            let y = Int(b[i]) ?? 0
            if x < y { return false }
            if x > y { return true }
            if i == a.count - 1, i < b.count - 1 {
                for j in (i + 1)..<b.count where (Int(b[j]) ?? 0) > 0 {
                    return false
                }
            }
        }
        return true
    }

    /// Port of `-findBundlePath`.
    func findBundlePath() -> String? {
        if isEmpty { return nil }
        if NSWorkspace.shared.isFilePackage(atPath: self) { return self }
        let parent = (self as NSString).deletingLastPathComponent
        if parent.count == count { return nil }
        return parent.findBundlePath()
    }

    /// Port of `-md5String`.
    var md5String: String {
        Insecure.MD5.hash(data: Data(utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Port of NSString+PathExtension. No sandbox in KoiX, so this is `expandingTildeInPath`.
    var stringByExpandingTildeInPathIgnoreSandbox: String {
        (self as NSString).expandingTildeInPath
    }
}

// MARK: - NSImage+Extension

extension NSImage {
    /// Port of `+imageNamed:withClass:`; every image lives in the app's catalogs.
    static func imageNamed(_ name: String, withClass cls: AnyClass? = nil) -> NSImage? {
        if let cls, let image = Bundle(for: cls).image(forResource: name) { return image }
        return NSImage(named: name)
    }

    /// Port of `-imageWithBlur:`.
    func imageWithBlur(_ blurRadius: CGFloat) -> NSImage? {
        guard let tiff = tiffRepresentation,
              let source = CGImageSourceCreateWithData(tiff as CFData, nil) else { return nil }
        let result = NSImage(size: size)
        for idx in 0..<CGImageSourceGetCount(source) {
            guard let cg = CGImageSourceCreateImageAtIndex(source, idx, nil) else { continue }
            let pixelSize = NSSize(width: cg.width, height: cg.height)
            let filter = CIFilter(name: "CIGaussianBlur")!
            filter.setDefaults()
            filter.setValue(blurRadius * pixelSize.width / size.width, forKey: kCIInputRadiusKey)
            filter.setValue(CIImage(cgImage: cg), forKey: kCIInputImageKey)
            guard let output = filter.outputImage else { continue }
            let crop = output.cropped(to: CGRect(origin: .zero, size: pixelSize))
            result.addRepresentation(NSCIImageRep(ciImage: crop))
        }
        return result
    }
}

// MARK: - NSTextField+Extension

extension NSTextField {
    func setBlueAttributedWithRange(_ str: String, blueRange range: NSRange) {
        setAttributedWithColorRange(str, colorRange: range, color: .mgrTxtBlueColor)
    }

    func setAttributedWithColorRange(_ str: String, colorRange range: NSRange, color: NSColor) {
        stringValue = str
        let attributed = NSMutableAttributedString(attributedString: attributedStringValue)
        attributed.addAttribute(.foregroundColor, value: color, range: range)
        attributedStringValue = attributed
    }

    /// Port of `+labelWithStringCompat:`.
    static func labelWithStringCompat(_ stringValue: String) -> NSTextField {
        let label = NSTextField()
        label.isEditable = false
        label.drawsBackground = false
        label.isBordered = false
        label.stringValue = stringValue
        return label
    }
}

// MARK: - NSButton+Extension

extension NSButton {
    func setTitle(_ aString: String, withColor color: NSColor) {
        title = aString
        setFontColor(color)
    }

    func setAttributedTitle(_ aString: NSAttributedString, withColor color: NSColor) {
        attributedTitle = aString
        setFontColor(color)
    }

    /// Re-colors the whole attributed title.
    @objc func setFontColor(_ color: NSColor) {
        let attributed = NSMutableAttributedString(attributedString: attributedTitle)
        attributed.addAttribute(.foregroundColor, value: color, range: NSRange(location: 0, length: attributed.length))
        attributedTitle = attributed
    }

    func setFontColor(_ color: NSColor, range: NSRange) {
        let attributed = NSMutableAttributedString(attributedString: attributedTitle)
        attributed.addAttribute(.foregroundColor, value: color, range: range)
        attributedTitle = attributed
    }
}

// MARK: - NSColor+Extension (extras; `init(hex:alpha:)` lives in Shared/KXFormat.swift)

extension NSColor {
    static func colorWithHex(_ hex: Int, alpha: CGFloat = 1) -> NSColor { NSColor(hex: hex, alpha: alpha) }

    static var mgrButtonBlueColor: NSColor { NSColor(srgbRed: 0, green: 103.0 / 255, blue: 192.0 / 255, alpha: 1) }
    static var mgrTitleColor: NSColor { .white }
    static var mgrTextColor: NSColor { NSColor(hex: 0x9BA0A9) }
    static var mgrNotKeyTextColor: NSColor { NSColor(hex: 0x686A6D) }
    static var mgrTxtBlueColor: NSColor { NSColor(hex: 0x0787FF) }

    static var intlBlueColor: NSColor { NSColor(hex: 0x0091FF) }
    static var intlGreenColor: NSColor { NSColor(hex: 0x7BCF8C) }
    static var intlGrayColor: NSColor { NSColor(hex: 0xE6ECF1) }
    static var intlTitleColor: NSColor { NSColor(hex: 0x616C72) }
    static var intlTextColor: NSColor { NSColor(hex: 0xA5B0B5) }

    /// Port of `-convertToCGColor`.
    func convertToCGColor() -> CGColor { cgColor }

    /// Port of `+createCGColorWithSRGB:green:blue:alpha:` (components 0...255, alpha 0...1).
    static func createCGColorWithSRGB(_ r: CGFloat, green g: CGFloat, blue b: CGFloat, alpha: CGFloat) -> CGColor {
        CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: alpha)
    }
}

// MARK: - NSEvent+Extension

extension NSEvent {
    @MainActor static func mouseLocationInView(_ view: NSView) -> NSPoint {
        let point = NSEvent.mouseLocation
        guard let window = view.window else { return view.convert(point, from: nil) }
        let inWindow = window.convertFromScreen(NSRect(origin: point, size: .zero)).origin
        return view.convert(inWindow, from: nil)
    }

    @MainActor static func mouseInView(_ view: NSView) -> Bool {
        NSPointInRect(mouseLocationInView(view), view.bounds)
    }
}
