// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXPreferenceTabViewController: title bar, "General / Status bar" baseline segments, content.
final class PREFTabViewController: KXBaseViewController {
    private var segmentedControl: PREFBaseLineSegmentedControl!
    private var controllers: [NSViewController] = []
    private var tabItems: [NSTabViewItem] = []
    private var currentItem: NSTabViewItem?
    private weak var windowTitle: NSTextField?
    private weak var windowTitleBgView: NSView?
    private weak var dividLineView: NSView?
    private var preferenceViewController: PREFGeneralViewController!
    private var statusBarViewController: PREFStatusBarViewController!
    private var currentItemConstraints: [NSLayoutConstraint] = []

    override func loadView() {
        // 10.14+: English 560, Chinese 550.
        let height: CGFloat = KXLanguage.isChinese ? 550 : 560
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 529, height: height))
        view.wantsLayer = true
        view.layer?.cornerRadius = 4
        view.layer?.masksToBounds = true
        self.view = view
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        initView()
    }

    override func viewWillLayout() {
        super.viewWillLayout()
        if let bg = windowTitleBgView {
            bg.wantsLayer = true
            bg.layer?.backgroundColor = (isDarkMode ? NSColor(hex: 0x353743) : NSColor(hex: 0xF9F9F9)).cgColor
        }
        if let line = dividLineView { KXAppThemeHelper.setDivideLineColorFor(line) }
    }

    private func initView() {
        let titleBg = NSView()
        view.addSubview(titleBg)
        titleBg.prefPin { [
            $0.widthAnchor.constraint(equalTo: view.widthAnchor),
            $0.heightAnchor.constraint(equalToConstant: 45),
            $0.topAnchor.constraint(equalTo: view.topAnchor),
            $0.leftAnchor.constraint(equalTo: view.leftAnchor),
        ] }
        windowTitleBgView = titleBg

        let title = PREFLabel(KXL("偏好设置", "Main"), .systemFont(ofSize: 16), KXAppThemeHelper.getTitleColor())
        titleBg.addSubview(title)
        title.prefPin { [
            $0.centerXAnchor.constraint(equalTo: titleBg.centerXAnchor),
            $0.centerYAnchor.constraint(equalTo: titleBg.centerYAnchor),
        ] }
        windowTitle = title

        initData()
        initSegmentControl(below: title)

        let line = NSView()
        view.addSubview(line)
        line.prefPin { [
            $0.topAnchor.constraint(equalTo: segmentedControl.bottomAnchor, constant: 1),
            $0.leftAnchor.constraint(equalTo: view.leftAnchor),
            $0.widthAnchor.constraint(equalTo: view.widthAnchor),
            $0.heightAnchor.constraint(equalToConstant: 1),
        ] }
        dividLineView = line
    }

    private func initData() {
        let titles = [KXL(" 通用 ", "Main"), KXL("状态栏", "Main")]
        preferenceViewController = PREFGeneralViewController()
        statusBarViewController = PREFStatusBarViewController()
        controllers = [preferenceViewController, statusBarViewController]
        for (idx, controller) in controllers.enumerated() {
            let item = NSTabViewItem(identifier: "\(idx)-\(titles[idx])")
            item.view = controller.view
            item.label = titles[idx]
            tabItems.append(item)
        }
    }

    private func initSegmentControl(below title: NSView) {
        let control = PREFBaseLineSegmentedControl()
        segmentedControl = control
        view.addSubview(control)
        control.focusRingType = .none
        control.setFrameSize(NSSize(width: 140, height: 43))
        control.target = self
        control.action = #selector(onClickSegmentControl(_:))
        control.segmentCount = controllers.count
        let width = 140 / CGFloat(controllers.count)
        for (idx, item) in tabItems.enumerated() {
            control.setLabel(item.label, forSegment: idx)
            control.setWidth(width, forSegment: idx)
        }
        control.selectedSegment = 0
        control.prefPin { [
            $0.widthAnchor.constraint(equalToConstant: 140),
            $0.heightAnchor.constraint(equalToConstant: 43),
            $0.leftAnchor.constraint(equalTo: view.leftAnchor, constant: 12),
            $0.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 5),
        ] }
        if let first = tabItems.first { setCurrentItem(first) }
    }

    private func setCurrentItem(_ item: NSTabViewItem) {
        currentItem?.view?.removeFromSuperview()
        NSLayoutConstraint.deactivate(currentItemConstraints)
        guard let itemView = item.view else { return }
        view.addSubview(itemView)
        itemView.translatesAutoresizingMaskIntoConstraints = false
        currentItemConstraints = [
            itemView.widthAnchor.constraint(equalTo: view.widthAnchor),
            itemView.leftAnchor.constraint(equalTo: view.leftAnchor),
            itemView.topAnchor.constraint(equalTo: segmentedControl.bottomAnchor, constant: 2),
            itemView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -10),
        ]
        NSLayoutConstraint.activate(currentItemConstraints)
        currentItem = item
    }

    private var selectedItem: NSTabViewItem? {
        let index = segmentedControl.selectedSegment
        guard index >= 0, index < tabItems.count else { return nil }
        return tabItems[index]
    }

    @objc private func onClickSegmentControl(_ sender: NSSegmentedControl) {
        guard let item = selectedItem, item !== currentItem else { return }
        setCurrentItem(item)
    }
}

// MARK: - KXBaseLineSegmentedControl / Cell

/// Port of KXBaseLineSegmentedCell: plain text segments with an orange baseline under the selected one.
final class PREFBaseLineSegmentedCell: NSSegmentedCell {
    private static let selectedLineWidth: CGFloat = 1.5
    private static let divisionLineWidth: CGFloat = 1

    override func drawSegment(_ segment: Int, inFrame frame: NSRect, with controlView: NSView) {
        var frame = frame
        frame.origin.y += 1
        let highlightedColor = KXAppThemeHelper.getTitleColor()
        let baselineColor = NSColor(hex: 0xFFAA09)
        let normalColor = NSColor(hex: 0x94979B)
        let isSelected = segment == selectedSegment
        let color = isSelected ? highlightedColor : normalColor
        let font = isSelected ? NSFontHelper.getRegularSystemFont(14) : NSFontHelper.getLightSystemFont(14)

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingHead
        let attributes: [NSAttributedString.Key: Any] = [.paragraphStyle: paragraph, .foregroundColor: color, .font: font]

        frame.origin.y += 2
        let label = (self.label(forSegment: segment) ?? "") as NSString
        let drawRect = frame.insetBy(dx: 0, dy: (frame.size.height - font.lineHeight) / 2 - 1)
        label.draw(in: drawRect, withAttributes: attributes)

        if isSelected {
            let labelRect = label.boundingRect(with: frame.size, options: [], attributes: attributes)
            let lineOriginX = frame.origin.x + (frame.size.width - labelRect.size.width) / 2
            let lineOriginY: CGFloat = (NSGraphicsContext.current?.isFlipped ?? false)
                ? frame.size.height - Self.divisionLineWidth : 0
            baselineColor.set()
            let line = NSBezierPath()
            line.move(to: NSPoint(x: lineOriginX, y: lineOriginY - Self.selectedLineWidth))
            line.line(to: NSPoint(x: lineOriginX + labelRect.size.width, y: lineOriginY - Self.selectedLineWidth))
            line.lineWidth = Self.selectedLineWidth
            line.stroke()
        }
    }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {
        drawInterior(withFrame: cellFrame, in: controlView)
    }
}

/// Port of KXBaseLineSegmentedControl.
final class PREFBaseLineSegmentedControl: NSSegmentedControl {
    override class var cellClass: AnyClass? {
        get { PREFBaseLineSegmentedCell.self }
        set {}
    }

    private func segmentFrame(for index: Int) -> NSRect {
        let width = self.width(forSegment: index)
        return NSRect(x: CGFloat(index) * width, y: 0, width: width, height: bounds.size.height)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        for index in 0..<segmentCount where segmentFrame(for: index).contains(point) {
            selectedSegment = index
            sendAction(action, to: target)
            break
        }
    }
}
