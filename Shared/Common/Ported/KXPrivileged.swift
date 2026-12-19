// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Root operations without a daemon: one `do shell script … with administrator privileges`
/// (NSAppleScript) per call, so a whole batch of paths costs a single password prompt.
/// macOS caches the authorization for a few minutes within the process.
///
/// Every path is single-quoted with `quote(_:)`; `removeItems` refuses system-critical paths.
enum KXPrivileged {
    /// Single-quotes `s` for /bin/sh (`it's` → `'it'\''s'`).
    static func quote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Runs `shellCommand` (may be several lines) as root after one admin prompt.
    /// Returns false if the user cancels or the script exits non-zero.
    @discardableResult
    static func run(shellCommand: String) -> Bool {
        runShell(shellCommand, prompt: nil)
    }

    /// Same as `run(shellCommand:)` with a custom prompt text shown in the password dialog.
    @discardableResult
    static func runShell(_ script: String, prompt: String?) -> Bool {
        runShellWithOutput(script, prompt: prompt) != nil
    }

    /// Returns stdout, or nil on failure / cancel.
    static func runShellWithOutput(_ script: String, prompt: String?) -> String? {
        let trimmed = script.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "" }
        var source = "do shell script \"\(appleScriptEscape(script))\" with administrator privileges"
        if let prompt, !prompt.isEmpty {
            source += " with prompt \"\(appleScriptEscape(prompt))\""
        }
        var output: String?
        let work = {
            var error: NSDictionary?
            let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
            if let error {
                NSLog("KXPrivileged: failed (%@)", (error[NSAppleScript.errorMessage] as? String) ?? "\(error)")
                output = nil
            } else {
                output = result?.stringValue ?? ""
            }
        }
        if Thread.isMainThread { work() } else { DispatchQueue.main.sync(execute: work) }
        return output
    }

    /// `rm -rf` for all `paths` in one prompt (chunked into several command lines).
    /// Unsafe paths (relative, "/", top-level system folders, home folders…) are skipped.
    @discardableResult
    static func removeItems(_ paths: [String]) -> Bool {
        let safe = paths.filter(isSafeToRemove)
        if safe.isEmpty { return paths.isEmpty }
        return run(shellCommand: chunkedCommand("/bin/rm -rf --", safe)) && safe.count == paths.count
    }

    /// Moves `paths` into `~/.Trash` of the current user (root mv, Finder-like renaming).
    @discardableResult
    static func moveItemsToTrash(_ paths: [String]) -> Bool {
        let safe = paths.filter(isSafeToRemove)
        if safe.isEmpty { return paths.isEmpty }
        let trash = (NSHomeDirectory() as NSString).appendingPathComponent(".Trash")
        var lines: [String] = []
        var used = Set<String>()
        let fm = FileManager.default
        for path in safe {
            let name = (path as NSString).lastPathComponent
            let base = (name as NSString).deletingPathExtension
            let ext = (name as NSString).pathExtension
            var candidate = name
            var index = 1
            while fm.fileExists(atPath: (trash as NSString).appendingPathComponent(candidate)) || used.contains(candidate) {
                candidate = ext.isEmpty ? "\(base) \(index)" : "\(base) \(index).\(ext)"
                index += 1
            }
            used.insert(candidate)
            let dest = (trash as NSString).appendingPathComponent(candidate)
            lines.append("/bin/mv -f -- \(quote(path)) \(quote(dest)) && /usr/sbin/chown -R \(getuid()) \(quote(dest))")
        }
        return run(shellCommand: lines.joined(separator: "\n")) && safe.count == paths.count
    }

    /// Truncates files to zero length in one prompt.
    @discardableResult
    static func truncateItems(_ paths: [String]) -> Bool {
        let safe = paths.filter(isSafeToRemove)
        if safe.isEmpty { return paths.isEmpty }
        return run(shellCommand: safe.map { ": > \(quote($0))" }.joined(separator: "\n"))
    }

    /// Builds `prefix 'a' 'b' …` lines no longer than ~200 KB each.
    static func chunkedCommand(_ prefix: String, _ args: [String]) -> String {
        var lines: [String] = []
        var current = prefix
        for arg in args {
            let q = quote(arg)
            if current.utf8.count + q.utf8.count > 200_000, current != prefix {
                lines.append(current)
                current = prefix
            }
            current += " " + q
        }
        if current != prefix { lines.append(current) }
        return lines.joined(separator: "\n")
    }

    private static let protectedPaths: Set<String> = [
        "/", "/Applications", "/Library", "/System", "/Users", "/bin", "/sbin", "/usr", "/etc", "/var",
        "/private", "/private/var", "/private/etc", "/private/tmp", "/tmp", "/opt", "/cores", "/Volumes",
        "/Library/Application Support", "/Library/Caches", "/Library/LaunchAgents", "/Library/LaunchDaemons",
        "/Library/Extensions", "/Library/Preferences", "/Library/Logs", "/Users/Shared",
    ]

    /// Absolute, no "..", not a protected system folder, not the user's home or ~/Library itself.
    static func isSafeToRemove(_ path: String) -> Bool {
        guard path.hasPrefix("/"), !path.contains("/../"), !path.hasSuffix("/.."), !path.contains("\0") else { return false }
        let std = (path as NSString).standardizingPath
        if protectedPaths.contains(std) || std.hasPrefix("/System/") { return false }
        let home = NSHomeDirectory()
        if std == home || std == (home as NSString).appendingPathComponent("Library") { return false }
        let components = (std as NSString).pathComponents
        // "/Users/<name>" itself.
        if components.count <= 3, components.count >= 2, components[1] == "Users" { return false }
        return true
    }

    private static func appleScriptEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\t", with: "\\t")
    }
}
