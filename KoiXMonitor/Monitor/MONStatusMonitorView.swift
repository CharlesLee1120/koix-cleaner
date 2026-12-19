// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXMonitorView2: base status view forwarding mouse events to blocks.
class MONMonitorView2: NSView {
    var actionBlock: (() -> Void)?
    var mouseDownBlock: (() -> Void)?
    var mouseUpBlock: (() -> Void)?
    var mouseEnterBlock: (() -> Void)?
    var mouseExitBlock: (() -> Void)?

    var ramUsed: Double = 0
    var diskUsed: Double = 0
    var upSpeed: Float = 0
    var downSpeed: Float = 0
    var temperatureValue: Double = 0
    var fanSpeedValue: Float = 0
    var paused = false
    var cpuUsed: Double = 0
    var gpuUsed: Double = 0

    func startLoadingAnimation() {}
    func stopLoadingAnimation() {}
    func setRamValue(_ value: Double, completeHandler: (() -> Void)?) { ramUsed = value }

    override func updateTrackingAreas() {
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways],
                                       owner: self, userInfo: nil))
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        if paused { return }
        mouseDownBlock?()
    }

    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        if paused { return }
        mouseUpBlock?()
    }

    override func mouseMoved(with event: NSEvent) {}

    override func mouseEntered(with event: NSEvent) {
        if paused { return }
        mouseEnterBlock?()
    }

    override func mouseExited(with event: NSEvent) {
        if paused { return }
        mouseExitBlock?()
    }
}

/// Port of KXStatusMonitorView: the content of the status item (logo and/or the selected
/// CPU / GPU / memory / disk / temperature / fan / network readings).
///
/// Text uses `NSColor.controlTextColor` so the menu bar can tint it (inactive screens, dark mode).
final class MONStatusMonitorView: MONMonitorView2 {
    private var darkModeAdaptiveViews: [NSTextField] = []
    private weak var upSpeedField: NSTextField?
    private weak var downSpeedField: NSTextField?
    private weak var memUsageField: NSTextField?
    private weak var diskUsageField: NSTextField?
    private weak var cpuTempField: NSTextField?
    private weak var cpuFanSpeedField: NSTextField?
    private weak var cpuUsageField: NSTextField?
    private weak var gpuUsageField: NSTextField?
    private var darkModeOn = false
    private var cachedTextColor: NSColor?

    /// Number of items shown (used by the notch warning).
    private(set) var statusNum = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        awakeSetup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        awakeSetup()
    }

    /// Port of -awakeFromNib.
    private func awakeSetup() {
        darkModeOn = Self.systemIsDark()
    }

    private static func systemIsDark() -> Bool {
        let style = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleInterfaceStyle"] as? String
        return style?.caseInsensitiveCompare("dark") == .orderedSame
    }

    // MARK: containers

    private func label(_ text: String, size: CGFloat) -> NSTextField {
        let field = NSTextField.labelWithStringCompat(text)
        field.font = .systemFont(ofSize: size)
        field.textColor = textColor
        return field
    }

    /// Value on top (11 pt) and a caption at the bottom (7 pt), 30 x 22.
    private func twoLineContainer(value: String, caption: String) -> (NSView, NSTextField) {
        let container = NSView()
        let valueField = label(value, size: 11)
        let captionField = label(caption, size: 7)
        container.monAdd(valueField)
        container.monAdd(captionField)
        MONActivate([
            valueField.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            valueField.topAnchor.constraint(equalTo: container.topAnchor, constant: 1),
            captionField.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            captionField.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        darkModeAdaptiveViews.append(valueField)
        darkModeAdaptiveViews.append(captionField)
        return (container, valueField)
    }

    private func logoContainer() -> (NSView, NSSize) {
        let container = NSView()
        let logo = NSImageView()
        let image = NSImage(named: "LOGO_16_black")
        image?.isTemplate = true
        logo.image = image
        container.monAdd(logo)
        MONActivate([
            logo.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            logo.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            logo.widthAnchor.constraint(equalToConstant: 16),
            logo.heightAnchor.constraint(equalToConstant: 16),
        ])
        return (container, NSSize(width: 22, height: 22))
    }

    private func memContainer() -> (NSView, NSSize) {
        let (container, field) = twoLineContainer(value: "100%", caption: "MEM")
        memUsageField = field
        setRamUsed(ramUsed)
        return (container, NSSize(width: 30, height: 22))
    }

    private func diskContainer() -> (NSView, NSSize) {
        let (container, field) = twoLineContainer(value: "0%", caption: "SSD")
        diskUsageField = field
        setDiskUsed(diskUsed)
        return (container, NSSize(width: 30, height: 22))
    }

    private func tempContainer() -> (NSView, NSSize) {
        let (container, field) = twoLineContainer(value: "90C", caption: "SEN")
        cpuTempField = field
        setTemperatureValue(temperatureValue)
        return (container, NSSize(width: 30, height: 22))
    }

    private func rpmContainer() -> (NSView, NSSize) {
        let (container, field) = twoLineContainer(value: "9999", caption: "RPM")
        cpuFanSpeedField = field
        setFanSpeedValue(fanSpeedValue)
        return (container, NSSize(width: 30, height: 22))
    }

    private func cpuContainer() -> (NSView, NSSize) {
        let (container, field) = twoLineContainer(value: "%", caption: "CPU")
        cpuUsageField = field
        setCpuUsed(cpuUsed)
        return (container, NSSize(width: 30, height: 22))
    }

    private func gpuContainer() -> (NSView, NSSize) {
        let (container, field) = twoLineContainer(value: "%", caption: "GPU")
        gpuUsageField = field
        // The original passes cpuUsed here.
        setGpuUsed(cpuUsed)
        return (container, NSSize(width: 30, height: 22))
    }

    private func netContainer() -> (NSView, NSSize) {
        let container = NSView()
        let upIcon = NSImageView()
        let upImage = NSImage(named: "koix_cleaner_status_net_upload_white")
        upImage?.isTemplate = true
        upIcon.image = upImage
        container.monAdd(upIcon)

        let upText = NSTextField.labelWithStringCompat("0")
        upText.attributedStringValue = attrString(fromNetSpeed: 0)
        upText.font = .systemFont(ofSize: 9)
        container.monAdd(upText)

        let downIcon = NSImageView()
        let downImage = NSImage(named: "koix_cleaner_status_net_download_white")
        downImage?.isTemplate = true
        downIcon.image = downImage
        container.monAdd(downIcon)

        let downText = NSTextField.labelWithStringCompat("0")
        downText.attributedStringValue = attrString(fromNetSpeed: 0)
        downText.font = .systemFont(ofSize: 9)
        container.monAdd(downText)

        MONActivate([
            upIcon.leftAnchor.constraint(equalTo: container.leftAnchor),
            upIcon.topAnchor.constraint(equalTo: container.topAnchor, constant: 2.5),
            upText.leftAnchor.constraint(equalTo: upIcon.rightAnchor),
            upText.centerYAnchor.constraint(equalTo: upIcon.centerYAnchor),
            downIcon.leftAnchor.constraint(equalTo: container.leftAnchor),
            downIcon.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -2),
            downText.leftAnchor.constraint(equalTo: downIcon.rightAnchor),
            downText.bottomAnchor.constraint(equalTo: downIcon.bottomAnchor, constant: 1),
        ])
        upText.textColor = textColor
        downText.textColor = textColor
        downSpeedField = downText
        upSpeedField = upText
        setDownSpeed(downSpeed)
        setUpSpeed(upSpeed)
        darkModeAdaptiveViews.append(upText)
        darkModeAdaptiveViews.append(downText)
        return (container, NSSize(width: 40, height: 22))
    }

    // MARK: colors

    private var textColor: NSColor {
        if cachedTextColor == nil { updateTextColor() }
        return cachedTextColor ?? .controlTextColor
    }

    private func updateTextColor() { cachedTextColor = .controlTextColor }

    private func updateAllTextColors() {
        updateTextColor()
        let color = textColor
        for field in darkModeAdaptiveViews {
            field.textColor = color
            field.needsDisplay = true
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { updateAllTextColors() }
    }

    override func updateTrackingAreas() {
        for area in trackingAreas { removeTrackingArea(area) }
        var rect = bounds
        rect.size.height += 1
        addTrackingArea(NSTrackingArea(rect: rect, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways],
                                       owner: self, userInfo: nil))
    }

    // MARK: values

    func setRamUsed(_ value: Double) {
        ramUsed = value
        memUsageField?.stringValue = "\(Int((value * 100).rounded()))%"
    }

    func setDiskUsed(_ value: Double) {
        diskUsed = value
        DispatchQueue.main.async {
            self.diskUsageField?.stringValue = "\(Int((value * 100).rounded()))%"
        }
    }

    func setCpuUsed(_ value: Double) {
        DispatchQueue.main.async {
            self.cpuUsageField?.stringValue = "\(Int((value * 100).rounded()))%"
        }
    }

    func setGpuUsed(_ value: Double) {
        DispatchQueue.main.async {
            self.gpuUsageField?.stringValue = "\(Int((value * 100).rounded()))%"
        }
    }

    private func attrString(fromNetSpeed value: Float) -> NSAttributedString {
        let oneMB: Float = 1024
        let shown: Float
        let unit: String
        if value > 1000 {
            shown = value / oneMB
            unit = " M/s"
        } else {
            shown = value
            unit = " K/s"
        }
        let text = shown > 100 ? "\(Int(shown))\(unit)" : String(format: "%.1f%@", shown, unit)
        let result = NSMutableAttributedString(string: text)
        let ns = text as NSString
        result.addAttribute(.font, value: NSFont.systemFont(ofSize: 8), range: NSRange(location: ns.length - 3, length: 3))
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        result.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: ns.length))
        return result
    }

    func setUpSpeed(_ value: Float) {
        upSpeed = value
        upSpeedField?.attributedStringValue = attrString(fromNetSpeed: value / 1000)
        upSpeedField?.textColor = textColor
    }

    func setDownSpeed(_ value: Float) {
        downSpeed = value
        downSpeedField?.attributedStringValue = attrString(fromNetSpeed: value / 1000)
        downSpeedField?.textColor = textColor
    }

    func setTemperatureValue(_ value: Double) {
        temperatureValue = value
        cpuTempField?.stringValue = "\(Int(value))°C"
    }

    func setFanSpeedValue(_ value: Float) {
        fanSpeedValue = value
        cpuFanSpeedField?.stringValue = "\(Int(value))"
    }

    // MARK: layout

    /// Rebuilds the status item content for the KXStatusType bit mask.
    func setStatusType(_ type: Int) {
        NSLog("[KoiXMonitor] setStatusType 0x%lx", type)
        subviews.forEach { $0.removeFromSuperview() }
        darkModeAdaptiveViews.removeAll()

        var containers: [(NSView, NSSize)] = []
        statusNum = 0
        var showOne = false
        if type & KXStatusType.logo != 0 { containers.append(logoContainer()); showOne = true }
        if type & KXStatusType.cpu != 0 { containers.append(cpuContainer()); showOne = true }
        if type & KXStatusType.gpu != 0 { containers.append(gpuContainer()); showOne = true }
        if type & KXStatusType.mem != 0 { containers.append(memContainer()); showOne = true }
        if type & KXStatusType.disk != 0 { containers.append(diskContainer()); showOne = true }
        if type & KXStatusType.temperature != 0 { containers.append(tempContainer()); showOne = true }
        if type & KXStatusType.fan != 0 { containers.append(rpmContainer()); showOne = true }
        if type & KXStatusType.net != 0 { containers.append(netContainer()); showOne = true }
        statusNum = containers.count
        if !showOne { containers.append(logoContainer()) }

        for (index, item) in containers.enumerated() {
            let (container, size) = item
            if index == 0 {
                monAdd(container)
                var list = [
                    container.centerYAnchor.constraint(equalTo: centerYAnchor),
                    container.heightAnchor.constraint(equalToConstant: size.height),
                    container.widthAnchor.constraint(equalToConstant: size.width),
                ]
                if containers.count == 1 {
                    list.append(container.leftAnchor.constraint(equalTo: leftAnchor, constant: 2))
                    list.append(container.rightAnchor.constraint(equalTo: rightAnchor, constant: -2))
                } else {
                    list.append(container.leftAnchor.constraint(equalTo: leftAnchor))
                }
                MONActivate(list)
                continue
            }
            let previous = containers[index - 1].0
            let divider = dividerImageView()
            monAdd(divider)
            MONActivate([
                divider.leftAnchor.constraint(equalTo: previous.rightAnchor, constant: 3),
                divider.centerYAnchor.constraint(equalTo: centerYAnchor),
                divider.widthAnchor.constraint(equalToConstant: 1),
                divider.heightAnchor.constraint(equalToConstant: 16),
            ])
            monAdd(container)
            var list = [
                container.centerYAnchor.constraint(equalTo: centerYAnchor),
                container.leftAnchor.constraint(equalTo: divider.rightAnchor, constant: 3),
                container.heightAnchor.constraint(equalToConstant: size.height),
            ]
            if index == containers.count - 1 {
                list.append(container.rightAnchor.constraint(equalTo: rightAnchor))
                list.append(container.widthAnchor.constraint(equalToConstant: size.width + 2))
            } else {
                list.append(container.widthAnchor.constraint(equalToConstant: size.width))
            }
            MONActivate(list)
        }
        // The constraints above define the width; give the frame the same width so the
        // variable-length status item follows it.
        let widths = containers.reduce(CGFloat(0)) { $0 + $1.1.width }
        let total = containers.count == 1 ? widths + 4 : widths + CGFloat(containers.count - 1) * 7 + 2
        setFrameSize(NSSize(width: total, height: 22))
        updateAllTextColors()
    }

    private func dividerImageView() -> NSImageView {
        let imageView = NSImageView()
        let image = NSImage(named: "status_divider")
        image?.isTemplate = true
        imageView.image = image
        return imageView
    }

    func onDarkModeChange() {
        if KXCommonHelper.isMacOS11() { return }
        darkModeOn = Self.systemIsDark()
        updateAllTextColors()
    }
}
