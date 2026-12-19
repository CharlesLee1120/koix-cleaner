// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Port of QMCoreFunction `QMShellExcuteHelper`: run a command and return its stdout.
final class QMShellExcuteHelper {
    static let defaultTimeout: TimeInterval = 10

    /// Runs `cmd` with `/bin/bash -c`.
    @discardableResult
    static func excuteCmd(_ cmd: String, timeout: TimeInterval = defaultTimeout) -> String? {
        if cmd.isEmpty { return nil }
        return executeLaunchPath("/bin/bash", arguments: ["-c", cmd], timeout: timeout)
    }

    /// Runs an executable directly (no shell). `timeout <= 0` waits forever.
    @discardableResult
    static func executeLaunchPath(_ launchPath: String, arguments: [String], timeout: TimeInterval = defaultTimeout) -> String? {
        if launchPath.isEmpty { return nil }
        return run(launchPath, arguments, timeout: timeout).output
    }

    /// Runs a shell script with `/bin/sh`.
    @discardableResult
    static func executeScript(_ scriptPath: String, arguments scriptArguments: [String]? = nil) -> String? {
        var isDir: ObjCBool = false
        guard scriptPath.count >= 2,
              FileManager.default.fileExists(atPath: scriptPath, isDirectory: &isDir), !isDir.boolValue else { return nil }
        return run("/bin/sh", [scriptPath] + (scriptArguments ?? []), timeout: 0).output
    }

    /// Runs and returns (stdout, exit status). Status is -1 when the process could not start.
    static func run(_ launchPath: String, _ arguments: [String], timeout: TimeInterval = defaultTimeout) -> (output: String?, status: Int32) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: launchPath)
        task.arguments = arguments
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do {
            try task.run()
        } catch {
            NSLog("QMShellExcuteHelper: launch %@ failed: %@", launchPath, error.localizedDescription)
            return (nil, -1)
        }
        var timer: DispatchWorkItem?
        if timeout > 0 {
            let item = DispatchWorkItem { [weak task] in
                if let task, task.isRunning { task.terminate() }
            }
            timer = item
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: item)
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        timer?.cancel()
        try? pipe.fileHandleForReading.close()
        return (String(data: data, encoding: .utf8), task.terminationStatus)
    }
}
