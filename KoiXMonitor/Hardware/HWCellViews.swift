// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of HardwareCellViewDelegate.
@MainActor
protocol HWHardwareCellViewDelegate: AnyObject {
    func hardwareCellViewDidSpaceButton()
}

/// Port of HardwareCellView: icon, category and up to three name/value pairs.
class HWHardwareCellView: NSTableCellView {
    let iconImageView = NSImageView()
    let categoryTextField = HWHardwareCellView.makeField(color: KXAppThemeHelper.getThirdTextColor(), size: 14)
    let name1TextField = HWHardwareCellView.makeField(color: NSColor(hex: 0x94979B), size: 12)
    let value1TextField = HWHardwareCellView.makeField(color: KXAppThemeHelper.getThirdTextColor(), size: 12)
    let name2TextField = HWHardwareCellView.makeField(color: NSColor(hex: 0x94979B), size: 12)
    let value2TextField = HWHardwareCellView.makeField(color: KXAppThemeHelper.getThirdTextColor(), size: 12)
    let name3TextField = HWHardwareCellView.makeField(color: NSColor(hex: 0x94979B), size: 12)
    let value3TextField = HWHardwareCellView.makeField(color: KXAppThemeHelper.getThirdTextColor(), size: 12)
    let topLineView = NSView()
    let spaceIcon = NSImageView()
    let spaceButton = NSButton()
    weak var delegate: HWHardwareCellViewDelegate?

    /// Leading constraint of value1 (the battery cell moves it next to the charge icon).
    var value1LeadingConstraint: NSLayoutConstraint?
    var name1LeadingConstraint: NSLayoutConstraint?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupUI()
        layoutView()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    static func makeField(color: NSColor, size: CGFloat) -> NSTextField {
        let field = NSTextField()
        field.textColor = color
        field.font = .systemFont(ofSize: size)
        field.isEditable = false
        field.isBordered = false
        field.drawsBackground = false
        return field
    }

    func setupUI() {
        value1TextField.lineBreakMode = .byTruncatingMiddle
        value1TextField.cell?.lineBreakMode = .byTruncatingMiddle
        for view in [iconImageView, categoryTextField, name1TextField, value1TextField, name2TextField,
                     value2TextField, name3TextField, value3TextField] as [NSView] {
            addSubview(view)
        }
        topLineView.wantsLayer = true
        topLineView.layer?.backgroundColor = NSColor(hex: 0xF1F1F1).cgColor
        addSubview(topLineView)

        spaceIcon.image = NSImage(named: "ic_analyze")
        addSubview(spaceIcon)
        spaceIcon.isHidden = true

        spaceButton.isBordered = false
        spaceButton.font = .systemFont(ofSize: 12)
        spaceButton.attributedTitle = NSAttributedString(
            string: KXL("Disk Analyzer", "Hardware"),
            attributes: [.foregroundColor: NSColor(red: 25 / 255.0, green: 131 / 255.0, blue: 247 / 255.0, alpha: 1),
                         .font: NSFont.systemFont(ofSize: 12)])
        addSubview(spaceButton)
        spaceButton.isHidden = true
        spaceButton.target = self
        spaceButton.action = #selector(buttonClick(_:))
    }

    @objc private func buttonClick(_ sender: Any?) {
        delegate?.hardwareCellViewDidSpaceButton()
    }

    override func draw(_ dirtyRect: NSRect) {
        KXAppThemeHelper.setDivideLineColorFor(topLineView)
    }

    /// Left offset of the first name label (Chinese / other languages).
    var name1Offset: CGFloat { KXLanguage.isChinese ? 106 : 156 }

    func layoutView() {
        for view in subviews { view.translatesAutoresizingMaskIntoConstraints = false }
        let name1Leading = name1TextField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: name1Offset)
        let value1Leading = value1TextField.leadingAnchor.constraint(equalTo: name1TextField.trailingAnchor, constant: 10)
        name1LeadingConstraint = name1Leading
        value1LeadingConstraint = value1Leading
        NSLayoutConstraint.activate([
            iconImageView.leadingAnchor.constraint(equalTo: leadingAnchor),
            iconImageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconImageView.widthAnchor.constraint(equalToConstant: 32),
            iconImageView.heightAnchor.constraint(equalToConstant: 32),

            categoryTextField.leadingAnchor.constraint(equalTo: iconImageView.trailingAnchor, constant: 9),
            categoryTextField.centerYAnchor.constraint(equalTo: centerYAnchor),

            name1Leading,
            name1TextField.centerYAnchor.constraint(equalTo: centerYAnchor),

            value1Leading,
            value1TextField.centerYAnchor.constraint(equalTo: centerYAnchor),
            value1TextField.widthAnchor.constraint(lessThanOrEqualToConstant: 180),

            name2TextField.leadingAnchor.constraint(equalTo: value1TextField.trailingAnchor, constant: 20),
            name2TextField.centerYAnchor.constraint(equalTo: centerYAnchor),
            value2TextField.leadingAnchor.constraint(equalTo: name2TextField.trailingAnchor, constant: 10),
            value2TextField.centerYAnchor.constraint(equalTo: centerYAnchor),

            name3TextField.leadingAnchor.constraint(equalTo: value2TextField.trailingAnchor, constant: 20),
            name3TextField.centerYAnchor.constraint(equalTo: centerYAnchor),
            value3TextField.leadingAnchor.constraint(equalTo: name3TextField.trailingAnchor, constant: 10),
            value3TextField.centerYAnchor.constraint(equalTo: centerYAnchor),

            spaceIcon.leadingAnchor.constraint(equalTo: value3TextField.trailingAnchor, constant: 20),
            spaceIcon.centerYAnchor.constraint(equalTo: centerYAnchor),
            spaceIcon.widthAnchor.constraint(equalToConstant: 16),
            spaceIcon.heightAnchor.constraint(equalToConstant: 16),
            spaceButton.leadingAnchor.constraint(equalTo: spaceIcon.trailingAnchor, constant: 8),
            spaceButton.centerYAnchor.constraint(equalTo: centerYAnchor),

            topLineView.centerXAnchor.constraint(equalTo: centerXAnchor),
            topLineView.topAnchor.constraint(equalTo: topAnchor),
            topLineView.widthAnchor.constraint(equalTo: widthAnchor),
            topLineView.heightAnchor.constraint(equalToConstant: 1),
        ])
    }

    func setCell(with model: HWHardwareBaseModel) {
        guard let hardModel = model as? HWHardwareModel else { return }
        if hardModel.iconName == "disk" {
            topLineView.isHidden = true
            spaceButton.isHidden = false
            spaceIcon.isHidden = false
        } else {
            topLineView.isHidden = false
        }
        if let iconName = hardModel.iconName { iconImageView.image = NSImage(named: iconName) }
        if let category = hardModel.categoryName { categoryTextField.stringValue = category }

        guard let infoModel = hardModel.infoArr.first else { return }
        if let value = infoModel.name1 { name1TextField.stringValue = value }
        if let value = infoModel.value1 { value1TextField.stringValue = value }
        if let value = infoModel.name2 { name2TextField.stringValue = value }
        if let value = infoModel.value2 { value2TextField.stringValue = value }
        if let name3 = infoModel.name3 {
            name3TextField.isHidden = false
            value3TextField.isHidden = false
            name3TextField.stringValue = name3
            if let value = infoModel.value3 { value3TextField.stringValue = value }
        } else {
            name3TextField.isHidden = true
            value3TextField.isHidden = true
        }
    }
}

/// Port of HardwareMoreCellView: an expanded info row (no icon/category).
final class HWHardwareMoreCellView: HWHardwareCellView {
    override func setupUI() {
        super.setupUI()
        iconImageView.isHidden = true
        categoryTextField.isHidden = true
        topLineView.isHidden = true
        topLineView.alphaValue = 0
        topLineView.layer?.backgroundColor = NSColor.white.cgColor
    }

    override var name1Offset: CGFloat { KXLanguage.isChinese ? 90 : 140 }

    override func setCell(with model: HWHardwareBaseModel) {
        guard let infoModel = model as? HWHardwareInfoModel else { return }
        if let value = infoModel.name1 { name1TextField.stringValue = value }
        if let value = infoModel.value1 { value1TextField.stringValue = value }
        if let value = infoModel.name2 { name2TextField.stringValue = value }
        if let value = infoModel.value2 { value2TextField.stringValue = value }
        if let name3 = infoModel.name3 {
            name3TextField.isHidden = false
            value3TextField.isHidden = false
            name3TextField.stringValue = name3
            if let value = infoModel.value3 { value3TextField.stringValue = value }
        } else {
            name3TextField.isHidden = true
            value3TextField.isHidden = true
        }
    }
}

/// Port of HardwareElectircCellView: the battery row with the charging icon.
final class HWHardwareElectricCellView: HWHardwareCellView {
    private let elecImageView = NSImageView()
    private var elecConstraints: [NSLayoutConstraint] = []
    private var chargingValueLeading: NSLayoutConstraint?

    override func setupUI() {
        super.setupUI()
        addSubview(elecImageView)
    }

    override func layoutView() {
        super.layoutView()
        elecConstraints = [
            elecImageView.leadingAnchor.constraint(equalTo: name1TextField.trailingAnchor, constant: 4),
            elecImageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            elecImageView.heightAnchor.constraint(equalToConstant: 20),
            elecImageView.widthAnchor.constraint(equalToConstant: 20),
        ]
        chargingValueLeading = value1TextField.leadingAnchor.constraint(equalTo: elecImageView.trailingAnchor, constant: 1)
    }

    private static func percentValue(_ string: String?) -> Int? {
        guard let string, !string.isEmpty else { return nil }
        let digits = string.replacingOccurrences(of: "[^0-9]", with: "", options: .regularExpression)
        return Int(digits) ?? 0
    }

    override func setCell(with model: HWHardwareBaseModel) {
        guard let hardModel = model as? HWHardwareModel else { return }
        if hardModel.isExternalCharge {
            elecImageView.isHidden = false
            value1LeadingConstraint?.isActive = false
            NSLayoutConstraint.activate(elecConstraints)
            chargingValueLeading?.isActive = true
            let percent = Self.percentValue(hardModel.elecPercentage) ?? 0
            if !hardModel.isCharge && percent == 100 {
                elecImageView.image = NSImage(named: "charge_full")
            } else {
                elecImageView.image = NSImage(named: "charge_in")
            }
            value1TextField.textColor = NSColor(hex: 0x06D99A)
        } else {
            elecImageView.isHidden = true
            chargingValueLeading?.isActive = false
            NSLayoutConstraint.deactivate(elecConstraints)
            value1LeadingConstraint?.isActive = true
            if let percent = Self.percentValue(hardModel.elecPercentage) {
                if percent <= 10 {
                    value1TextField.textColor = NSColor(hex: 0xE6704C)
                } else if percent <= 20 {
                    value1TextField.textColor = NSColor(hex: 0xFFAA09)
                } else {
                    value1TextField.textColor = KXAppThemeHelper.getTitleColor()
                }
            }
        }
        super.setCell(with: model)
    }
}

/// Port of HardwareTableRowView: plain background, custom disclosure triangle at x = 670.
final class HWHardwareTableRowView: NSTableRowView {
    private let selectedColor = KXAppThemeHelper.getMainBgColor()

    override func addSubview(_ view: NSView) {
        super.addSubview(view)
        if let cell = view as? HWHardwareCellView {
            cell.setFrameSize(NSSize(width: frame.size.width - cell.frame.origin.x, height: cell.frame.size.height))
        }
        if let button = view as? NSButton {
            button.image = NSImage(named: "hw_triangleButton")
            button.alternateImage = NSImage(named: "hw_triangleButtonSelected")
            button.setFrameOrigin(NSPoint(x: 670, y: button.frame.origin.y))
        }
        moveExpandButtonToFront()
    }

    /// Keeps the disclosure button above the cell view so it still receives clicks after reloadItem.
    func moveExpandButtonToFront() {
        sortSubviews({ first, _, _ in
            first is NSButton ? .orderedDescending : .orderedAscending
        }, context: nil)
    }

    override func drawBackground(in dirtyRect: NSRect) {
        KXAppThemeHelper.getMainBgColor().set()
        NSBezierPath(rect: bounds).fill()
    }

    override func drawSelection(in dirtyRect: NSRect) {
        selectedColor.set()
        NSBezierPath(rect: bounds).fill()
    }
}
