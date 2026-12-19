// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

final class MONMemoryItem: NSObject {
    var icon: NSImage?
    var name: String?
    var pid: pid_t = 0
    var memorySize: UInt64 = 0
}

@MainActor
protocol MONKillProcessDelegate: AnyObject {
    func killProcess(_ sender: NSView?)
}

private final class MONMessageViewController: NSViewController {
    private var messageLabel: NSTextField!

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 250, height: 27))
        messageLabel = KXViewHelper.createNormalLabel(12, fontColor: KXAppThemeHelper.getTipsTextColor())
        view.monAdd(messageLabel)
        messageLabel.stringValue = MONL("关闭将直接退出程序，请先保存重要数据")
        MONActivate([
            messageLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            messageLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
    }
}

/// A process row: icon, name, a soft bar proportional to its memory, and a "关闭" button on hover.
final class MONMemoryCellView: NSTableCellView {
    var progress: Double = 0
    var cellRow = 0
    weak var outlineView: NSOutlineView?
    weak var killDelegate: MONKillProcessDelegate?

    let memoryField: NSTextField
    let procField: NSTextField
    let procImageView: NSImageView
    private let closeContainer = NSView()
    private let closeImageView: KXSymbolView
    private var trackingArea: NSTrackingArea?
    private var bubble: KXPopupBubble?
    // Also read by the nonisolated deinit, after the last reference is gone.
    nonisolated(unsafe) private var observers: [NSObjectProtocol] = []

    override init(frame frameRect: NSRect) {
        procImageView = KXViewHelper.createNormalImageView()
        procField = NSTextField(labelWithString: "")
        procField.font = .systemFont(ofSize: 12.5)
        procField.textColor = .labelColor
        memoryField = NSTextField(labelWithString: "")
        memoryField.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        memoryField.textColor = .secondaryLabelColor
        closeImageView = KXSymbolView("exclamationmark.circle", size: 12, color: .tertiaryLabelColor)
        super.init(frame: frameRect)
        setupMemoryViews()
        setupCloseInfoViews()

        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: HelperConst.killProcessAtMonitor, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.showCloseInfo(false, event: nil) }
            },
            center.addObserver(forName: HelperConst.closeInfoBubbleDidShow, object: nil, queue: .main) { [weak self] note in
                let sender = (note.object as? MONMemoryCellView).map(ObjectIdentifier.init)
                MainActor.assumeIsolated {
                    guard let self, sender != ObjectIdentifier(self) else { return }
                    self.showCloseInfo(false, event: nil)
                }
            },
            center.addObserver(forName: HelperConst.cleanViewWillDisappear, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.showCloseInfo(false, event: nil) }
            },
        ]
    }

    convenience init() { self.init(frame: .zero) }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }

    private func setupMemoryViews() {
        procField.lineBreakMode = .byTruncatingTail
        procField.preferredMaxLayoutWidth = 188
        monAdd(procImageView)
        monAdd(procField)
        monAdd(memoryField)
        MONActivate([
            procImageView.widthAnchor.constraint(equalToConstant: 18),
            procImageView.heightAnchor.constraint(equalToConstant: 18),
            procImageView.leftAnchor.constraint(equalTo: leftAnchor, constant: 18),
            procImageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            procField.centerYAnchor.constraint(equalTo: centerYAnchor),
            procField.leftAnchor.constraint(equalTo: procImageView.rightAnchor, constant: 10),
            procField.rightAnchor.constraint(lessThanOrEqualTo: memoryField.leftAnchor, constant: -12),
            memoryField.centerYAnchor.constraint(equalTo: centerYAnchor),
            memoryField.rightAnchor.constraint(equalTo: rightAnchor, constant: -20),
        ])
    }

    private func setupCloseInfoViews() {
        monAdd(closeContainer)
        closeContainer.isHidden = true
        let closeButton = KXTextLinkButton(MONL("关闭"), target: self, action: #selector(closeProcess(_:)))
        closeContainer.monAdd(closeButton)
        closeContainer.monAdd(closeImageView)
        MONActivate([
            closeContainer.heightAnchor.constraint(equalToConstant: 16),
            closeContainer.centerYAnchor.constraint(equalTo: centerYAnchor),
            closeContainer.rightAnchor.constraint(equalTo: rightAnchor, constant: -20),
            closeContainer.leftAnchor.constraint(equalTo: closeButton.leftAnchor),
            closeImageView.centerYAnchor.constraint(equalTo: closeButton.centerYAnchor),
            closeImageView.rightAnchor.constraint(equalTo: closeContainer.rightAnchor),
            closeButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            closeButton.rightAnchor.constraint(equalTo: closeImageView.leftAnchor, constant: -5),
        ])
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func updateView(_ item: MONMemoryItem) { showCloseInfo(false, event: nil) }

    @objc private func closeProcess(_ sender: NSButton) {
        killDelegate?.killProcess(sender)
    }

    override func draw(_ dirtyRect: NSRect) {
        let track = bounds.insetBy(dx: 10, dy: 2)
        guard progress > 0 else { return }
        var bar = track
        bar.size.width = max(track.height, track.width * CGFloat(min(1, progress)))
        NSColor.labelColor.withAlphaComponent(0.05).setFill()
        NSBezierPath(roundedRect: bar, xRadius: 7, yRadius: 7).fill()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if trackingArea == nil {
            trackingArea = NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways, .mouseEnteredAndExited, .mouseMoved],
                                          owner: self, userInfo: nil)
        }
        if let trackingArea, !trackingAreas.contains(trackingArea) { addTrackingArea(trackingArea) }
    }

    override func mouseEntered(with event: NSEvent) { showCloseInfo(true, event: event) }
    override func mouseExited(with event: NSEvent) { showCloseInfo(false, event: event) }
    override func mouseMoved(with event: NSEvent) { showCloseInfo(true, event: event) }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil { showCloseInfo(false, event: nil) }
    }

    private func showCloseInfo(_ show: Bool, event: NSEvent?) {
        if show, let event {
            let local = convert(event.locationInWindow, from: nil)
            guard local.y > 4, local.y < frame.size.height - 4 else { return }
            closeContainer.isHidden = false
            memoryField.isHidden = true
            let offset: CGFloat = 20 + 10
            if local.x > bounds.size.width - closeContainer.bounds.size.width - offset {
                showBubble()
            } else {
                dismissCloseProcessBubble(show)
            }
        } else {
            closeContainer.isHidden = true
            memoryField.isHidden = false
            dismissCloseProcessBubble(show)
        }
    }

    private func dismissCloseProcessBubble(_ show: Bool) {
        guard let bubble else { return }
        bubble.dismiss()
        if !show { self.bubble = nil }
    }

    private func showBubble() {
        NotificationCenter.default.post(name: HelperConst.closeInfoBubbleDidShow, object: self)
        if let bubble, bubble.isVisible() { return }
        let bubble = setupBubble()
        bubble.distance = 30
        if bubble.isVisible() && !bubble.attachedToParentWindow { return }
        guard let window = closeImageView.window, let contentView = window.contentView else { return }
        let center = NSPoint(x: closeImageView.frame.origin.x + closeImageView.frame.size.width / 2,
                             y: closeImageView.frame.origin.y)
        let point = contentView.convert(center, from: closeContainer)
        bubble.showToPoint(point, ofWindow: window)
    }

    private func setupBubble() -> KXPopupBubble {
        if let bubble { return bubble }
        let bubble = KXPopupBubble()
        bubble.distance = 30
        bubble.keyWindow = true
        bubble.draggable = false
        bubble.cornerRadius = 4
        bubble.arrowHeight = 6
        bubble.arrowWidth = 10
        bubble.borderColor = .clear
        bubble.backgroudColor = KXAppThemeHelper.getTipsViewBgColor()
        bubble.arrowDistance = 20
        bubble.direction = .topRight
        bubble.animation = false
        bubble.contentView = MONMessageViewController().view
        self.bubble = bubble
        return bubble
    }
}
