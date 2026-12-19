// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import QuartzCore

/// Port of QMUICommon `QMProgressViewType`.
enum QMProgressViewType {
    case normal
    case gradiant
}

/// Port of `QMProgressView`: capsule progress bar built from layers. The fill (solid or a
/// 0x64DFA7→0x00D899 gradient) is revealed by a sliding mask layer, animated over
/// `animationTime`. Size the view before creating it: layers are laid out once, at init.
class QMProgressView: NSView {
    private var maskLayer = CALayer()
    private var fillLayer = CALayer()
    private var backLayer = CALayer()
    private var progressViewType: QMProgressViewType = .gradiant

    var backColor: NSColor? = NSColor(hex: 0x7F7F7F, alpha: 0.13) {
        didSet { backLayer.backgroundColor = backColor?.cgColor }
    }
    var fillColor: NSColor? = NSColor(hex: 0x7BCF8C) {
        didSet { fillLayer.backgroundColor = fillColor?.cgColor }
    }
    var borderColor: NSColor? {
        didSet { backLayer.borderColor = borderColor?.cgColor }
    }

    private(set) var storedValue: Float = 0
    var maxValue: Float = 1
    var minValue: Float = 0
    /// Corner radius of the capsule (defaults to half the height).
    var border: CGFloat = 0 {
        didSet {
            fillLayer.cornerRadius = border
            backLayer.cornerRadius = border
            maskLayer.cornerRadius = border
        }
    }
    var animation = true
    var animationTime: CGFloat = 0.2
    var actionEnd = true

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupView()
    }

    init(frame frameRect: NSRect, progressViewType: QMProgressViewType) {
        self.progressViewType = progressViewType
        super.init(frame: frameRect)
        setupView()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupView()
    }

    func setupView() {
        wantsLayer = true
        let layerRect = bounds
        let back = CALayer()
        back.frame = layerRect
        back.borderColor = backColor?.cgColor
        back.borderWidth = 0
        back.backgroundColor = backColor?.cgColor
        back.cornerRadius = layerRect.height / 2
        backLayer = back

        fillLayer = progressViewType == .normal ? getFillLayer(layerRect) : getGradientFillLayer(layerRect)
        back.addSublayer(fillLayer)

        let mask = CALayer()
        mask.backgroundColor = fillColor?.cgColor
        mask.cornerRadius = layerRect.height / 2
        var rect = layerRect
        rect.size.width = 0
        mask.frame = rect
        maskLayer = mask
        fillLayer.mask = mask

        border = layerRect.height / 2
        actionEnd = true
        layer = back
    }

    private func getGradientFillLayer(_ layerRect: NSRect) -> CALayer {
        let fill = CAGradientLayer()
        fill.frame = layerRect
        fill.colors = [NSColor(hex: 0x64DFA7).cgColor, NSColor(hex: 0x00D899).cgColor]
        fill.startPoint = .zero
        fill.endPoint = CGPoint(x: 1, y: 1)
        fill.cornerRadius = layerRect.height / 2
        return fill
    }

    func getFillLayer(_ layerRect: NSRect) -> CALayer {
        let fill = CALayer()
        fill.frame = layerRect
        fill.backgroundColor = fillColor?.cgColor
        fill.cornerRadius = layerRect.height / 2
        return fill
    }

    /// Progress in `minValue...maxValue`. Changes smaller than 2% are ignored; 0 resets
    /// without animation.
    var value: Float {
        get { storedValue }
        set { setValue(newValue) }
    }

    private func setValue(_ newValue: Float) {
        if storedValue == newValue || abs(storedValue - newValue) < 0.02 * (maxValue - minValue) || newValue.isNaN {
            return
        }
        storedValue = newValue
        var rect = bounds
        rect.origin.x = rect.width * CGFloat(storedValue - (maxValue - minValue))

        if !actionEnd || newValue == 0 { maskLayer.removeAllAnimations() }
        actionEnd = false
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in self?.actionEnd = true }
        CATransaction.setAnimationDuration(CFTimeInterval(animationTime))
        CATransaction.setDisableActions(storedValue < 0.01 ? true : !animation)
        maskLayer.frame = rect
        CATransaction.commit()
    }
}
