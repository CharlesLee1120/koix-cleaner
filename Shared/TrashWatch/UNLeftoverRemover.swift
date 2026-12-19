// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of LMFileGroup -delSelectedItem: without the root daemon.
///
/// Everything is first attempted with user privileges (files go to the Trash). What the user
/// cannot do (root-owned files, system launchd plists, kernel extensions, pkg receipts) is batched
/// into a single administrator prompt. Only the selected items are touched.
final class UNLeftoverRemover {
    private struct AdminStep {
        let item: UNFileItem?
        let lines: [String]
    }

    private let fm = FileManager.default
    private var steps: [AdminStep] = []
    private var reservedTrashNames = Set<String>()

    /// Paths never touched, whatever a rule matched.
    private static var protectedPaths: Set<String> {
        let home = NSHomeDirectory()
        return ["/", "/Applications", "/Library", "/System", "/Users", "/Users/Shared", "/bin", "/sbin", "/usr", "/cores",
                "/private", "/var", "/etc", "/opt", "/Volumes", "/Library/Application Support", "/Library/Caches",
                "/Library/Preferences", "/Library/Logs", "/Library/LaunchAgents", "/Library/LaunchDaemons",
                "/Library/Extensions", "/Library/Filesystems", "/Library/PreferencePanes", "/Library/StartupItems",
                home, home + "/Library", home + "/.Trash", home + "/Applications", home + "/Desktop", home + "/Documents",
                home + "/Downloads", home + "/Library/Application Support", home + "/Library/Caches",
                home + "/Library/Preferences", home + "/Library/Containers", home + "/Library/Logs",
                home + "/Library/LaunchAgents", home + "/Library/Saved Application State"]
    }

    static func isSafeTarget(_ path: String) -> Bool {
        guard KXPrivileged.isSafeToRemove(path) else { return false }
        let standardized = (path as NSString).standardizingPath
        guard standardized.hasPrefix("/"), !path.contains("/../"), !path.hasSuffix("/..") else { return false }
        if protectedPaths.contains(standardized) || protectedPaths.contains(UNPath.resolved(standardized)) { return false }
        return (standardized as NSString).pathComponents.count >= 3
    }

    /// Removes `items`; returns the identities of the items that are gone afterwards.
    /// `forgetPkg` is a pkg receipt to forget once every path in `whenGone` no longer exists.
    func remove(_ items: [UNFileItem], forgetPkg: String?, whenGone: [String]) -> Set<ObjectIdentifier> {
        var removed = Set<ObjectIdentifier>()
        for item in items {
            switch item.type {
            case .signal:
                // The original only logged signal items (the app is quit before uninstalling).
                removed.insert(ObjectIdentifier(item))
            case .loginItem:
                // Root can't remove session login items; this runs as the user.
                UNLoginItemManager.removeLoginItems(byName: item.path)
                removed.insert(ObjectIdentifier(item))
            case .kextWithBundleId:
                queueKextByBundleId(item)
            case .kextWithPath:
                queueKextByPath(item)
            case .daemon:
                unloadLaunchPlist(item)
                if trashOrQueue(item) { removed.insert(ObjectIdentifier(item)) }
            default:
                if trashOrQueue(item) { removed.insert(ObjectIdentifier(item)) }
            }
        }
        if let forgetPkg, Self.isValidIdentifier(forgetPkg, extra: "-") {
            let tests = whenGone.map { "[ ! -e \(Self.quote($0)) ]" }
            let condition = tests.isEmpty ? "true" : tests.joined(separator: " && ")
            steps.append(AdminStep(item: nil, lines: ["if \(condition); then /usr/sbin/pkgutil --forget \(Self.quote(forgetPkg)); fi"]))
        }
        guard !steps.isEmpty else { return removed }
        // A trailing `true` so one failed line doesn't hide the others; results are checked on disk.
        let ok = UNPrivilegedRunner.run(steps.flatMap(\.lines) + ["true"],
                                        reason: KXText("需要管理员权限以删除受保护的文件。", "Administrator permission is needed to remove protected files."))
        for step in steps {
            guard let item = step.item else { continue }
            if item.type == .kextWithBundleId {
                let path = Self.kextPath(bundleId: item.path)
                if ok && (path == nil || !fileExists(path!)) { removed.insert(ObjectIdentifier(item)) }
            } else if !fileExists(item.path) {
                removed.insert(ObjectIdentifier(item))
            }
        }
        return removed
    }

    private func fileExists(_ path: String) -> Bool {
        var st = stat()
        return lstat(path, &st) == 0
    }

    /// Moves the item to the Trash as the user; queues an admin move when that is not allowed.
    private func trashOrQueue(_ item: UNFileItem) -> Bool {
        guard fileExists(item.path) else { return true }
        guard Self.isSafeTarget(item.path) else {
            NSLog("[UNLeftoverRemover] refuse protected path %@", item.path)
            return false
        }
        // Already in the Trash (the app dropped there by the user): removing means deleting.
        if Self.isInsideTrash(item.path) {
            if (try? fm.removeItem(atPath: item.path)) != nil { return true }
            steps.append(AdminStep(item: item, lines: ["/bin/rm -rf -- \(Self.quote(item.path))"]))
            return false
        }
        UNTrashWatch.markAsHandled(trashNames: [item.name])
        do {
            var resulting: NSURL?
            try fm.trashItem(at: URL(fileURLWithPath: item.path), resultingItemURL: &resulting)
            if let name = resulting?.lastPathComponent, name != item.name { UNTrashWatch.markAsHandled(trashNames: [name]) }
            return true
        } catch {
            steps.append(AdminStep(item: item, lines: [adminTrashLine(item.path, permanentFallback: item.type != .other)]))
            return false
        }
    }

    private static func isInsideTrash(_ path: String) -> Bool {
        let trash = UNPath.resolved(UNPath.expand("~/.Trash"))
        let resolved = UNPath.resolved(path)
        return resolved != trash && resolved.hasPrefix(trash + "/")
    }

    /// `mv` into the user's Trash as root. Like the original daemon, leftovers other than
    /// "Other" files are deleted when they can't be moved.
    private func adminTrashLine(_ path: String, permanentFallback: Bool) -> String {
        let destination = trashDestination(for: path)
        let move = "/bin/mv -f -- \(Self.quote(path)) \(Self.quote(destination)) && /usr/sbin/chown -R \(getuid()) \(Self.quote(destination))"
        return permanentFallback ? "\(move) || /bin/rm -rf -- \(Self.quote(path))" : move
    }

    private func trashDestination(for path: String) -> String {
        let trash = UNPath.expand("~/.Trash")
        let name = UNPath.lastComponent(path)
        var candidate = name
        var n = 0
        let ext = UNPath.ext(name), base = UNPath.deletingExt(name)
        let stamp = Int(Date().timeIntervalSince1970)
        while fm.fileExists(atPath: UNPath.join(trash, candidate)) || reservedTrashNames.contains(candidate) {
            n += 1
            let suffix = n == 1 ? " \(stamp)" : " \(stamp)-\(n)"
            candidate = ext.isEmpty ? base + suffix : base + suffix + "." + ext
        }
        reservedTrashNames.insert(candidate)
        UNTrashWatch.markAsHandled(trashNames: [candidate])
        return UNPath.join(trash, candidate)
    }

    /// `launchctl unload` as the user; system plists are also unloaded as root.
    private func unloadLaunchPlist(_ item: UNFileItem) {
        guard UNPath.ext(item.path).lowercased() == "plist" else { return }
        _ = QMShellExcuteHelper.executeLaunchPath("/bin/launchctl", arguments: ["unload", item.path])
        let path = item.path
        guard path.hasPrefix("/Library/LaunchDaemons/") || path.hasPrefix("/Library/LaunchAgents/") else { return }
        guard !["..", ";", "|", "&", "`", "$"].contains(where: { path.contains($0) }), fileExists(path) else { return }
        steps.append(AdminStep(item: nil, lines: ["/bin/launchctl unload \(Self.quote(path))"]))
    }

    /// Port of McCoreFunction -uninstallKextWithBundleId: (unload, then remove the kext), batched.
    private func queueKextByBundleId(_ item: UNFileItem) {
        let bundleId = item.path
        guard Self.isValidIdentifier(bundleId, extra: "-_") else { return }
        var lines = ["/usr/bin/kmutil unload -b \(Self.quote(bundleId)) 2>/dev/null"]
        if let path = Self.kextPath(bundleId: bundleId), Self.isSafeTarget(path) {
            lines.append(adminTrashLine(path, permanentFallback: true))
        }
        steps.append(AdminStep(item: item, lines: lines))
    }

    private static func kextPath(bundleId: String) -> String? {
        for dir in ["/Library/Extensions", "/Library/StagedExtensions/Library/Extensions"] {
            for name in (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [] where name.hasSuffix(".kext") {
                let path = UNPath.join(dir, name)
                if Bundle(path: path)?.bundleIdentifier == bundleId { return path }
            }
        }
        return nil
    }

    /// Port of McCoreFunction -uninstallKextWithPath: (same path checks), batched.
    private func queueKextByPath(_ item: UNFileItem) {
        let path = item.path
        let resolved = UNPath.resolved(path)
        guard resolved.hasPrefix("/Library/Extensions/") || resolved.hasPrefix("/System/Library/Extensions/")
                || resolved.hasPrefix("/Library/Application Support/"),
              !path.contains(".."), fileExists(path), Self.isSafeTarget(path) else { return }
        var lines: [String] = []
        if let bundleId = Bundle(path: path)?.bundleIdentifier, Self.isValidIdentifier(bundleId, extra: "-_") {
            lines.append("/usr/bin/kmutil unload -b \(Self.quote(bundleId)) 2>/dev/null")
        }
        lines.append(adminTrashLine(path, permanentFallback: true))
        steps.append(AdminStep(item: item, lines: lines))
    }

    static func isValidIdentifier(_ s: String, extra: String) -> Bool {
        guard !s.isEmpty else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789." + extra)
        return s.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    static func quote(_ s: String) -> String { KXPrivileged.quote(s) }
}

/// One administrator prompt for a batch of shell lines (replaces the root daemon).
enum UNPrivilegedRunner {
    @discardableResult
    static func run(_ lines: [String], reason: String) -> Bool {
        guard !lines.isEmpty else { return true }
        let script = lines.joined(separator: "\n")
        return KXPrivileged.runShell(script, prompt: reason)
    }
}
