// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXUninstallerDetector: finds an app's own uninstaller next to it or in /Applications/Utilities.
final class UNUninstallerDetector {
    nonisolated(unsafe) static let shared = UNUninstallerDetector()

    /// File name patterns (lower case).
    private let patterns = ["uninstall*.app", "*uninstaller.app", "remove*.app", "*remover.app", "*uninstall.app",
                            "uninstall*", "remove*", "*uninstaller*", "*remover*"]
    private let keywords = ["uninstall", "remove", "delete", "uninstaller", "remover"]

    /// The uninstaller path, or its folder when several were found; nil when there is none.
    func detectUninstaller(for app: UNLocalApp) -> String? {
        let appPath = app.bundlePath
        let appName = app.showName
        guard !appPath.isEmpty, !appName.isEmpty else { return nil }
        // System folders never hold an app-specific uninstaller next to the app.
        var directory = UNPath.deletingLast(appPath)
        let systemDirectories = ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Library"]
        if !systemDirectories.contains(directory) {
            let found = findUninstallers(inPath: directory, appName: appName).filter { $0 != appPath }
            if !found.isEmpty { return process(found, in: directory) }
        }
        directory = "/Applications/Utilities"
        let found = findUninstallers(inPath: directory, appName: appName)
        if !found.isEmpty { return process(found, in: directory) }
        return nil
    }

    /// One uninstaller: its path; several: the folder, so the user picks in Finder.
    private func process(_ paths: [String], in directory: String) -> String? {
        if paths.count == 1 { return paths.first }
        return paths.count > 1 ? directory : nil
    }

    func findUninstallers(inPath path: String, appName: String) -> [String] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: path), let contents = try? fm.contentsOfDirectory(atPath: path) else { return [] }
        var result = contents.filter { isUninstallerFile($0, appName: appName) }.map { UNPath.join(path, $0) }.filter(isValidUninstaller)
        // Uninstallers naming the app first.
        let lowerApp = appName.lowercased()
        result.sort { a, b in
            let n1 = UNPath.lastComponent(a), n2 = UNPath.lastComponent(b)
            let c1 = n1.lowercased().contains(lowerApp), c2 = n2.lowercased().contains(lowerApp)
            if c1 != c2 { return c1 }
            return n1.compare(n2) == .orderedAscending
        }
        return result
    }

    func isValidUninstaller(_ path: String) -> Bool {
        guard FileManager.default.fileExists(atPath: path) else { return false }
        let ext = UNPath.ext(path).lowercased()
        if ext == "app" {
            guard let bundle = Bundle(path: path) else { return false }
            return bundle.executablePath != nil
        }
        return !["nib", "xib", "plist", "strings", "txt", "log"].contains(ext)
    }

    private func isUninstallerFile(_ fileName: String, appName: String) -> Bool {
        let lower = fileName.lowercased()
        if keywords.contains(where: { lower.contains($0) }) { return true }
        if patterns.contains(where: { matches(lower, $0) }) { return true }
        return false
    }

    private func matches(_ string: String, _ pattern: String) -> Bool {
        let regex = "^" + pattern.replacingOccurrences(of: "*", with: ".*") + "$"
        return string.range(of: regex, options: [.regularExpression, .caseInsensitive]) != nil
    }
}
