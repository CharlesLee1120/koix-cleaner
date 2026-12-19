// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import CryptoKit
import Security

// In-app update from GitHub Releases, without third-party code:
//   check   GET releases/latest and compare the tag with CFBundleShortVersionString
//   fetch   download the release's .zip (only from this repository's release downloads)
//   verify  SHA-256 published by GitHub, bundle identifier, version, code signature
//   swap    a detached /bin/sh waits for the app and the helper to quit, moves the new
//           bundle into place (putting the old one back if that fails) and reopens the app
//
// Publishing a release: tag it "v<version>" and attach a zip with "KoiX Cleaner.app" at its
// top level, built with that same MARKETING_VERSION.

/// A published release.
struct UPDRelease: Sendable, Equatable {
    let version: String
    let notes: String
    let pageURL: URL
    /// Zip holding the app; nil when the release has no usable archive.
    let archiveURL: URL?
    let archiveSize: Int64
    /// Lowercase hex SHA-256 of the archive, when GitHub reports one.
    let sha256: String?
}

enum UPDError: Error, Equatable {
    case invalidResponse, checksumMismatch, unpackFailed, invalidApp, cancelled
}

enum UPDVersion {
    static var current: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }

    /// "v1.2.0" → [1, 2, 0]. Anything after the dotted numbers ("-beta.1") is ignored.
    static func components(_ version: String) -> [Int] {
        var text = Substring(version.trimmingCharacters(in: .whitespacesAndNewlines))
        if text.first == "v" || text.first == "V" { text = text.dropFirst() }
        let numeric = text.prefix { $0.isASCII && ($0.isNumber || $0 == ".") }
        return numeric.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) ?? 0 }
    }

    static func isNewer(_ version: String, than other: String) -> Bool {
        let a = components(version), b = components(other)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}

// MARK: - Check

enum UPDChecker {
    private struct Payload: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: String
            let size: Int64?
            let digest: String?
        }
        let tag_name: String
        let body: String?
        let html_url: String?
        let assets: [Asset]?
    }

    /// No cookies, no cache, nothing written to disk.
    static let session = URLSession(configuration: .ephemeral)

    /// Where the latest release is read from, and the only place archives may come from.
    /// Debug builds can be pointed at a test feed with the environment variables
    /// KX_UPDATE_FEED_URL and KX_UPDATE_DOWNLOAD_PREFIX; release builds ignore them.
    private static let source: (feed: URL, downloadPrefix: String) = {
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        if let feed = environment["KX_UPDATE_FEED_URL"].flatMap(URL.init(string:)),
           let prefix = environment["KX_UPDATE_DOWNLOAD_PREFIX"], !prefix.isEmpty {
            return (feed, prefix)
        }
        #endif
        return (KXConstants.latestReleaseAPIURL, KXConstants.releaseDownloadPrefix)
    }()

    static func latest() async throws -> UPDRelease {
        var request = URLRequest(url: source.feed, cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UPDError.invalidResponse }
        return try parse(data)
    }

    static func parse(_ data: Data) throws -> UPDRelease {
        guard let payload = try? JSONDecoder().decode(Payload.self, from: data),
              !UPDVersion.components(payload.tag_name).isEmpty else { throw UPDError.invalidResponse }
        var version = payload.tag_name.trimmingCharacters(in: .whitespacesAndNewlines)
        if version.hasPrefix("v") || version.hasPrefix("V") { version.removeFirst() }

        // Only a zip served from this repository's release downloads is accepted.
        let asset = payload.assets?.first {
            $0.name.lowercased().hasSuffix(".zip") && $0.browser_download_url.hasPrefix(source.downloadPrefix)
        }
        var page = KXConstants.releasesURL
        if let text = payload.html_url, text.hasPrefix(KXConstants.releasesURL.absoluteString), let url = URL(string: text) {
            page = url
        }
        return UPDRelease(version: version,
                          notes: (payload.body ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                          pageURL: page,
                          archiveURL: asset.flatMap { URL(string: $0.browser_download_url) },
                          archiveSize: asset?.size ?? 0,
                          sha256: asset.flatMap { sha256(fromDigest: $0.digest) })
    }

    /// "sha256:<64 hex>" → the hex part, lowercased.
    private static func sha256(fromDigest digest: String?) -> String? {
        guard let digest, digest.lowercased().hasPrefix("sha256:") else { return nil }
        let hex = digest.dropFirst(7).lowercased()
        return hex.count == 64 && hex.allSatisfy(\.isHexDigit) ? hex : nil
    }
}

// MARK: - Install

enum UPDInstaller {
    /// Whether the running bundle can be replaced where it is. Not when it runs translocated
    /// (opened straight from a download), from a read-only volume, or from a folder the user
    /// cannot write to.
    static var canInstallInPlace: Bool {
        let app = Bundle.main.bundleURL
        if app.path.contains("/AppTranslocation/") { return false }
        let fm = FileManager.default
        return fm.isWritableFile(atPath: app.deletingLastPathComponent().path) && fm.isDeletableFile(atPath: app.path)
    }

    /// A private folder for the download, preferably on the app's volume so the swap is a rename.
    static func makeStagingDirectory() throws -> URL {
        let fm = FileManager.default
        if let url = try? fm.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                 appropriateFor: Bundle.main.bundleURL, create: true) {
            return url
        }
        let url = fm.temporaryDirectory.appendingPathComponent("org.koix.cleaner.update-" + UUID().uuidString)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Verifies and unpacks `archive` inside `staging`; returns the new app, checked and ready to swap in.
    static func prepare(archive: URL, in staging: URL, release: UPDRelease) throws -> URL {
        if let expected = release.sha256, try sha256(of: archive) != expected { throw UPDError.checksumMismatch }

        let unpacked = staging.appendingPathComponent("unpacked")
        guard KXShellExcuteHelper.run("/usr/bin/ditto", ["-x", "-k", archive.path, unpacked.path], timeout: 300).status == 0
        else { throw UPDError.unpackFailed }

        let keys: [URLResourceKey] = [.isSymbolicLinkKey, .isDirectoryKey]
        let entries = (try? FileManager.default.contentsOfDirectory(at: unpacked, includingPropertiesForKeys: keys)) ?? []
        let candidate = entries.first { url in
            guard url.pathExtension == "app", let values = try? url.resourceValues(forKeys: Set(keys)) else { return false }
            return values.isDirectory == true && values.isSymbolicLink != true
        }
        guard let app = candidate, let bundle = Bundle(url: app),
              bundle.bundleIdentifier == KXConstants.mainBundleID,
              let version = bundle.infoDictionary?["CFBundleShortVersionString"] as? String,
              UPDVersion.isNewer(version, than: UPDVersion.current) else { throw UPDError.invalidApp }

        // The bundle must be intact as signed. When this build carries a Developer ID team,
        // the update has to come from the same team (ad-hoc builds have none to compare).
        guard KXShellExcuteHelper.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path], timeout: 120).status == 0
        else { throw UPDError.invalidApp }
        if let team = teamIdentifier(Bundle.main.bundleURL), teamIdentifier(app) != team { throw UPDError.invalidApp }
        return app
    }

    /// Starts the detached script that swaps the bundles once every process in `pids` has quit.
    static func scheduleSwap(newApp: URL, staging: URL, waitFor pids: [pid_t], relaunchHelper: Bool) throws {
        // Paths arrive as arguments, never spliced into the script text.
        let script = """
        app="$1"; new="$2"; stage="$3"; helper="$4"; shift 4
        for pid in "$@"; do
          n=0
          while /bin/kill -0 "$pid" 2>/dev/null; do
            n=$((n+1)); [ "$n" -gt 150 ] && exit 1
            /bin/sleep 0.2
          done
        done
        old="$stage/previous.app"
        if /bin/mv "$app" "$old"; then
          /bin/mv "$new" "$app" || /bin/mv "$old" "$app"
        fi
        /usr/bin/open "$app"
        [ "$helper" = 1 ] && /usr/bin/open -g "$app/Contents/Library/LoginItems/KoiX Cleaner Helper.app"
        /bin/rm -rf "$stage"
        """
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", script, "sh", Bundle.main.bundlePath, newApp.path, staging.path, relaunchHelper ? "1" : "0"]
            + pids.map(String.init)
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        try task.run()
    }

    private static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func teamIdentifier(_ url: URL) -> String? {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let dict = info as? [String: Any] else { return nil }
        return dict[kSecCodeInfoTeamIdentifier as String] as? String
    }
}

// MARK: - Updater

@MainActor
final class UPDUpdater {
    enum State: Equatable {
        case idle
        case checking
        case upToDate
        case available(UPDRelease)
        case downloading(UPDRelease, Double)
        case installing(UPDRelease)
        case failed(String)
    }

    static let shared = UPDUpdater()

    private(set) var state: State = .idle {
        didSet { if state != oldValue { onStateChange?(state) } }
    }
    var onStateChange: ((State) -> Void)?

    private var downloadTask: URLSessionDownloadTask?
    private var progressObservation: NSKeyValueObservation?
    private var timer: Timer?

    private var isBusy: Bool {
        switch state {
        case .checking, .downloading, .installing: return true
        default: return false
        }
    }

    // MARK: Checking

    /// Checks shortly after launch and then every few hours; each check is a no-op unless
    /// automatic checks are on and the last one was at least a day ago.
    func startAutomaticChecks() {
        guard timer == nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.checkAutomatically() }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkAutomatically() }
        }
    }

    /// Silent unless a new version, one the user has not skipped, is found.
    private func checkAutomatically() {
        guard KXSharedDefaults.bool(KXPrefKey.updateAutoCheck, default: true), !isBusy else { return }
        if case .available = state { return }
        let now = Int(Date().timeIntervalSince1970), last = KXSharedDefaults.integer(KXPrefKey.updateLastCheck)
        guard now - last >= 86400 || now < last else { return }
        Task {
            guard let release = try? await UPDChecker.latest() else { return }
            KXSharedDefaults.set(Int(Date().timeIntervalSince1970), KXPrefKey.updateLastCheck)
            guard !isBusy, UPDVersion.isNewer(release.version, than: UPDVersion.current),
                  release.version != KXSharedDefaults.string(KXPrefKey.updateSkippedVersion) else { return }
            state = .available(release)
            UPDWindowController.show()
        }
    }

    /// "Check for Updates" in the menu: always shows the window and the outcome.
    func checkNow() {
        UPDWindowController.show()
        guard !isBusy else { return }
        state = .checking
        Task {
            do {
                let release = try await UPDChecker.latest()
                guard state == .checking else { return }
                state = UPDVersion.isNewer(release.version, than: UPDVersion.current) ? .available(release) : .upToDate
            } catch {
                guard state == .checking else { return }
                state = .failed(Self.message(for: error))
            }
        }
    }

    func skip(_ release: UPDRelease) {
        KXSharedDefaults.set(release.version, KXPrefKey.updateSkippedVersion)
        state = .idle
    }

    /// The window closed: forget a finished outcome; a download in progress is cancelled.
    func dismiss() {
        switch state {
        case .downloading: cancelDownload()
        case .checking, .upToDate, .failed: state = .idle
        default: break
        }
    }

    // MARK: Installing

    func install(_ release: UPDRelease) {
        guard !isBusy else { return }
        guard let archiveURL = release.archiveURL, UPDInstaller.canInstallInPlace else {
            NSWorkspace.shared.open(release.pageURL)
            return
        }
        state = .downloading(release, 0)
        Task {
            var staging: URL?
            do {
                let directory = try UPDInstaller.makeStagingDirectory()
                staging = directory
                let archive = directory.appendingPathComponent("update.zip")
                try await download(archiveURL, to: archive)
                state = .installing(release)
                let newApp = try await Task.detached {
                    try UPDInstaller.prepare(archive: archive, in: directory, release: release)
                }.value

                let helpers = NSRunningApplication.runningApplications(withBundleIdentifier: KXConstants.helperBundleID)
                    .map(\.processIdentifier)
                try UPDInstaller.scheduleSwap(newApp: newApp, staging: directory,
                                              waitFor: [ProcessInfo.processInfo.processIdentifier] + helpers,
                                              relaunchHelper: !helpers.isEmpty)
                // The helper runs from inside the bundle being replaced, so it restarts too.
                KXHelperLauncher.quit()
                UserDefaults.standard.synchronize()
                NSApp.terminate(nil)
            } catch {
                if let staging { try? FileManager.default.removeItem(at: staging) }
                state = (error as? UPDError) == .cancelled ? .available(release) : .failed(Self.message(for: error))
            }
        }
    }

    func cancelDownload() {
        downloadTask?.cancel()
    }

    private func download(_ url: URL, to destination: URL) async throws {
        defer {
            progressObservation = nil
            downloadTask = nil
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let task = UPDChecker.session.downloadTask(with: url) { location, response, error in
                if let error {
                    let cancelled = (error as? URLError)?.code == .cancelled
                    continuation.resume(throwing: cancelled ? UPDError.cancelled : error)
                    return
                }
                guard let location, (response as? HTTPURLResponse)?.statusCode == 200 else {
                    continuation.resume(throwing: UPDError.invalidResponse)
                    return
                }
                // The temporary file is gone once this handler returns.
                do {
                    try FileManager.default.moveItem(at: location, to: destination)
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
            progressObservation = task.progress.observe(\.fractionCompleted) { [weak self] progress, _ in
                let fraction = progress.fractionCompleted
                Task { @MainActor in self?.downloadProgressed(fraction) }
            }
            downloadTask = task
            task.resume()
        }
    }

    private func downloadProgressed(_ fraction: Double) {
        guard case .downloading(let release, let shown) = state, fraction > shown else { return }
        state = .downloading(release, min(fraction, 1))
    }

    private static func message(for error: Error) -> String {
        switch error {
        case UPDError.checksumMismatch, UPDError.unpackFailed, UPDError.invalidApp:
            return KXText("下载的更新未通过校验，没有安装。", "The downloaded update failed verification and was not installed.")
        case UPDError.invalidResponse:
            return KXText("暂时无法获取版本信息，请稍后再试。", "Version information is unavailable right now. Try again later.")
        case is URLError:
            return KXText("无法连接到更新服务器，请检查网络后再试。", "Couldn't reach the update server. Check your network and try again.")
        default:
            return KXText("更新没有完成，请稍后再试。", "The update didn't finish. Try again later.")
        }
    }
}
