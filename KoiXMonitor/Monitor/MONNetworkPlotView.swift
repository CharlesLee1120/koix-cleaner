// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import QuartzCore

/// Port of KXValueHistory: a bounded list of (value, date) samples. Observers are told about
/// each insertion (the original used KVO on "items").
final class MONValueHistory {
    struct Item {
        let value: Double
        let date: Date
    }

    private(set) var items: [Item] = []
    private let capacity: Int
    private var observers: [UUID: (Double) -> Void] = [:]

    init(capacity: Int) {
        self.capacity = capacity
        items.reserveCapacity(capacity)
    }

    func feed(_ value: Double) {
        items.append(Item(value: value, date: Date()))
        for observer in observers.values { observer(value) }
        if items.count >= capacity { items.removeFirst() }
    }

    func clear() { items.removeAll() }

    var valueArray: [Double] { items.map(\.value) }

    var lastValue: Double? { items.last?.value }

    @discardableResult
    func addObserver(_ block: @escaping (Double) -> Void) -> UUID {
        let token = UUID()
        observers[token] = block
        return token
    }

    func removeObserver(_ token: UUID) { observers[token] = nil }
}

typealias MONPointType = UInt64

/// Port of KXNetworkPlotView: an area chart of the last 32 network speed samples. The inner
/// content view is 31/30 wide and offset left so each new point slides in.
final class MONNetworkPlotView: NSView {
    private let contentView: MONNetworkPlotContentView
    /// Called when `maxValue` changes (the original used KVO).
    var onMaxValueChanged: (() -> Void)?

    override init(frame frameRect: NSRect) {
        var frame = NSRect(origin: .zero, size: frameRect.size)
        frame.size.width = frame.size.width / 30 * 31
        contentView = MONNetworkPlotContentView(frame: frame)
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
        contentView.onMaxValueChanged = { [weak self] in self?.onMaxValueChanged?() }
        addSubview(contentView)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        var frame = bounds
        let dx = frame.size.width / 30
        frame.origin.x -= dx
        frame.size.width += dx
        contentView.frame = frame
    }

    var maxValue: MONPointType { contentView.maxValue }
    var displayMax: MONPointType {
        get { contentView.displayMax }
        set { contentView.displayMax = newValue }
    }
    var upsideDown: Bool {
        get { contentView.upsideDown }
        set { contentView.upsideDown = newValue }
    }
    var maxCount: Int {
        get { contentView.maxCount }
        set { contentView.maxCount = newValue }
    }

    func replaceData(withHistory history: [Double]) { contentView.replaceData(withHistory: history.map { MONPointType(max(0, $0)) }) }
    func feed(_ value: MONPointType) { contentView.feed(value) }
}

private final class MONNetworkPlotContentView: NSView {
    /// Lowest axis maximum (50 KB).
    private static let networkMinMaxValue: MONPointType = 50 * 1024

    var maxCount = 32
    var upsideDown = false { didSet { needsDisplay = true } }
    var baseY: CGFloat = 5
    var startAlpha: CGFloat = 0.1
    var endAlpha: CGFloat = 0.05
    private(set) var maxValue: MONPointType = 1 {
        didSet { if oldValue != maxValue { onMaxValueChanged?() } }
    }
    var onMaxValueChanged: (() -> Void)?
    private var points: [MONPointType] = []

    private var _displayMax: MONPointType = 1
    var displayMax: MONPointType {
        get { _displayMax }
        set {
            if _displayMax == newValue { return }
            _displayMax = newValue < Self.networkMinMaxValue ? Self.networkMinMaxValue : newValue
            needsDisplay = true
        }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func replaceData(withHistory history: [MONPointType]) {
        points = history.count > maxCount ? Array(history.suffix(maxCount)) : history
        maxValue = points.max() ?? 1
        needsDisplay = true
    }

    func feed(_ value: MONPointType) {
        points.append(value)
        if value > maxValue {
            maxValue = value
            displayMax = value
        }
        if points.count > maxCount {
            let removed = points.removeFirst()
            if removed >= maxValue {
                var newMax = points.max() ?? 1
                if newMax == 0 { newMax = 1 }
                maxValue = newMax
                if removed >= _displayMax { displayMax = maxValue }
            }
        }
        needsDisplay = true

        CATransaction.begin()
        let dx = bounds.width / CGFloat(maxCount - 1)
        let anim = CABasicAnimation(keyPath: "transform.translation.x")
        anim.fromValue = dx
        anim.toValue = 0
        layer?.add(anim, forKey: "offset")
        CATransaction.commit()
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard points.count >= 2, let ctx = NSGraphicsContext.current?.cgContext else { return }
        var maxValue = CGFloat(_displayMax)
        if maxValue == 0 { maxValue = 1 }
        let height = bounds.height
        let heightRef = height - baseY - 1
        let hSpacing = bounds.width / CGFloat(maxCount - 1)

        ctx.saveGState()
        if upsideDown { ctx.concatenate(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: height)) }
        ctx.setLineWidth(1)
        let path = CGMutablePath()
        let strokeHex = upsideDown ? 0x06D99A : 0x1A83F7
        let fillHex = upsideDown ? 0x65FFD2 : 0x50A8FF

        var x = bounds.width - CGFloat(points.count - 1) * hSpacing
        let y = baseY + CGFloat(points[0]) / maxValue * heightRef
        ctx.setStrokeColor(NSColor(hex: strokeHex).cgColor)
        let startX = x
        path.move(to: CGPoint(x: x, y: y))
        for index in 1..<points.count {
            x += hSpacing
            path.addLine(to: CGPoint(x: x, y: CGFloat(points[index]) / maxValue * heightRef + baseY))
        }
        ctx.addPath(path)
        ctx.setLineWidth(2)
        ctx.strokePath()

        path.addLine(to: CGPoint(x: bounds.width, y: 0))
        path.addLine(to: CGPoint(x: startX, y: 0))
        path.closeSubpath()

        let gradient = NSGradient(colors: [NSColor(hex: fillHex, alpha: 0.35), NSColor(hex: fillHex, alpha: 0.35)])
        ctx.addPath(path)
        ctx.saveGState()
        ctx.clip()
        gradient?.draw(in: bounds, angle: 90)
        ctx.restoreGState()
        ctx.restoreGState()
    }
}
