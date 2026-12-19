// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import Photos

// Port of KXAuthorizationManager (photo / automation parts), KXSystemPhotoCleanerHelper
// and KXAppleScriptStringEscape.h. Photos library items can't be deleted directly, so,
// like the original, the selected ones are gathered into the "KoiX Cleaner" album for
// the user to delete in Photos. PhotoKit is used when the user granted Photos access,
// the original AppleScript otherwise.

/// Port of PhotoAccessState.
enum PCPhotoAccessState {
    case notExist, accessed, denied
}

enum PCPhotoLibrary {
    /// Destination for selected photos.
    static let albumName = KXConstants.appName

    // MARK: authorization

    /// Port of +checkAuthorizationForAccessAlbum: the library must exist and its files
    /// be readable.
    static func checkAuthorizationForAccessAlbum() -> PCPhotoAccessState {
        guard let path = PCFileManagerHelper.systemPhotoLibraryPath else { return .notExist }
        if FileManager.default.enumerator(atPath: path)?.nextObject() != nil { return .accessed }
        return .denied
    }

    static var photoKitStatus: PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    static var photoKitAuthorized: Bool { photoKitStatus == .authorized }

    /// Shows the system Photos permission prompt when the user hasn't decided yet.
    /// The completion runs on the main queue.
    static func requestPhotoKitAccessIfNeeded(_ completion: @escaping @MainActor @Sendable (PHAuthorizationStatus) -> Void) {
        let status = photoKitStatus
        guard status == .notDetermined else {
            KXMain { completion(status) }
            return
        }
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { newStatus in
            KXMain { completion(newStatus) }
        }
    }

    /// Port of +checkAuthorizationForCreateAlbum: PhotoKit access, or Automation access to
    /// Photos proven by creating and deleting a throw-away album.
    static func checkAuthorizationForCreateAlbum() -> Bool {
        if photoKitAuthorized { return true }
        let name = UUID().uuidString
        let create = "tell application \"Photos\" \nmake new album named \"\(name)\" \nreturn \"succeed\" \nend tell"
        let delete = "tell application \"Photos\" \ndelete album named \"\(name)\" \nreturn \"succeed\" \nend tell"
        var error: NSDictionary?
        let result = NSAppleScript(source: create)?.executeAndReturnError(&error)
        if error != nil || result == nil {
            NSLog("PhotoClean: checkAuthorizationForCreateAlbum create error = %@", error ?? [:])
            return false
        }
        var deleteError: NSDictionary?
        NSAppleScript(source: delete)?.executeAndReturnError(&deleteError)
        return true
    }

    static func openPrivacyPhotoPreference() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos") {
            NSWorkspace.shared.open(url)
        }
    }

    static func openPrivacyAutomationPreference() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Opens Photos (port of -openPhotoAppAction).
    static func openPhotosApp() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Photos") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    // MARK: album

    /// "B4F3A06E-….jpeg" → "B4F3A06E-…" (the original split the name on ".").
    static func assetUUID(fromFileName name: String) -> String {
        name.components(separatedBy: ".").first ?? name
    }

    /// Port of -addPhotoToAlbumWith:: runs in the background and reports whether the
    /// album could be created (false means no permission) on the main queue.
    static func addPhotoToAlbum(with fileNames: [String], completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        DispatchQueue.global().async {
            var authorized = false
            if photoKitAuthorized, addWithPhotoKit(fileNames) {
                authorized = true
            } else {
                authorized = addWithAppleScript(fileNames)
            }
            KXMain { completion(authorized) }
        }
    }

    private static func addWithPhotoKit(_ fileNames: [String]) -> Bool {
        let wanted = Set(fileNames.map { assetUUID(fromFileName: $0) })
        let options = PHFetchOptions()
        options.includeHiddenAssets = true
        var assets: [PHAsset] = []
        PHAsset.fetchAssets(with: options).enumerateObjects { asset, _, _ in
            let id = asset.localIdentifier.components(separatedBy: "/").first ?? asset.localIdentifier
            if wanted.contains(id) { assets.append(asset) }
        }
        let albumOptions = PHFetchOptions()
        albumOptions.predicate = NSPredicate(format: "title = %@", albumName)
        let existing = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: albumOptions).firstObject
        do {
            try PHPhotoLibrary.shared().performChangesAndWait {
                let request: PHAssetCollectionChangeRequest?
                if let existing {
                    request = PHAssetCollectionChangeRequest(for: existing)
                } else {
                    request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: albumName)
                }
                if !assets.isEmpty { request?.addAssets(assets as NSArray) }
            }
            return true
        } catch {
            NSLog("PhotoClean: PhotoKit album failed: %@", error.localizedDescription)
            return false
        }
    }

    /// Port of -addAlbumsWith:: AppleScript arguments over ~180000 characters overflow the
    /// stack, so the names are sent 5000 at a time; a failure stops the rest.
    private static func addWithAppleScript(_ fileNames: [String]) -> Bool {
        if fileNames.count < 5000 { return addAlbums(subArray: fileNames) }
        var start = 0
        while start < fileNames.count {
            let end = min(start + 5000, fileNames.count)
            if !addAlbums(subArray: Array(fileNames[start..<end])) { return false }
            start = end
        }
        return true
    }

    /// Port of KXEscapeAppleScriptString: backslash then quote; names with a newline
    /// can't be escaped safely and are skipped.
    static func escapeAppleScriptString(_ string: String) -> String? {
        if string.rangeOfCharacter(from: .newlines) != nil { return nil }
        return string.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    /// Port of -addAlbumsWithSubArray:isLastArray: (macOS 10.15+ script, matching the
    /// file name against the media item id).
    private static func addAlbums(subArray: [String]) -> Bool {
        let escaped = subArray.compactMap { name -> String? in
            let value = escapeAppleScriptString(name)
            if value == nil { NSLog("PhotoClean: skip file with unsafe name for AppleScript: %@", name) }
            return value
        }
        guard !escaped.isEmpty else { return true }
        let list = "\"" + escaped.joined(separator: "\",\"") + "\""
        let source = String(format: appScriptForCreateAlbum1015, list)
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error {
            NSLog("PhotoClean: addAlbumsWith error = %@", error)
            return false
        }
        return true
    }

    private static let appScriptForCreateAlbum1015 = """
    tell application "Photos"
    set finalAlbum to my makeAlbum("\(albumName)")
    set mediaItems to every media item
    set listImages to {%@}
    set imageNames to my getFileNamesAndRemoveExtensions(listImages)
    repeat with _mediaItem in mediaItems
    set _item_id to ( id of _mediaItem)
    set _item_id_splits to my theSplit(_item_id, "/")
    set len to length of _item_id_splits
    if (len > 0) then
    set _id to item 1 of _item_id_splits
    if imageNames contains _id then
    add {_mediaItem} to finalAlbum
    end if
    end if
    end repeat
    end tell

    on makeAlbum(albName)
    tell application "Photos"
    repeat with _album in every album
    set _name to name of _album
    if (_name = albName) then
    return _album
    end if
    end repeat
    return make new album named albName
    end tell
    end makeAlbum

    on getFileNamesAndRemoveExtensions(fileNames)
    set _names to {}
    repeat with fileName in fileNames
    set name_splits to my theSplit(fileName, ".")
    set len to length of name_splits
    if (len > 0) then
    set end of _names to (item 1 of name_splits)
    end if
    end repeat
    return _names
    end getFileNamesAndRemoveExtensions

    on theSplit(theString, theDelimiter)
    set oldDelimiters to AppleScript's text item delimiters
    set AppleScript's text item delimiters to theDelimiter
    set theArray to every text item of theString
    set AppleScript's text item delimiters to oldDelimiters
    return theArray
    end theSplit
    """
}
