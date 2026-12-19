// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import QuartzCore

/// Port of KXUICommon `KXBigLoadingView`: 40-frame "loading_N" image animation at 25 fps.
/// Call `invalidate()` when done (the timer retains the view).
class KXBigLoadingView: NSImageView {
    private static let maxFrameCount = 40
    private var aniTimer: Timer?
    private var aniArray: [NSImage] = []
    private var curAniIndex = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        initView()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        initView()
    }

    private static func frameImage(_ index: Int) -> NSImage {
        NSImage(named: "loading_\(index)") ?? NSImage()
    }

    private func initAniArray() {
        var images: [NSImage] = []
        for i in 0..<13 { images.append(Self.frameImage(i)) }
        let image13 = Self.frameImage(13)
        for _ in 13..<19 { images.append(image13) }
        for i in 19..<34 { images.append(Self.frameImage(i)) }
        let image0 = images[0]
        for _ in 34..<40 { images.append(image0) }
        aniArray = images
    }

    private func initView() {
        curAniIndex = 0
        initAniArray()
        let timer = Timer(timeInterval: 0.04, target: self, selector: #selector(changeFrame), userInfo: nil, repeats: true)
        RunLoop.current.add(timer, forMode: .common)
        aniTimer = timer
    }

    @objc private func changeFrame() {
        image = aniArray[curAniIndex]
        curAniIndex += 1
        if curAniIndex >= Self.maxFrameCount { curAniIndex = 0 }
    }

    func invalidate() {
        aniTimer?.invalidate()
        aniTimer = nil
    }
}

/// Port of `KXLoadingView`: the small spinning "loading" image.
class KXLoadingView: NSView {
    private(set) var backLayer = CALayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setLayerImage()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setLayerImage()
    }

    private func setLayerImage() {
        layer = CALayer()
        wantsLayer = true
        backLayer.frame = bounds
        layer?.addSublayer(backLayer)
        backLayer.contents = NSImage(named: "loading")
    }

    func startAnimation() {
        isHidden = false
        let animation = CABasicAnimation(keyPath: "transform.rotation.z")
        animation.fromValue = 2 * Double.pi
        animation.toValue = 0
        animation.duration = 1
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        backLayer.add(animation, forKey: "loading")
    }

    func stopAnimation() {
        isHidden = true
        backLayer.removeAllAnimations()
    }
}
