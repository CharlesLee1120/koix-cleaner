// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import UniformTypeIdentifiers

private let SATable = "SpaceAnalyse"
private let SASpaceModeKey = "kKoiXCleanerSpaceMode"

/// Port of KXSpaceResultViewController (+ KXSpaceResultViewController.xib): treemap ("visualization")
/// mode with a folder list on the left, and a three-column list mode.
final class SASpaceResultViewController: SASpaceBaseViewController, NSTableViewDelegate, NSTableViewDataSource,
    SASpaceViewDelegate {
    /// Port of `[windowController restartScanView]`.
    var restartScanView: (() -> Void)?

    private var manager: SASpaceModelManager { SASpaceModelManager.shared }

    // Header
    private let headerBigView = NSView(frame: NSRect(x: 0, y: 602, width: 1056, height: 38))
    private let headerTitle = NSTextField(labelWithString: "磁盘空间分析")
    private var reScanButton: SASpaceButton!
    // Status bar
    private let statusView = NSView(frame: NSRect(x: 0, y: 563, width: 1056, height: 40))
    private let switchButton = COSwitch(frame: NSRect(x: 999, y: 12, width: 33, height: 17))
    private let switchLabel = NSTextField(labelWithString: "可视化模式")
    private let leftButton = SASpaceButton(frame: NSRect(x: 24, y: 8, width: 24, height: 24))
    private let rightButton = SASpaceButton(frame: NSRect(x: 48, y: 8, width: 24, height: 24))
    private let pathControl = NSPathControl(frame: NSRect(x: 80, y: 9, width: 689, height: 22))
    // Visualization
    private let spaceBigView = NSView(frame: NSRect(x: 360, y: 0, width: 696, height: 563))
    private let visualizedView = NSView(frame: NSRect(x: 0, y: 0, width: 696, height: 531))
    private let visualizedViewBar = NSView(frame: NSRect(x: 0, y: 531, width: 696, height: 32))
    private let subFileSize = NSTextField(labelWithString: "")
    private let subFileNum = NSTextField(labelWithString: "")
    private let subFileFolderNum = NSTextField(labelWithString: "")
    private let totalText = NSTextField(labelWithString: "共")
    private let fileText = NSTextField(labelWithString: "文件")
    private let fileFolderText = NSTextField(labelWithString: "文件夹")
    private let parentFileName = NSTextField(labelWithString: "显示选中")
    // File view
    private let fileBigView = NSView(frame: NSRect(x: 0, y: 0, width: 696, height: 563))
    private let fileName = NSTextField(labelWithString: "文件名")
    private let filePath = KXPathBarView(frame: NSRect(x: 12, y: 48, width: 364, height: 17))
    private let fileSize = NSTextField(labelWithString: "Label")
    private let finderButton = NSButton(frame: NSRect(x: 644, y: 49, width: 16, height: 16))
    private var previewView: KXFilePreviewView!
    // Tables
    private var tableView: NSTableView!
    private var tableScrollView: NSScrollView!
    private let listModeBigView = NSView(frame: NSRect(x: 0, y: 0, width: 1056, height: 562))
    private var tableViewOne: NSTableView!
    private var tableViewTwo: NSTableView!
    private var tableViewThree: NSTableView!
    private var lineOne: NSBox!
    private var lineTwo: NSBox!
    private var lineThree: NSBox!

    private var tbOneCurrentRow = -1
    private var tbTwoCurrentRow = -1
    private var tbThreeCurrentRow = -1
    private var isVisualMode = true

    // MARK: xib

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 1056, height: 640))
        view.autoresizingMask = [.maxXMargin, .minYMargin]
        buildHeader()
        buildStatusBar()
        buildSpaceBigView()
        tableScrollView = makeTableScrollView(NSRect(x: 24, y: 0, width: 336, height: 562))
        tableView = tableScrollView.documentView as? NSTableView
        view.addSubview(tableScrollView)
        buildListMode()
        view.addSubview(separator(NSRect(x: 0, y: 599, width: 1056, height: 5)))
        view.addSubview(separator(NSRect(x: 0, y: 560, width: 1056, height: 5)))
    }

    private func separator(_ frame: NSRect) -> NSBox {
        let box = NSBox(frame: frame)
        box.boxType = .separator
        return box
    }

    private func label(_ field: NSTextField, size: CGFloat, bold: Bool = false, color: NSColor) {
        field.font = bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size)
        field.textColor = color
        field.lineBreakMode = .byClipping
        field.translatesAutoresizingMaskIntoConstraints = false
    }

    private func buildHeader() {
        view.addSubview(headerBigView)
        headerTitle.font = .systemFont(ofSize: 14)
        headerTitle.textColor = .labelColor
        headerTitle.lineBreakMode = .byClipping
        headerTitle.translatesAutoresizingMaskIntoConstraints = false
        headerBigView.addSubview(headerTitle)
        NSLayoutConstraint.activate([
            headerTitle.heightAnchor.constraint(equalToConstant: 22),
            headerTitle.centerXAnchor.constraint(equalTo: headerBigView.centerXAnchor),
            headerTitle.centerYAnchor.constraint(equalTo: headerBigView.centerYAnchor),
        ])
    }

    private func buildStatusBar() {
        view.addSubview(statusView)
        statusView.addSubview(switchButton)

        label(switchLabel, size: 12, color: NSColor(srgbRed: 0.580, green: 0.592, blue: 0.608, alpha: 1))
        statusView.addSubview(switchLabel)
        NSLayoutConstraint.activate([
            switchLabel.heightAnchor.constraint(equalToConstant: 17),
            switchLabel.centerYAnchor.constraint(equalTo: statusView.centerYAnchor),
            switchLabel.trailingAnchor.constraint(equalTo: statusView.leadingAnchor, constant: 999 - 8),
        ])

        for (button, image, action) in [(leftButton, "btn_up", #selector(leftBtn(_:))), (rightButton, "btn_down", #selector(rightBtn(_:)))] {
            button.image = NSImage(named: image)
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleProportionallyUpOrDown
            button.isBordered = false
            button.bezelStyle = .shadowlessSquare
            button.setButtonType(.momentaryPushIn)
            button.title = ""
            button.target = self
            button.action = action
            statusView.addSubview(button)
        }

        pathControl.autoresizingMask = [.maxXMargin, .minYMargin]
        pathControl.pathStyle = .standard
        pathControl.font = .systemFont(ofSize: 12)
        pathControl.focusRingType = .none
        pathControl.isEditable = false
        pathControl.target = self
        pathControl.action = #selector(changeLocationPathAction(_:))
        statusView.addSubview(pathControl)
    }

    private func buildSpaceBigView() {
        view.addSubview(spaceBigView)
        spaceBigView.addSubview(visualizedView)

        // File view
        spaceBigView.addSubview(fileBigView)
        fileName.frame = NSRect(x: 10, y: 73, width: 562, height: 20)
        fileName.font = .boldSystemFont(ofSize: 14)
        fileName.lineBreakMode = .byTruncatingTail
        fileBigView.addSubview(fileName)
        finderButton.image = NSImage(named: "icon-放大镜-normal")
        finderButton.imagePosition = .imageOnly
        finderButton.imageScaling = .scaleProportionallyUpOrDown
        finderButton.isBordered = false
        finderButton.bezelStyle = .shadowlessSquare
        finderButton.setButtonType(.momentaryPushIn)
        finderButton.target = self
        finderButton.action = #selector(finderBtn(_:))
        fileBigView.addSubview(finderButton)
        fileSize.frame = NSRect(x: 578, y: 73, width: 84, height: 20)
        fileSize.font = .boldSystemFont(ofSize: 14)
        fileSize.alignment = .right
        fileSize.lineBreakMode = .byCharWrapping
        fileSize.cell?.truncatesLastVisibleLine = true
        fileBigView.addSubview(fileSize)
        fileBigView.addSubview(separator(NSRect(x: -2, y: 0, width: 5, height: 563)))
        fileBigView.addSubview(filePath)

        spaceBigView.addSubview(separator(NSRect(x: -2, y: 0, width: 5, height: 563)))

        // Bar above the map
        spaceBigView.addSubview(visualizedViewBar)
        let defaultBarColor = NSColor(srgbRed: 0.318, green: 0.318, blue: 0.318, alpha: 0.847)
        for field in [subFileSize, subFileNum, subFileFolderNum] { label(field, size: 12, color: .labelColor) }
        for field in [totalText, fileText, fileFolderText] { label(field, size: 12, color: defaultBarColor) }
        label(parentFileName, size: 12, bold: true, color: .labelColor)
        let divider = NSBox(frame: NSRect(x: 0, y: 0, width: 1, height: 16))
        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false
        let bottomLine = NSBox(frame: NSRect(x: 10, y: -2, width: 662, height: 5))
        bottomLine.boxType = .separator
        bottomLine.translatesAutoresizingMaskIntoConstraints = false
        for v in [subFileSize, totalText, fileText, subFileNum, fileFolderText, subFileFolderNum, divider, bottomLine, parentFileName] {
            visualizedViewBar.addSubview(v)
        }
        let bar = visualizedViewBar
        var constraints: [NSLayoutConstraint] = [
            subFileSize.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -24),
            subFileSize.leadingAnchor.constraint(equalTo: totalText.trailingAnchor, constant: 4),
            totalText.leadingAnchor.constraint(equalTo: divider.trailingAnchor, constant: 10),
            divider.leadingAnchor.constraint(equalTo: fileText.trailingAnchor, constant: 10),
            divider.heightAnchor.constraint(equalToConstant: 16),
            divider.widthAnchor.constraint(equalToConstant: 1),
            divider.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            fileText.leadingAnchor.constraint(equalTo: subFileNum.trailingAnchor, constant: 4),
            subFileNum.leadingAnchor.constraint(equalTo: fileFolderText.trailingAnchor, constant: 10),
            fileFolderText.leadingAnchor.constraint(equalTo: subFileFolderNum.trailingAnchor, constant: 4),
            bottomLine.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 10),
            bottomLine.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -24),
            bottomLine.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
            bottomLine.heightAnchor.constraint(equalToConstant: 1),
            parentFileName.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 10),
            parentFileName.heightAnchor.constraint(equalToConstant: 18),
            parentFileName.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            parentFileName.trailingAnchor.constraint(lessThanOrEqualTo: subFileFolderNum.leadingAnchor, constant: -10),
        ]
        for field in [subFileSize, totalText, fileText, subFileNum, fileFolderText, subFileFolderNum] {
            constraints.append(field.heightAnchor.constraint(equalToConstant: 15))
            constraints.append(field.centerYAnchor.constraint(equalTo: bar.centerYAnchor))
            field.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        parentFileName.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        NSLayoutConstraint.activate(constraints)
    }

    private func makeTableScrollView(_ frame: NSRect) -> NSScrollView {
        let scroll = NSScrollView(frame: frame)
        scroll.autoresizingMask = [.maxXMargin, .minYMargin]
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = false
        scroll.hasHorizontalScroller = false
        scroll.drawsBackground = false
        scroll.contentView.drawsBackground = false
        let table = NSTableView(frame: NSRect(origin: .zero, size: frame.size))
        table.autoresizingMask = [.width, .height]
        table.style = .fullWidth
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.intercellSpacing = NSSize(width: 3, height: 2)
        table.allowsMultipleSelection = false
        table.allowsColumnSelection = true
        table.headerView = nil
        table.focusRingType = .none
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("SpaceColumn"))
        column.width = frame.width - 3
        column.minWidth = 40
        column.maxWidth = 1000
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.delegate = self
        table.dataSource = self
        scroll.documentView = table
        return scroll
    }

    private func buildListMode() {
        view.addSubview(listModeBigView)
        let one = makeTableScrollView(NSRect(x: 24, y: 0, width: 336, height: 562))
        let two = makeTableScrollView(NSRect(x: 360, y: 0, width: 336, height: 562))
        let three = makeTableScrollView(NSRect(x: 696, y: 0, width: 336, height: 562))
        tableViewOne = one.documentView as? NSTableView
        tableViewTwo = two.documentView as? NSTableView
        tableViewThree = three.documentView as? NSTableView
        listModeBigView.addSubview(one)
        lineOne = separator(NSRect(x: 357, y: 0, width: 5, height: 562))
        listModeBigView.addSubview(lineOne)
        listModeBigView.addSubview(two)
        lineTwo = separator(NSRect(x: 693, y: 0, width: 5, height: 562))
        listModeBigView.addSubview(lineTwo)
        listModeBigView.addSubview(three)
        lineThree = separator(NSRect(x: 1029, y: 0, width: 5, height: 562))
        listModeBigView.addSubview(lineThree)
    }

    // MARK: life cycle

    override func viewDidLoad() {
        super.viewDidLoad()
        KXToolUI.panel(visualizedView)
        KXToolUI.panel(listModeBigView)
        KXToolUI.banner(in: headerBigView, top: 0, height: headerBigView.bounds.height, starX: 0)
        headerTitle.font = .systemFont(ofSize: 15, weight: .semibold)

        let image = NSImage(named: "ic_star_over")
        reScanButton = SASpaceButton(title: "", image: image ?? NSImage(), target: self, action: #selector(reScanBtn))
        reScanButton.wantsLayer = true
        reScanButton.layer?.cornerRadius = 2
        reScanButton.font = .systemFont(ofSize: 12)
        reScanButton.imagePosition = .imageLeft
        reScanButton.translatesAutoresizingMaskIntoConstraints = false
        headerBigView.addSubview(reScanButton)
        NSLayoutConstraint.activate([
            reScanButton.heightAnchor.constraint(equalToConstant: 24),
            reScanButton.trailingAnchor.constraint(equalTo: headerBigView.trailingAnchor, constant: -24),
            reScanButton.centerYAnchor.constraint(equalTo: headerBigView.centerYAnchor),
        ])
        reScanButton.isBordered = false

        switchLabel.stringValue = KXL("Visualization Mode", SATable)
        fileText.stringValue = KXL("files", SATable)
        fileFolderText.stringValue = KXL("folders", SATable)
        reScanButton.title = KXL("Start Over", SATable)

        let visualMode = UserDefaults.standard.bool(forKey: SASpaceModeKey)
        isVisualMode = !visualMode
        switchButton.on = !visualMode

        parentFileName.font = .boldSystemFont(ofSize: 12)

        listModeBigView.isHidden = true
        listModeBigView.wantsLayer = true
        switchButton.onValueChanged = { [weak self] button in
            guard let self else { return }
            if button.on {
                self.setupViewMode(self.manager.itemModel.currentItem)
                self.isVisualMode = true
                self.listModeBigView.isHidden = true
                self.tableScrollView.isHidden = false
                self.spaceBigView.isHidden = false
            } else {
                self.setupListMode()
                self.isVisualMode = false
                self.listModeBigView.isHidden = false
                self.tableScrollView.isHidden = true
                self.spaceBigView.isHidden = true
                self.visualizedView.subviews.forEach { $0.removeFromSuperview() }
            }
            UserDefaults.standard.set(!button.on, forKey: SASpaceModeKey)
        }

        for table in allTables {
            table.selectionHighlightStyle = .regular
            table.target = self
            table.doubleAction = #selector(doubleAction(_:))
            table.action = #selector(singleAction(_:))
        }

        fileBigView.isHidden = true
        leftButton.isEnabled = false
        rightButton.isEnabled = false
        leftButton.wantsLayer = true
        leftButton.layer?.cornerRadius = 2
        rightButton.wantsLayer = true
        rightButton.layer?.cornerRadius = 2
        filePath.rightAlignment = false

        previewView = KXFilePreviewView(frame: NSRect(x: 22, y: 113, width: 652, height: 430))
        previewView.autoresizingMask = [.width, .height]
        fileBigView.addSubview(previewView)

        totalText.stringValue = KXL("total ", SATable)
        visualizedView.wantsLayer = true
        visualizedViewBar.wantsLayer = true
        spaceBigView.wantsLayer = true
        applyTheme()
    }

    private var allTables: [NSTableView] { [tableView, tableViewOne, tableViewTwo, tableViewThree] }

    override func viewWillLayout() {
        super.viewWillLayout()
        applyTheme()
    }

    /// Theme colors set in viewDidLoad / viewWillLayout of the original.
    private func applyTheme() {
        let dark = SAThemeManager.cureentTheme()
        let tableColor = dark ? NSColor(srgbRed: 37 / 255, green: 38 / 255, blue: 50 / 255, alpha: 1) : NSColor.white
        listModeBigView.layer?.backgroundColor = tableColor.cgColor
        for table in allTables { table.backgroundColor = tableColor }
        let titleColor = dark ? NSColor.white : NSColor(srgbRed: 81 / 255, green: 81 / 255, blue: 81 / 255, alpha: 1)
        fileName.textColor = titleColor
        fileSize.textColor = titleColor
        let textColor = dark ? NSColor(hex: 0x989A9E) : NSColor(hex: 0x515151)
        totalText.textColor = textColor
        fileText.textColor = textColor
        fileFolderText.textColor = textColor
        let barColor = dark ? NSColor(srgbRed: 38 / 255, green: 38 / 255, blue: 40 / 255, alpha: 0.2)
            : NSColor(srgbRed: 222 / 255, green: 228 / 255, blue: 235 / 255, alpha: 0.2)
        visualizedView.layer?.backgroundColor = barColor.cgColor
        visualizedViewBar.layer?.backgroundColor = barColor.cgColor
    }

    // MARK: actions

    @objc private func leftBtn(_ sender: Any?) {
        let model = manager.itemModel
        guard model.currentItems.count > 1, let lastItem = model.currentItems.last else { return }
        model.remindItems.append(lastItem)
        model.currentItems.removeLast()
        let item = model.currentItems.last
        model.currentItem = item
        setupViewMode(item)
        rightButton.isEnabled = true
        if model.currentItems.count == 1 { leftButton.isEnabled = false }
        if !isVisualMode { setupListMode() }
    }

    @objc private func rightBtn(_ sender: Any?) {
        let model = manager.itemModel
        guard let item = model.remindItems.last else { return }
        model.currentItems.append(item)
        model.remindItems.removeLast()
        model.currentChildItms = item.childItems
        setupViewMode(item)
        rightButton.isEnabled = !model.remindItems.isEmpty
        if model.currentItems.count > 1 { leftButton.isEnabled = true }
        if !isVisualMode { setupListMode() }
    }

    private func showGrandson(_ grandsonItem: SAItem) {
        parentFileName.stringValue = grandsonItem.fileName
        if grandsonItem.isDirectory {
            setSpaceView(grandsonItem.childItems)
            fileBigView.isHidden = true
            visualizedViewBar.isHidden = false
            visualizedView.isHidden = false
        } else {
            fileBigView.isHidden = false
            visualizedViewBar.isHidden = true
            visualizedView.isHidden = true
            fileName.stringValue = grandsonItem.fileName
            filePath.path = grandsonItem.fullPath
            fileSize.stringValue = SAChangeSizeStr(grandsonItem.sizeInBytes)
            previewView.showPreviewForFilePath(grandsonItem.fullPath)
        }
    }

    @objc private func singleAction(_ sender: Any?) {
        guard let table = sender as? NSTableView, table.selectedRow != -1 else { return }
        let row = table.selectedRow
        let model = manager.itemModel
        if isVisualMode {
            guard row < model.currentChildItms.count else { return }
            let grandsonItem = model.currentChildItms[row]
            visualizedView.subviews.forEach { $0.removeFromSuperview() }
            showGrandson(grandsonItem)
            return
        }
        if table === tableViewOne {
            guard row < manager.itemModelOne.currentChildItms.count else { return }
            let item = manager.itemModelOne.currentChildItms[row]
            if model.currentItems.count == 2 {
                model.currentItems.removeLast()
            } else if model.currentItems.count >= 3 {
                model.currentItems.removeLast(2)
            }
            model.remindItems = []
            rightButton.isEnabled = false
            if !item.isDirectory || item.childItems.isEmpty {
                model.currentItem = model.currentItems.last
                tbThreeCurrentRow = row
                setupListMode()
                return
            }
            model.currentItem = item
            model.currentItems.append(item)
            model.currentChildItms = item.childItems
            setupListMode()
        } else if table === tableViewTwo {
            guard row < manager.itemModelTwo.currentChildItms.count else { return }
            let item = manager.itemModelTwo.currentChildItms[row]
            if model.currentItems.count >= 3 { model.currentItems.removeLast() }
            if !item.isDirectory || item.childItems.isEmpty {
                model.currentItem = model.currentItems.last
                tbThreeCurrentRow = row
                setupListMode()
                return
            }
            model.remindItems = []
            rightButton.isEnabled = false
            model.currentItem = item
            model.currentItems.append(item)
            model.currentChildItms = item.childItems
            setupListMode()
        } else if table === tableViewThree {
            guard row < manager.itemModelThree.currentChildItms.count else { return }
            let item = manager.itemModelThree.currentChildItms[row]
            if !item.isDirectory || item.childItems.isEmpty {
                tbThreeCurrentRow = row
                setupListMode()
                return
            }
            model.remindItems = []
            rightButton.isEnabled = false
            if model.currentItems.count >= 3 {
                model.currentItem = item
                model.currentItems.append(item)
                model.currentChildItms = item.childItems
            }
            setupListMode()
        }
    }

    @objc private func doubleAction(_ sender: Any?) {
        guard let table = sender as? NSTableView, table.selectedRow != -1 else { return }
        let row = table.selectedRow
        let list: [SAItem]
        if table === tableViewOne {
            list = manager.itemModelOne.currentChildItms
        } else if table === tableViewTwo {
            list = manager.itemModelTwo.currentChildItms
        } else if table === tableViewThree {
            list = manager.itemModelThree.currentChildItms
        } else {
            let model = manager.itemModel
            guard row < model.currentChildItms.count else { return }
            let item = model.currentChildItms[row]
            if !item.isDirectory || item.childItems.isEmpty { return }
            model.currentItem = item
            model.currentItems.append(item)
            if model.currentItems.count > 1 { leftButton.isEnabled = true }
            model.remindItems = []
            rightButton.isEnabled = false
            setupViewMode(item)
            return
        }
        guard row < list.count else { return }
        SARevealInFinder(list[row].fullPath)
    }

    @objc private func finderBtn(_ sender: Any?) {
        let row = tableView.selectedRow
        let children = manager.itemModel.currentChildItms
        guard row >= 0, row < children.count else { return }
        SARevealInFinder(children[row].fullPath)
    }

    @objc private func changeLocationPathAction(_ sender: Any?) {
        guard let url = pathControl.clickedPathItem?.url else { return }
        setPathControlUrl(url.path)
        let model = manager.itemModel
        if model.currentItems.last?.fullPath == url.path { return }
        let idx = findIdxFromCurrentItems(url.path)
        var num = model.currentItems.count - idx - 1
        while num > 0, let item = model.currentItems.last {
            model.remindItems.append(item)
            model.currentItems.removeLast()
            num -= 1
        }
        rightButton.isEnabled = true
        if model.currentItems.count == 1 { leftButton.isEnabled = false }
        let item = model.currentItems.last
        model.currentItem = item
        if !isVisualMode {
            setupListMode()
        } else {
            setupViewMode(item)
        }
    }

    @objc private func reScanBtn() {
        guard let window = view.window else { return }
        let alert = NSAlert()
        alert.addButton(withTitle: KXL("Cancel", SATable))
        alert.addButton(withTitle: KXL("Confirm", SATable))
        alert.messageText = KXL("Do you want to start Over？", SATable)
        alert.informativeText = KXL("Current results won't be saved and you will need to run a new full disk scan to get new results.", SATable)
        alert.beginSheetModal(for: window) { [weak self] returnCode in
            guard let self, returnCode == .alertSecondButtonReturn else { return }
            self.listModeBigView.isHidden = true
            self.tableScrollView.isHidden = false
            self.spaceBigView.isHidden = false
            self.cleanModel()
            self.visualizedView.subviews.forEach { $0.removeFromSuperview() }
            self.restartScanView?()
        }
    }

    private func setPathControlUrl(_ path: String?) {
        guard let path else { return }
        pathControl.url = URL(fileURLWithPath: "/" + path)
    }

    // MARK: SASpaceViewDelegate

    func spaceViewMouseDown(_ view: SASpaceView) {
        guard let item = view.item else { return }
        let model = manager.itemModel
        if let parent = item.parentDirectory { model.currentItems.append(parent) }
        model.currentItem = item
        model.currentItems.append(item)
        if model.currentItems.count > 1 { leftButton.isEnabled = true }
        model.remindItems = []
        rightButton.isEnabled = false
        if let first = item.childItems.first { parentFileName.stringValue = first.fileName }
        setupViewMode(item)
    }

    // MARK: NSTableViewDataSource / Delegate

    private func items(for tableView: NSTableView) -> [SAItem] {
        if tableView === tableViewOne { return manager.itemModelOne.currentChildItms }
        if tableView === tableViewTwo { return manager.itemModelTwo.currentChildItms }
        if tableView === tableViewThree { return manager.itemModelThree.currentChildItms }
        return manager.itemModel.currentChildItms
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        items(for: tableView).count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        nil
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        guard manager.itemModel.currentItem != nil else { return nil }
        let list = items(for: tableView)
        guard row >= 0, row < list.count else { return nil }
        let item = list[row]
        let rowView = (tableView.makeView(withIdentifier: SASpaceTableRowView.identifier, owner: self) as? SASpaceTableRowView)
            ?? SASpaceTableRowView(frame: NSRect(x: 0, y: 0, width: tableView.bounds.width, height: 52))
        rowView.initUI()
        let image = NSWorkspace.shared.icon(forFile: item.fullPath)
        rowView.setIcon(image, isHidden: SAThemeManager.isHiddenItemForPath(item.fullPath))
        rowView.setNameStr(item.fileName)
        rowView.setSizeStr(item.sizeInBytes)
        rowView.fullPath = item.fullPath
        if item.isDirectory {
            rowView.countStrIsHidden(false)
            let count = (try? FileManager.default.contentsOfDirectory(atPath: item.fullPath))?.count ?? 0
            rowView.setCountStr(count)
            rowView.nextButtonIsHidden(false)
        } else {
            let fileType = try? URL(fileURLWithPath: item.fullPath).resourceValues(forKeys: [.contentTypeKey]).contentType
            rowView.setType(fileType?.localizedDescription)
            rowView.nextButtonIsHidden(true)
        }
        return rowView
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { 52 }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { true }

    // MARK: private

    /// Right-hand bar of the visualization: size, file and folder counts.
    private func initBar(with array: [SAItem]) {
        var fileNum = 0
        var fileFolderNum = 0
        var sizeString = "0"
        if let first = array.first {
            for item in array {
                if item.isDirectory { fileFolderNum += 1 } else { fileNum += 1 }
            }
            sizeString = SAChangeSizeStr(first.parentDirectory?.sizeInBytes ?? 0)
        }
        let orange = NSColor(srgbRed: 1, green: 169 / 255, blue: 8 / 255, alpha: 1)
        subFileSize.attributedStringValue = NSAttributedString(string: sizeString, attributes: [.foregroundColor: orange, .font: NSFont.systemFont(ofSize: 12)])
        subFileNum.attributedStringValue = NSAttributedString(string: "\(fileNum)", attributes: [.foregroundColor: orange, .font: NSFont.systemFont(ofSize: 12)])
        subFileFolderNum.attributedStringValue = NSAttributedString(string: "\(fileFolderNum)", attributes: [.foregroundColor: orange, .font: NSFont.systemFont(ofSize: 12)])
    }

    /// Port of -initItemData: called with the scan result.
    func initItemData(_ item: SAItem?) {
        _ = view
        manager.itemModelNeedInit()
        let title = String(format: KXL("Disk Analyzer - Avail. %@ / Total %@", SATable),
                           SAChangeSizeStr(SAFileScanManager.allUsableBytes()),
                           SAChangeSizeStr(SAFileScanManager.allBytes()))
        headerTitle.stringValue = "KoiX Cleaner   ·   " + title

        for table in [tableViewOne!, tableViewTwo!, tableViewThree!] {
            table.scrollRowToVisible(0)
            table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        }
        leftButton.isEnabled = false
        rightButton.isEnabled = false
        guard let item else { return }
        let model = manager.itemModel
        model.topItem = item
        model.currentItem = item
        model.currentItems.append(item)
        parentFileName.stringValue = item.childItems.first?.fileName ?? "Macintosh HD"

        setupViewMode(item)

        if !isVisualMode {
            setupListMode()
            isVisualMode = false
            listModeBigView.isHidden = false
            tableScrollView.isHidden = true
            spaceBigView.isHidden = true
            visualizedView.subviews.forEach { $0.removeFromSuperview() }
        }
    }

    /// Visualization mode: folder list on the left, map of the selected child on the right.
    private func setupViewMode(_ item: SAItem?) {
        guard let item else { return }
        var num = -1
        visualizedView.subviews.forEach { $0.removeFromSuperview() }
        let model = manager.itemModel
        if !item.childItems.isEmpty {
            if let remind = model.remindItems.last {
                num = findIdxFromChildItms(remind, arr: item.childItems)
            }
            model.currentChildItms = item.childItems
            let grandsonItem = model.currentChildItms[num == -1 ? 0 : num]
            showGrandson(grandsonItem)
        }
        tableView.reloadData()
        setPathControlUrl(item.fullPath)
        let row = num != -1 ? num : 0
        tableView.scrollRowToVisible(row)
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
    }

    /// List mode: up to three columns for the last three levels of the navigation stack.
    private func setupListMode() {
        manager.itemModelOne = SASpaceModel()
        manager.itemModelTwo = SASpaceModel()
        manager.itemModelThree = SASpaceModel()
        tableViewOne.deselectRow(tableViewOne.selectedRow)
        tableViewTwo.deselectRow(tableViewTwo.selectedRow)
        tableViewThree.deselectRow(tableViewThree.selectedRow)

        let model = manager.itemModel
        let current = model.currentItems
        if current.isEmpty { return }
        if current.count == 1 {
            manager.itemModelOne.currentItem = current.last
            manager.itemModelOne.currentChildItms = manager.itemModelOne.currentItem?.childItems ?? []
            reloadDataTableView()
            tableViewOne.scrollRowToVisible(tbOneCurrentRow)
            if tbOneCurrentRow >= 0 {
                tableViewOne.selectRowIndexes(IndexSet(integer: tbOneCurrentRow), byExtendingSelection: false)
            }
            setPathControlUrl(manager.itemModelOne.currentItem?.fullPath)
            lineTwo.isHidden = true
            lineThree.isHidden = true
        } else if current.count == 2 {
            manager.itemModelTwo.currentItem = current.last
            manager.itemModelTwo.currentChildItms = manager.itemModelTwo.currentItem?.childItems ?? []
            manager.itemModelOne.currentItem = current[current.count - 2]
            manager.itemModelOne.currentChildItms = manager.itemModelOne.currentItem?.childItems ?? []
            reloadDataTableView()
            setPathControlUrl(model.currentItem?.fullPath)
            let idx = findIdx(manager.itemModelTwo.currentItem, in: manager.itemModelOne.currentChildItms)
            tableViewOne.scrollRowToVisible(idx)
            tableViewOne.selectRowIndexes(IndexSet(integer: idx), byExtendingSelection: false)
            setPathControlUrl(manager.itemModelTwo.currentItem?.fullPath)
            lineTwo.isHidden = false
            lineThree.isHidden = true
        } else {
            manager.itemModelThree.currentItem = current.last
            manager.itemModelThree.currentChildItms = manager.itemModelThree.currentItem?.childItems ?? []
            manager.itemModelTwo.currentItem = current[current.count - 2]
            manager.itemModelTwo.currentChildItms = manager.itemModelTwo.currentItem?.childItems ?? []
            manager.itemModelOne.currentItem = current[current.count - 3]
            manager.itemModelOne.currentChildItms = manager.itemModelOne.currentItem?.childItems ?? []
            reloadDataTableView()
            setPathControlUrl(model.currentItem?.fullPath)
            let idx = findIdx(manager.itemModelTwo.currentItem, in: manager.itemModelOne.currentChildItms)
            tableViewOne.scrollRowToVisible(idx)
            tableViewOne.selectRowIndexes(IndexSet(integer: idx), byExtendingSelection: false)
            let idx2 = findIdx(manager.itemModelThree.currentItem, in: manager.itemModelTwo.currentChildItms)
            tableViewTwo.scrollRowToVisible(idx2)
            tableViewTwo.selectRowIndexes(IndexSet(integer: idx2), byExtendingSelection: false)
            setPathControlUrl(manager.itemModelThree.currentItem?.fullPath)
            lineTwo.isHidden = false
            lineThree.isHidden = false
        }
        leftButton.isEnabled = model.currentItems.count > 1
    }

    /// The treemap of `array` (the largest 30 non-empty items, log-weighted).
    private func setSpaceView(_ array: [SAItem]) {
        initBar(with: array)
        var sizeArr: [Int64] = []
        for item in array where item.sizeInBytes != 0 && sizeArr.count < 30 {
            sizeArr.append(item.sizeInBytes)
        }
        if sizeArr.isEmpty {
            let imageView = NSImageView(frame: NSRect(x: (visualizedView.bounds.width - 150) / 2,
                                                      y: (visualizedView.bounds.height - 150) / 2, width: 150, height: 150))
            imageView.image = NSImage(named: "icon_no_file")
            visualizedView.addSubview(imageView)
            return
        }
        let weights = changeNumToLog(sizeArr)
        let frame = visualizedView.frame
        let treeMapRect = NSRect(x: frame.minX + 5, y: frame.minY + 10, width: frame.width - 24, height: frame.height - 15)

        let spaceView = SABigSpaceView(frame: visualizedView.bounds)
        spaceView.wantsLayer = true
        visualizedView.addSubview(spaceView)

        let rects = SATreeMap(values: weights.map { Double($0) }).tessellate(inRect: treeMapRect)
        for (num, rect) in rects.enumerated() where num < array.count {
            let tileRect = NSRect(x: rect.minX + 3, y: rect.minY + 3, width: rect.width - 6, height: rect.height - 6)
            let tile = SASpaceView(frame: tileRect)
            tile.delegate = self
            tile.moveDelegate = spaceView
            tile.item = array[num]
            spaceView.addSubview(tile)
        }
    }

    private func cleanModel() {
        NotificationCenter.default.post(name: SASpaceModelManager.needCleanNotification, object: nil)
    }

    private func reloadDataTableView() {
        tableViewOne.reloadData()
        tableViewTwo.reloadData()
        tableViewThree.reloadData()
    }

    /// log(size)^12, dropping values under 2% of the first (the list is sorted, largest first).
    private func changeNumToLog(_ array: [Int64]) -> [Int64] {
        var result: [Int64] = []
        for (idx, value) in array.enumerated() {
            let l = log(Double(value))
            let num = Int64(clamping: Int64(exactly: pow(l, 12).rounded(.towardZero)) ?? Int64.max)
            if idx > 0, let first = result.first {
                if Double(num) / Double(first) > 0.02 { result.append(num) }
            } else {
                result.append(num)
            }
        }
        return result
    }

    private func findIdxFromCurrentItems(_ path: String) -> Int {
        var num = 0
        for (idx, item) in manager.itemModel.currentItems.enumerated() where item.fullPath == path { num = idx }
        return num
    }

    private func findIdxFromChildItms(_ item: SAItem, arr: [SAItem]) -> Int {
        var num = 0
        for (idx, obj) in arr.enumerated() where obj === item { num = idx }
        return num
    }

    private func findIdx(_ item: SAItem?, in arr: [SAItem]) -> Int {
        guard let item else { return 0 }
        return findIdxFromChildItms(item, arr: arr)
    }

    // MARK: over

    override func windowWillClose() {
        cleanModel()
    }
}
