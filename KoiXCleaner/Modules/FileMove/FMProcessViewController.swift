// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

// Ports of KXFileMoveProcessViewController, KXFileMoveProcessCell(+RowView),
// KXFileMoveProcessCellViewItem and KXFileMoveAlertViewController.

/// KXFileMoveProcessCellStatus
enum FMProcessCellStatus: UInt {
    case pending = 0 // waiting
    case moving = 1  // exporting
    case done = 2    // finished
    case error = 3   // partly failed
}

/// Port of KXFileMoveProcessCellViewItem. The cell observes it (KVO in the original).
final class FMProcessCellViewItem {
    let type: FMAppCategoryItemType
    let imageName: String
    let title: String
    let attributedDetail: NSAttributedString
    private let totalFileSize: Int64

    /// Called with the changed property name.
    var onChange: ((String) -> Void)?

    var status: FMProcessCellStatus = .pending { didSet { onChange?("status") } }
    var movingFileImage: NSImage? { didSet { onChange?("movingFileImage") } }
    var movingFileName: String? { didSet { onChange?("movingFileName") } }
    var movingFileSizeText: String? { didSet { onChange?("movingFileSizeText") } }
    var moveFailedFileSize: Int64 = 0

    static func viewItem(with appCategoryItem: FMAppCategoryItem) -> FMProcessCellViewItem {
        var totalFileSize: Int64 = 0
        for fileCategoryItem in appCategoryItem.subItems {
            for resultItem in fileCategoryItem.subItems where resultItem.selecteState == .on {
                totalFileSize += resultItem.fileSize
            }
        }
        return FMProcessCellViewItem(type: appCategoryItem.type, totalFileSize: totalFileSize)
    }

    init(type: FMAppCategoryItemType, totalFileSize: Int64) {
        self.type = type
        self.totalFileSize = totalFileSize
        switch type {
        case .weChat:
            imageName = "wx_big_icon"
            title = FML("WeChat")
        case .qq:
            imageName = "qq_big_icon"
            title = "QQ"
        case .weCom:
            imageName = "wecom_big_icon"
            title = FML("WeCom")
        }
        let text = NSMutableAttributedString()
        text.fmAppend(FML("Total "), FMColorGray, 14)
        text.fmAppend(FMFileMoveManager.shareInstance.sizeNumChangeToStr(totalFileSize), FMColorYellow, 16)
        attributedDetail = text
    }
}

/// Port of KXFileMoveProcessRowView.
final class FMProcessRowView: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        FMBackgroundColor().setFill()
        dirtyRect.fill()
    }

    override func drawBackground(in dirtyRect: NSRect) {
        FMBackgroundColor().setFill()
        dirtyRect.fill()
    }
}

/// Port of KXFileMoveProcessCell: one app card with its progress.
final class FMProcessCell: NSTableCellView {
    static let cellID = NSUserInterfaceItemIdentifier("KXFileMoveProcessCell")
    private static let inset: CGFloat = 8
    static var cellHeight: CGFloat { 72 + inset * 2 }

    private let bgView = NSView()
    private let appImageView = NSImageView()
    private let appNameLabel = NSTextField(labelWithString: "企业微信")
    private let totalSizeLabel = NSTextField(labelWithString: "")
    private let fileImageView = NSImageView()
    private let fileNameLabel = NSTextField(labelWithString: "企业微信")
    private let fileSizeLabel = NSTextField(labelWithString: "10MB")
    private let statusLabel = NSTextField(labelWithString: "")

    var viewItem: FMProcessCellViewItem? {
        didSet {
            if oldValue === viewItem { return }
            oldValue?.onChange = nil
            viewItem?.onChange = { [weak self] key in
                KXMain { self?.refreshValue(forKeyPath: key) }
            }
            refreshAllValues()
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupViews()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func setupViews() {
        let inset = Self.inset
        wantsLayer = true
        bgView.wantsLayer = true
        bgView.layer?.backgroundColor = cellBGColor().cgColor
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(hex: 0x000000, alpha: 0.05)
        shadow.shadowOffset = NSSize(width: 0, height: 1)
        shadow.shadowBlurRadius = 24
        bgView.shadow = shadow

        // left
        appImageView.image = NSImage(named: "wecom_big_icon")
        appNameLabel.font = NSFont(name: "PingFangSC-Semibold", size: 16) ?? .systemFont(ofSize: 16, weight: .semibold)
        appNameLabel.textColor = appNameLabelColor()
        KXAppThemeHelper.setTitleColorForTextField(appNameLabel)
        appNameLabel.cell?.usesSingleLineMode = true
        appNameLabel.lineBreakMode = .byTruncatingTail
        totalSizeLabel.font = .systemFont(ofSize: 14)

        // right
        fileNameLabel.font = .systemFont(ofSize: 12)
        fileNameLabel.cell?.usesSingleLineMode = true
        fileNameLabel.lineBreakMode = .byTruncatingMiddle
        fileNameLabel.alignment = .right
        fileSizeLabel.font = .systemFont(ofSize: 12)
        fileSizeLabel.textColor = FMColorGray

        // status
        statusLabel.font = .systemFont(ofSize: 12)
        KXAppThemeHelper.setTitleColorForTextField(statusLabel)

        for subview in [bgView, appImageView, appNameLabel, totalSizeLabel, fileNameLabel, fileImageView, fileSizeLabel, statusLabel] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            addSubview(subview)
        }
        NSLayoutConstraint.activate([
            bgView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 50),
            bgView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -50),
            bgView.topAnchor.constraint(equalTo: topAnchor, constant: inset),
            bgView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -inset),

            appImageView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16 + 50),
            appImageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            appImageView.widthAnchor.constraint(equalToConstant: 48),
            appImageView.heightAnchor.constraint(equalToConstant: 48),

            appNameLabel.topAnchor.constraint(equalTo: topAnchor, constant: 17 + inset),
            appNameLabel.leadingAnchor.constraint(equalTo: appImageView.trailingAnchor, constant: 8),

            totalSizeLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -(17 + inset)),
            totalSizeLabel.leadingAnchor.constraint(equalTo: appNameLabel.leadingAnchor),

            fileNameLabel.topAnchor.constraint(equalTo: topAnchor, constant: 20 + inset),
            fileNameLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -(16 + 50)),
            fileNameLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 260),
            fileNameLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 56),

            fileImageView.trailingAnchor.constraint(equalTo: fileNameLabel.leadingAnchor, constant: -8),
            fileImageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            fileImageView.widthAnchor.constraint(equalToConstant: 32),
            fileImageView.heightAnchor.constraint(equalToConstant: 32),

            fileSizeLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -(20 + inset)),
            fileSizeLabel.trailingAnchor.constraint(equalTo: fileNameLabel.trailingAnchor),

            statusLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            statusLabel.trailingAnchor.constraint(equalTo: fileSizeLabel.trailingAnchor),
        ])
        updateWithStatus(.pending)
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        bgView.layer?.backgroundColor = cellBGColor().cgColor
        appNameLabel.textColor = appNameLabelColor()
    }

    private func cellBGColor() -> NSColor {
        KXAppThemeHelper.isDarkMode() ? NSColor(hex: 0x2D2D40) : .white
    }

    private func appNameLabelColor() -> NSColor {
        KXAppThemeHelper.isDarkMode() ? .white : NSColor(hex: 0x28283C)
    }

    private static let observedKeyPaths = ["title", "attributedDetail", "imageName", "status", "movingFileImage",
                                           "movingFileName", "movingFileSizeText"]

    private func updateValue(forKeyPath keyPath: String) {
        guard let item = viewItem else { return }
        switch keyPath {
        case "title": appNameLabel.stringValue = item.title
        case "attributedDetail": totalSizeLabel.attributedStringValue = item.attributedDetail
        case "imageName": appImageView.image = NSImage(named: item.imageName)
        case "status": updateWithStatus(item.status)
        case "movingFileImage": fileImageView.image = item.movingFileImage
        case "movingFileName": fileNameLabel.stringValue = item.movingFileName ?? ""
        case "movingFileSizeText": fileSizeLabel.stringValue = item.movingFileSizeText ?? ""
        default: break
        }
    }

    private func refreshValue(forKeyPath keyPath: String) {
        updateValue(forKeyPath: keyPath)
        needsLayout = true
    }

    private func refreshAllValues() {
        Self.observedKeyPaths.forEach { updateValue(forKeyPath: $0) }
        needsLayout = true
    }

    private func updateWithStatus(_ status: FMProcessCellStatus) {
        let text = NSMutableAttributedString()
        let font = NSFont.systemFont(ofSize: 12)
        let iconSize = CGSize(width: 16, height: 16)
        switch viewItem?.status ?? .pending {
        case .pending:
            text.fmAppendIcon(NSImage(named: "file_move_pending_icon"), iconSize, FML(" Pending"), font, FMColorGray)
            hideStatus(false)
        case .moving:
            hideStatus(true)
        case .done:
            text.fmAppendIcon(NSImage(named: "file_move_done_icon"), iconSize, FML(" Done"), font, FMColorGray)
            hideStatus(false)
        case .error:
            let size = FMFileMoveManager.shareInstance.sizeNumChangeToStr(viewItem?.moveFailedFileSize ?? 0)
            text.fmAppendIcon(NSImage(named: "file_move_error_icon"), iconSize,
                              String(format: FML(" %@ were not transferred"), size), font, FMColorGray)
            hideStatus(false)
        }
        statusLabel.attributedStringValue = text
    }

    private func hideStatus(_ toHide: Bool) {
        statusLabel.isHidden = toHide
        fileImageView.isHidden = !toHide
        fileNameLabel.isHidden = !toHide
        fileSizeLabel.isHidden = !toHide
    }
}

/// Port of KXFileMoveProcessViewController: progress while moving.
final class FMProcessViewController: KXBaseViewController, NSTableViewDelegate, NSTableViewDataSource,
    FMFileMoveManagerDelegate {

    private let titleLabel = NSTextField(labelWithString: FML("Transferring"))
    private let detailLabel = NSTextField(labelWithString: "")
    private let progressView = KXProgressView(frame: NSRect(x: 0, y: 0, width: 430, height: 5))
    private let descLabel = NSTextField(labelWithString: FML("Files can not put back to original folder after transfered."))
    private let scrollView = NSScrollView()
    private let tableView = NSTableView()
    private var scrollHeight: NSLayoutConstraint?

    private var selectedAppArray: [FMAppCategoryItem] = []
    // Set up on the main thread before moving starts, then updated from the manager queue
    // (the cells refresh through KXMain), as in the original.
    nonisolated(unsafe) private var wechatViewItem: FMProcessCellViewItem?
    nonisolated(unsafe) private var qqViewItem: FMProcessCellViewItem?
    nonisolated(unsafe) private var wecomViewItem: FMProcessCellViewItem?

    /// Milliseconds; throttles updates.
    nonisolated(unsafe) private var lastUpdateCellTime: Int64 = 0
    private var displayMovedFileSize: Int64 = 0

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 618))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupViews()
        KXToolUI.title(KXLocalized("文件搬家", "File Transfer"), in: view)
        KXToolUI.banner(in: view, top: 40, height: 119, starX: 815)
        KXToolUI.panel(scrollView)
    }

    func startMoveFile() {
        DispatchQueue.global().async {
            self.setupData()
            DispatchQueue.main.async {
                self.updateHeaderView(movedFileSize: 0, totalFileSize: FMFileMoveManager.shareInstance.selectedFileSize)
                self.updateScrollViewConstraints()
                self.tableView.reloadData()
                FMFileMoveManager.shareInstance.delegate = self
                FMFileMoveManager.shareInstance.startMoveFile()
            }
        }
    }

    // MARK: - Views

    private func setupViews() {
        setupHeaderView()
        setupTableView()
    }

    private func setupHeaderView() {
        titleLabel.font = .systemFont(ofSize: 32)
        KXAppThemeHelper.setTitleColorForTextField(titleLabel)
        detailLabel.font = .systemFont(ofSize: 14)
        progressView.borderColor = .clear
        progressView.minValue = 0
        progressView.maxValue = 1
        progressView.value = 0
        progressView.wantsLayer = true

        let lineView = NSView()
        lineView.wantsLayer = true
        lineView.layer?.backgroundColor = NSColor(hex: 0x9A9A9A, alpha: 0.2).cgColor

        descLabel.font = .systemFont(ofSize: 14)
        descLabel.textColor = FMColorGray

        for subview in [titleLabel, detailLabel, progressView, lineView, descLabel] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 50),
            titleLabel.topAnchor.constraint(equalTo: view.topAnchor, constant: 59.5),

            detailLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            detailLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8),
            detailLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -50),

            progressView.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            progressView.topAnchor.constraint(equalTo: detailLabel.bottomAnchor, constant: 16),
            progressView.widthAnchor.constraint(equalToConstant: 430),
            progressView.heightAnchor.constraint(equalToConstant: 5),

            lineView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 50),
            lineView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -50),
            lineView.topAnchor.constraint(equalTo: view.topAnchor, constant: 167),
            lineView.heightAnchor.constraint(equalToConstant: 1),

            descLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            descLabel.topAnchor.constraint(equalTo: lineView.bottomAnchor, constant: 24),
        ])
    }

    private func setupTableView() {
        tableView.delegate = self
        tableView.dataSource = self
        tableView.autoresizesSubviews = true
        tableView.backgroundColor = FMBackgroundColor()
        tableView.headerView = nil
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.style = .plain
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        let column = NSTableColumn(identifier: FMProcessCell.cellID)
        tableView.addTableColumn(column)
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle

        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.autoresizesSubviews = true
        scrollView.documentView = tableView
        scrollView.wantsLayer = true
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(hex: 0x000000, alpha: 0.03)
        shadow.shadowOffset = NSSize(width: 0, height: 1)
        shadow.shadowBlurRadius = 24
        scrollView.shadow = shadow

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)
        let height = scrollView.heightAnchor.constraint(equalToConstant: 0)
        scrollHeight = height
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: descLabel.bottomAnchor, constant: 16),
            height,
        ])
        updateScrollViewConstraints()
        tableView.reloadData()
    }

    // MARK: - Data

    /// Runs on a background queue (see startMoveFile).
    nonisolated private func setupData() {
        var array: [FMAppCategoryItem] = []
        for appItem in FMFileMoveManager.shareInstance.appArr where appItem.selecteState != .off {
            array.append(appItem)
            let viewItem = FMProcessCellViewItem.viewItem(with: appItem)
            switch appItem.type {
            case .weChat: wechatViewItem = viewItem
            case .weCom: wecomViewItem = viewItem
            case .qq: qqViewItem = viewItem
            }
        }
        DispatchQueue.main.sync {
            self.selectedAppArray = array
        }
        lastUpdateCellTime = 0
    }

    // MARK: - Update

    private func updateScrollViewConstraints() {
        scrollHeight?.constant = FMProcessCell.cellHeight * CGFloat(selectedAppArray.count)
    }

    private func updateHeaderView(movedFileSize: Int64, totalFileSize: Int64) {
        displayMovedFileSize = min(max(movedFileSize, displayMovedFileSize), totalFileSize)
        let manager = FMFileMoveManager.shareInstance
        let text = NSMutableAttributedString()
        text.fmAppend(FML("Transferred "), FMColorGray, 14)
        text.fmAppend(manager.sizeNumChangeToStr(displayMovedFileSize), FMColorYellow, 16)
        text.fmAppend(FML(" , total "), FMColorGray, 14)
        text.fmAppend(manager.sizeNumChangeToStr(totalFileSize), FMColorYellow, 16)
        detailLabel.attributedStringValue = text
        let progress = totalFileSize > 0 ? min(Double(displayMovedFileSize) / Double(totalFileSize), 1) : 1
        progressView.value = Float(progress)
    }

    // MARK: - NSTableView

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { FMProcessCell.cellHeight }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        if let cell = tableView.makeView(withIdentifier: FMProcessCell.cellID, owner: self) as? FMProcessCell {
            return cell
        }
        let cell = FMProcessCell(frame: .zero)
        cell.identifier = FMProcessCell.cellID
        if row < selectedAppArray.count {
            cell.viewItem = viewItem(with: selectedAppArray[row].type)
        }
        return cell
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { FMProcessRowView() }

    func selectionShouldChange(in tableView: NSTableView) -> Bool { false }

    func numberOfRows(in tableView: NSTableView) -> Int { selectedAppArray.count }

    // MARK: - FMFileMoveManagerDelegate (manager queue)

    nonisolated func fileMoveManager(_ manager: FMFileMoveManager, startMovingAppCategoryType type: FMAppCategoryItemType) {
        viewItem(with: type)?.status = .moving
    }

    nonisolated func fileMoveManager(_ manager: FMFileMoveManager, didFinishMovingAppCategoryType type: FMAppCategoryItemType,
                         appMoveFailedFileSize: Int64) {
        guard let viewItem = viewItem(with: type) else { return }
        if appMoveFailedFileSize == 0 {
            viewItem.status = .done
        } else {
            viewItem.moveFailedFileSize = appMoveFailedFileSize
            viewItem.status = .error
        }
    }

    nonisolated func fileMoveManager(_ manager: FMFileMoveManager, updateMovedFileSize movedFileSize: Int64, totalFileSize: Int64) {
        let currentTime = Int64(Date().timeIntervalSince1970 * 1000)
        if abs(lastUpdateCellTime - currentTime) < 20 { return }
        DispatchQueue.main.async {
            self.updateHeaderView(movedFileSize: movedFileSize, totalFileSize: totalFileSize)
        }
    }

    nonisolated func fileMoveManager(_ manager: FMFileMoveManager, movingFileName fileName: String, filePath: String,
                         fileSize: Int64, appCategoryType type: FMAppCategoryItemType) {
        let currentTime = Int64(Date().timeIntervalSince1970 * 1000)
        if abs(lastUpdateCellTime - currentTime) < 20 { return }
        lastUpdateCellTime = currentTime
        guard let viewItem = viewItem(with: type) else { return }
        viewItem.movingFileName = fileName
        viewItem.movingFileSizeText = manager.sizeNumChangeToStr(fileSize)
        viewItem.movingFileImage = NSWorkspace.shared.icon(forFile: filePath)
    }

    nonisolated func fileMoveManager(_ manager: FMFileMoveManager, didFinishMovingSuccessfully isSucceed: Bool) {
        let selectedFileSize = manager.selectedFileSize
        DispatchQueue.main.async {
            self.updateHeaderView(movedFileSize: selectedFileSize, totalFileSize: selectedFileSize)
            (self.view.window?.windowController as? FMWindowController)?.showResultView(successStatus: isSucceed)
        }
    }

    // MARK: - Public

    func showCloseWindowAlert() {
        let alert = FMAlertViewController(image: NSImage(named: "file_move_warning_icon"),
                                          title: FML("Stop the Transfering?"),
                                          continueButtonTitle: FML("Continue"),
                                          stopButtonTitle: FML("Abort"),
                                          continueHandler: {
                                              // keep exporting
                                          },
                                          stopHandler: { [weak self] in
                                              FMFileMoveManager.shareInstance.stopMoveFile()
                                              self?.view.window?.windowController?.close()
                                          })
        presentAsModalWindowInCenter(alert, windowSize: FMAlertViewController.windowSize)
    }

    // MARK: - Private

    nonisolated private func viewItem(with type: FMAppCategoryItemType) -> FMProcessCellViewItem? {
        switch type {
        case .qq: return qqViewItem
        case .weChat: return wechatViewItem
        case .weCom: return wecomViewItem
        }
    }

    private func presentAsModalWindowInCenter(_ viewController: NSViewController, windowSize: CGSize) {
        presentAsModalWindow(viewController)
        if let window = viewController.view.window, let parent = view.window {
            window.setFrame(NSRect(x: parent.frame.midX - windowSize.width / 2, y: parent.frame.midY - windowSize.height / 2,
                                   width: windowSize.width, height: windowSize.height), display: true)
        }
    }
}

/// Port of KXFileMoveAlertViewController: "Stop the transfer?" dialog (412×140).
final class FMAlertViewController: NSViewController {
    static let windowSize = CGSize(width: 412, height: 140)

    private let alertImage: NSImage?
    private let alertTitle: String
    private let continueButtonTitle: String
    private let stopButtonTitle: String
    private let continueHandler: (() -> Void)?
    private let stopHandler: (() -> Void)?

    init(image: NSImage?, title: String, continueButtonTitle: String, stopButtonTitle: String,
         continueHandler: (() -> Void)?, stopHandler: (() -> Void)?) {
        alertImage = image
        alertTitle = title
        self.continueButtonTitle = continueButtonTitle
        self.stopButtonTitle = stopButtonTitle
        self.continueHandler = continueHandler
        self.stopHandler = stopHandler
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func loadView() {
        view = NSView(frame: NSRect(origin: .zero, size: Self.windowSize))
        view.wantsLayer = true
        view.layer?.backgroundColor = FMBackgroundColor().cgColor
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupSubviews()
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        guard let window = view.window else { return }
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.titleVisibility = .hidden
        window.styleMask = [.titled, .closable, .fullSizeContentView]
    }

    private func setupSubviews() {
        let imageView = NSImageView()
        imageView.image = alertImage

        let titleLabel = NSTextField(labelWithString: alertTitle)
        titleLabel.font = .systemFont(ofSize: 16)
        KXAppThemeHelper.setTitleColorForTextField(titleLabel)

        let cancelButton = KXBorderButton()
        cancelButton.title = stopButtonTitle
        cancelButton.target = self
        cancelButton.action = #selector(cancelButtonOnClick(_:))
        cancelButton.fontSize = 12
        cancelButton.font = .systemFont(ofSize: 12)

        let continueButton = KXRectangleButton()
        continueButton.title = continueButtonTitle
        continueButton.target = self
        continueButton.action = #selector(continueButtonOnClick(_:))
        continueButton.font = .systemFont(ofSize: 12)

        for subview in [imageView, titleLabel, cancelButton, continueButton] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
        }
        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: view.topAnchor, constant: 48),
            imageView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            imageView.widthAnchor.constraint(equalToConstant: 40),
            imageView.heightAnchor.constraint(equalToConstant: 40),

            titleLabel.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 16),
            titleLabel.topAnchor.constraint(equalTo: imageView.topAnchor),

            continueButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            continueButton.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -16),
            continueButton.heightAnchor.constraint(equalToConstant: 24),
            continueButton.widthAnchor.constraint(equalToConstant: FMLocalizedCGFloat(72, 76)),

            cancelButton.trailingAnchor.constraint(equalTo: continueButton.leadingAnchor, constant: -10),
            cancelButton.bottomAnchor.constraint(equalTo: continueButton.bottomAnchor),
            cancelButton.heightAnchor.constraint(equalTo: continueButton.heightAnchor),
            cancelButton.widthAnchor.constraint(equalToConstant: FMLocalizedCGFloat(48, 56)),
        ])
    }

    private func closeAlert() {
        if let presenting = presentingViewController {
            presenting.dismiss(self)
        } else {
            view.window?.close()
        }
    }

    @objc private func cancelButtonOnClick(_ sender: Any?) {
        closeAlert()
        stopHandler?()
    }

    @objc private func continueButtonOnClick(_ sender: Any?) {
        closeAlert()
        continueHandler?()
    }
}
