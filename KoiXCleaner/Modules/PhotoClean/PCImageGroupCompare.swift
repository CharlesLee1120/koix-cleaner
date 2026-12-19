// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import ImageIO

// Port of the similar-photo scan: ImageComparator (path collection),
// CalculatePictureFingerprint (50×50 grey-level fingerprint) and ImageGroupCompare
// (per-minute grouping, pairwise comparison, 0.88 threshold, result cache).

// MARK: - ImageComparator

/// Port of ImageComparator: collects jpg/jpeg/png/gif paths with /usr/bin/find.
final class PCImageComparator {
    private let lock = NSLock()
    private var isCancelCollectPath = false
    private var process: Process?

    func cancelCollectPath() {
        lock.lock()
        isCancelCollectPath = true
        let running = process
        lock.unlock()
        if let running, running.isRunning { running.terminate() }
    }

    private var cancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return isCancelCollectPath
    }

    /// Runs find and returns stdout (no timeout; cancel terminates it).
    private func find(_ root: String) -> String {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/find")
        task.arguments = [root, "-type", "f", "(",
                          "-iname", "*.jpg", "-o",
                          "-iname", "*.jpeg", "-o",
                          "-iname", "*.png", "-o",
                          "-iname", "*.gif", ")"]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        lock.lock()
        if isCancelCollectPath { lock.unlock(); return "" }
        process = task
        lock.unlock()
        do { try task.run() } catch {
            NSLog("PhotoClean: find failed: %@", error.localizedDescription)
            return ""
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        lock.lock(); process = nil; lock.unlock()
        return String(decoding: data, as: UTF8.self)
    }

    /// Port of -collectImagePathsInRootPath:.
    func collectImagePaths(inRootPath rootPaths: [String]) -> [String] {
        let roots = PCFileManagerHelper.removeNestedSubPaths(rootPaths)
        // macOS 10.15+ branch of the original: every file under a library's
        // originals (or Masters) folder in ~/Pictures is collected.
        var result: [String] = []
        var seen = Set<String>()
        for path in roots {
            if cancelled { break }
            var onlyinPath = path
            let isLibrary = path.contains(".photoslibrary")
            if isLibrary { onlyinPath = PCPicturesPath }
            let output = find(onlyinPath)
            for picPath in output.components(separatedBy: "\n") {
                if isLibrary {
                    guard (picPath.contains("photoslibrary/Masters") || picPath.contains("photoslibrary/originals")),
                          picPath.contains(onlyinPath) else { continue }
                } else if !picPath.contains(onlyinPath) {
                    continue
                }
                if seen.insert(picPath).inserted { result.append(picPath) }
            }
        }
        return result
    }
}

// MARK: - CalculatePictureFingerprint

/// Port of CalculatePictureFingerprint. The vector holds 2500 grey-level classes
/// (0…4) followed by the image type (0 camera, 1 Photoshop, 3 unknown).
enum PCPictureFingerprint {
    static let imgSize = 50

    static func getDataArray(_ path: String) -> [Int]? {
        guard let data = FileManager.default.contents(atPath: path),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let type = imageType(source)
        guard let pixels = getPixels(source) else { return nil }
        let cursize = imgSize
        let arrSize = cursize * cursize
        var a = [Int](repeating: 0, count: arrSize + 1)
        var avoidNumA = 0
        var maxGrey = 0
        var minGrey = 0
        for i in 0..<cursize {
            for j in 0..<cursize {
                let grey = toGrey(pixels[i * cursize + j])
                if grey < minGrey {
                    minGrey = grey
                } else if grey > maxGrey {
                    maxGrey = grey
                }
                a[cursize * i + j] = grey
                a[arrSize] += grey
                if grey > 0 { avoidNumA += 1 }
            }
        }
        guard avoidNumA > 1 else { return nil }
        a[arrSize] /= (avoidNumA - 1)
        var result = [Int](repeating: 0, count: arrSize + 1)
        let average = a[arrSize]
        let lowPecent = (average + minGrey) / 2
        let hightPecent = (average + maxGrey) / 2
        for i in 0..<arrSize {
            var compareValue = 0
            if a[i] < lowPecent {
                compareValue = 1
            } else if a[i] < average && a[i] > lowPecent {
                compareValue = 2
            } else if a[i] > average && a[i] < hightPecent {
                compareValue = 3
            } else if a[i] > hightPecent {
                compareValue = 4
            }
            result[i] = compareValue
        }
        result[arrSize] = type
        return result
    }

    /// Port of +compareDataA:andDataB:. Missing vectors compare like nil NSArrays did.
    static func compare(_ dataA: [Int]?, _ dataB: [Int]?) -> Float {
        let count = imgSize * imgSize
        func at(_ v: [Int]?, _ i: Int) -> Int? { v.map { $0[i] } }
        var sum: Float = 0
        var plusNum = 0
        for i in 0..<count where at(dataA, i) == at(dataB, i) {
            if i > 0 && at(dataA, i) == at(dataA, i - 1) {
                plusNum += 1
                sum = Float(Double(sum) + 1000.0 / (1000.0 + Double(plusNum)))
            } else {
                plusNum = 0
                sum = Float(Double(sum) + 1.0)
            }
        }
        var ratio = Float(Double(sum) * 1.0 / Double(count))
        if at(dataA, count) == at(dataB, count), (at(dataA, count) ?? 0) == 0 {
            ratio = Float(Double(ratio) + 0.13)
        }
        return ratio
    }

    /// Port of ToGrey(). The pixel is the RGBA bytes read as a native UInt32, exactly as
    /// the original read its bitmap.
    private static func toGrey(_ rgb: UInt32) -> Int {
        let blue = (rgb & 0x0000_00FF) >> 0
        let green = (rgb & 0x0000_FF00) >> 8
        let red = (rgb & 0x00FF_0000) >> 16
        return Int((red * 38 + green * 75 + blue * 15) >> 7)
    }

    /// Port of +getPixels:: the image drawn into a 50×50 RGBA (premultiplied last, big-endian) bitmap.
    private static func getPixels(_ source: CGImageSource) -> [UInt32]? {
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        var pixels = [UInt32](repeating: 0, count: imgSize * imgSize)
        let ok: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: imgSize, height: imgSize,
                                          bitsPerComponent: 8, bytesPerRow: 4 * imgSize,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: imgSize, height: imgSize))
            return true
        }
        return ok ? pixels : nil
    }

    /// Port of +getImageType:.
    private static func imageType(_ source: CGImageSource) -> Int {
        guard let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let tiff = info[kCGImagePropertyTIFFDictionary] as? [CFString: Any] else { return 3 }
        if tiff[kCGImagePropertyTIFFMake] != nil { return 0 }
        if let software = tiff[kCGImagePropertyTIFFSoftware] as? String, software.contains("Adobe") { return 1 }
        return 3
    }
}

// MARK: - ImageGroupCompare

/// Port of ImageGroupCompare. Callbacks replace the original notifications
/// (SimilatorImageScanProgress / SimilatorImageScanPath / ReloadSimilatorImageTableView)
/// and may be called from any thread.
/// Runs on a background queue; shared state goes through `state`, timers and callbacks on main.
final class PCImageGroupCompare: @unchecked Sendable {
    typealias Result = [[String: Any]]

    var onProgress: ((Float) -> Void)?
    var onScanPath: ((String) -> Void)?
    var onResult: ((Result) -> Void)?

    private var comparator: PCImageComparator?
    private var compareStatus = false
    private let state = NSLock()
    private var _resultData: Result = []
    private var _isCancel = false
    private var _stepOneScanNum = 0
    private var _stepTwoScanNum = 0
    private var _stepTwoTotleNum = 0
    private var stepOneTotleNum = 0
    private var delivered = false

    private var scanCheckTimer: Timer?
    private var scanCheckProgressNum = 0
    private var scanCheckProgressNumCopy = 0
    private var repeatTimes = 0
    private let sqlQueue = DispatchQueue(label: "sql_serial_queue")

    var resultData: Result {
        state.lock(); defer { state.unlock() }
        return _resultData
    }

    private var isCancel: Bool {
        state.lock(); defer { state.unlock() }
        return _isCancel
    }

    private func locked<T>(_ body: () -> T) -> T {
        state.lock(); defer { state.unlock() }
        return body()
    }

    deinit {
        scanCheckTimer?.invalidate()
    }

    /// Port of -photoCompareWithPathArray:. Call from a background queue.
    func photoCompare(withPathArray sourcePathArray: [String]) {
        let comparator = PCImageComparator()
        self.comparator = comparator
        compareStatus = true
        locked { _resultData = [] }
        let sourcePaths = comparator.collectImagePaths(inRootPath: sourcePathArray)
        if sourcePaths.count <= 1 {
            if !isCancel {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    self?.deliver(self?.resultData ?? [])
                }
            }
            return
        }
        startTimer()
        stepOneTotleNum = sourcePaths.count - 1
        let datePicPathDic = groupPhotoByTime(sourcePaths)
        let sortedKeys = datePicPathDic.keys.sorted { $0.compare($1, options: .numeric) == .orderedAscending }

        DispatchQueue.global().async { [weak self] in
            DispatchQueue.concurrentPerform(iterations: sortedKeys.count) { [weak self] index in
                guard let self, !self.isCancel else { return }
                let pathByOrderArray = (datePicPathDic[sortedKeys[index]] ?? [])
                    .sorted { $0.compare($1, options: .numeric) == .orderedAscending }
                if pathByOrderArray.isEmpty { return }

                var isHitDatabase = false
                autoreleasepool {
                    let md5Key = Self.md5(pathByOrderArray)
                    let cached = PCSimilarPhotoDataCenter.shared.getResultDictionaryArray(groupPathKey: md5Key)
                    guard !cached.isEmpty else { return }
                    for json in cached {
                        isHitDatabase = true
                        if json == "0" || json.isEmpty { continue }
                        guard let dict = Self.dictionary(withJsonString: json),
                              let children = dict[PCKey.children] as? [Any], !children.isEmpty else { continue }
                        self.locked { self._resultData.append(dict) }
                    }
                    let value: Float = self.locked {
                        self._stepOneScanNum += pathByOrderArray.count
                        self._stepTwoScanNum += pathByOrderArray.count
                        return self.progressValue()
                    }
                    self.onProgress?(value)
                }
                if isHitDatabase { return }
                // Compare the pictures of this minute.
                self.getPictureData(pathByOrderArray)
            }
        }
    }

    /// Must be called with `state` locked.
    private func progressValue() -> Float {
        let total = Double(stepOneTotleNum)
        return Float(Double(_stepTwoScanNum + 1) * 0.4 / total + Double(_stepOneScanNum + 1) * 0.6 / total)
    }

    /// Port of -groupPhotoByTimeWithPaths: (files grouped by creation minute).
    private func groupPhotoByTime(_ sourcePaths: [String]) -> [String: [String]] {
        var dic: [String: [String]] = [:]
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "zh_CN")
        fmt.dateFormat = "yyyy-MM-dd HH:mm"
        let fm = FileManager.default
        for path in sourcePaths {
            if isCancel { break }
            autoreleasepool {
                guard let attr = try? fm.attributesOfItem(atPath: path) else { return }
                let createDate = (attr[.creationDate] as? Date) ?? Date(timeIntervalSince1970: 0)
                let dateString = fmt.string(from: createDate)
                var list = dic[dateString] ?? []
                if !list.contains(path) {
                    list.append(path)
                    dic[dateString] = list
                }
            }
        }
        return dic
    }

    private func scanCheck() {
        let current = locked { _stepOneScanNum + _stepTwoScanNum }
        if scanCheckProgressNum == current {
            if Double(stepOneTotleNum) < Double(scanCheckProgressNum) * 0.6 || repeatTimes == 100 {
                stopTimer()
                if isCancel { return }
                showResultView()
            } else if scanCheckProgressNumCopy == scanCheckProgressNum {
                repeatTimes += 1
            } else {
                scanCheckProgressNumCopy = scanCheckProgressNum
                repeatTimes = 0
            }
        }
        scanCheckProgressNum = current
    }

    /// Port of -cancelScan.
    func cancelScan() {
        locked {
            _isCancel = true
            _resultData.removeAll()
        }
        comparator?.cancelCollectPath()
        KXMain { [weak self] in
            self?.scanCheckTimer?.invalidate()
            self?.scanCheckTimer = nil
        }
    }

    /// Port of -getPictureData:.
    private func getPictureData(_ sourcePaths: [String]) {
        var vectorTemp: [String: [Int]] = [:]
        for (index, path) in sourcePaths.enumerated() {
            if isCancel { return }
            if !compareStatus { break }
            autoreleasepool {
                if let vector = PCPictureFingerprint.getDataArray(path), !vector.isEmpty {
                    vectorTemp[path] = vector
                }
                locked { _stepOneScanNum += 1 }
                if index == sourcePaths.count - 1 {
                    stepForSimilar(sourcePaths, vectorTemp: vectorTemp)
                    vectorTemp.removeAll()
                }
                onProgress?(locked { progressValue() })
                onScanPath?(path)
            }
        }
    }

    private func setSectionHeader(_ dict: inout [String: Any]) {
        guard let path = dict[PCKey.sourcePath] as? String,
              let attr = try? FileManager.default.attributesOfItem(atPath: path) else { return }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "zh_CN")
        fmt.dateFormat = PCL("ImageGroupCompare_setSectionHeader_1553065843_1")
        let createDate = (attr[.creationDate] as? Date) ?? Date(timeIntervalSince1970: 0)
        dict[PCKey.sectionHeader] = fmt.string(from: createDate)
    }

    /// Port of -setPreferPhoto: the photo with the latest creation date is kept.
    private func setPreferPhoto(_ dict: inout [String: Any]) {
        var paths: [String] = []
        if let source = dict[PCKey.sourcePath] as? String { paths.append(source) }
        for child in (dict[PCKey.children] as? [[String: String]]) ?? [] {
            if let target = child[PCKey.targetPath] { paths.append(target) }
        }
        var latestDate: Date?
        var preferPath: String?
        for path in paths {
            guard let attr = try? FileManager.default.attributesOfItem(atPath: path) else { continue }
            let createDate = (attr[.creationDate] as? Date) ?? Date(timeIntervalSince1970: 0)
            if latestDate == nil || createDate > latestDate! {
                latestDate = createDate
                preferPath = path
            }
        }
        if let preferPath { dict[PCKey.preferPath] = preferPath }
    }

    private func startTimer() {
        KXMain { [weak self] in
            guard let self, self.scanCheckTimer == nil else { return }
            let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.scanCheck() }
            RunLoop.current.add(timer, forMode: .common)
            self.scanCheckTimer = timer
            timer.fire()
        }
    }

    private func stopTimer() {
        KXMain { [weak self] in
            self?.scanCheckTimer?.invalidate()
            self?.scanCheckTimer = nil
        }
    }

    /// Port of -stepForSimilar:vectorTemp: (pairwise comparison inside one minute group).
    private func stepForSimilar(_ sourcePaths: [String], vectorTemp: [String: [Int]]) {
        startTimer()
        var alreadyInResultPaths = Set<String>()
        let targetPaths = sourcePaths
        locked { _stepTwoTotleNum += sourcePaths.count }
        var similarNum = 0
        let md5Key = Self.md5(sourcePaths)
        for sourcePath in sourcePaths {
            onScanPath?(sourcePath)
            if isCancel { break }
            let value: Float = locked {
                _stepTwoScanNum += 1
                return progressValue()
            }
            onProgress?(value)
            if alreadyInResultPaths.contains(sourcePath) { continue }

            let isExist: Bool = locked {
                _resultData.contains { dict in
                    ((dict[PCKey.children] as? [[String: String]]) ?? []).contains { $0[PCKey.targetPath] == sourcePath }
                }
            }
            if isExist { continue }

            var children: [[String: String]] = []
            for targetPath in targetPaths {
                if isCancel { break }
                if alreadyInResultPaths.contains(targetPath) { continue }
                if targetPath == sourcePath || sourcePath.isEmpty || targetPath.isEmpty { continue }
                let similarity = PCPictureFingerprint.compare(vectorTemp[sourcePath], vectorTemp[targetPath])
                // Only above 0.88 counts as similar.
                if Double(similarity) > 0.88 {
                    alreadyInResultPaths.insert(targetPath)
                    children.append([PCKey.targetPath: targetPath,
                                     PCKey.similarity: String(format: "%.02f%%", Double(similarity) * 100)])
                }
            }
            if !children.isEmpty {
                similarNum += 1
                alreadyInResultPaths.insert(sourcePath)
                var dict: [String: Any] = [PCKey.sourcePath: sourcePath, PCKey.children: children]
                setSectionHeader(&dict)
                setPreferPhoto(&dict)
                if isCancel { break }
                locked { _resultData.append(dict) }
                if let json = Self.convertToJsonData(dict) {
                    let sourceKey = Self.md5([sourcePath])
                    sqlQueue.async {
                        PCSimilarPhotoDataCenter.shared.addNewResult(sourcePathKey: sourceKey, groupPathKey: md5Key, dictionary: json)
                    }
                }
            }
            let done = locked { _stepTwoScanNum >= _stepTwoTotleNum - 1 && _stepOneScanNum >= stepOneTotleNum - 1 }
            if done {
                stopTimer()
                showResultView()
            }
        }
        if similarNum == 0 {
            let emptyKey = Self.md5([""])
            sqlQueue.async {
                PCSimilarPhotoDataCenter.shared.addNewResult(sourcePathKey: emptyKey, groupPathKey: md5Key, dictionary: "0")
            }
        }
    }

    /// Port of -showResultView: hand the result to the scan page once, then stop.
    private func showResultView() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self else { return }
            self.deliver(self.resultData)
            self.cancelScan()
        }
    }

    private func deliver(_ result: Result) {
        let first: Bool = locked {
            if delivered { return false }
            delivered = true
            return true
        }
        if first { onResult?(result) }
    }

    // MARK: helpers

    /// Port of -getMD5WithPathArray:.
    static func md5(_ array: [String]) -> String {
        array.joined().md5String
    }

    /// Port of -convertToJsonData: (pretty printed, newlines removed).
    static func convertToJsonData(_ dict: [String: Any]) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: dict, options: .prettyPrinted),
              let json = String(data: data, encoding: .utf8) else { return nil }
        return json.replacingOccurrences(of: "\n", with: "")
    }

    static func dictionary(withJsonString json: String) -> [String: Any]? {
        guard let data = json.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data, options: .mutableContainers)) as? [String: Any]
    }
}
