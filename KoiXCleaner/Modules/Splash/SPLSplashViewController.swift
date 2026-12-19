// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of KXSplashViewController: hosts the two guide pages, arrows and the page dots.
final class SPLSplashViewController: NSViewController, SPLPageControlDelegate {
    private enum SplashType: Int {
        case menubar = 0
        case mainApp = 1
    }

    private var menubarViewController: SPLSplashMenuBarViewController!
    private var mainAppViewController: SPLSplashMainAppViewController!
    private var curSplashType: SplashType = .menubar
    private var leftArrowButton: NSButton!
    private var rightArrowButton: NSButton!
    private var pageControl: SPLPageControl!

    override func loadView() {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 780, height: 482))
        view.wantsLayer = true
        self.view = view
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupPageControl()
        setupChildViewControllers()
        setupArrowButtons()
    }

    override func viewWillLayout() {
        super.viewWillLayout()
        view.wantsLayer = true
        view.layer?.backgroundColor = (NSApp.effectiveAppearance.kxIsDark
            ? NSColor(hex: 0x242633, alpha: 0.2) : NSColor.white).cgColor
    }

    private func setupChildViewControllers() {
        menubarViewController = SPLSplashMenuBarViewController()
        addChild(menubarViewController)
        view.addSubview(menubarViewController.view)
        // Transitions need frames, not constraints (see original note).
        menubarViewController.view.frame = NSRect(x: 100, y: 50, width: 580, height: 432)
        curSplashType = .menubar

        mainAppViewController = SPLSplashMainAppViewController()
        addChild(mainAppViewController)
    }

    private func setupArrowButtons() {
        let left = KXViewHelper.createNormalButton()
        leftArrowButton = left
        view.addSubview(left)
        left.setButtonType(.momentaryChange)
        left.bezelStyle = .recessed
        left.focusRingType = .none
        left.isBordered = false
        left.title = ""
        left.image = NSImage(named: "splash_left_arrow")
        left.alternateImage = NSImage(named: "splash_left_arrow")
        left.target = self
        left.action = #selector(onLeftButtonClick)

        let right = KXViewHelper.createNormalButton()
        rightArrowButton = right
        right.imagePosition = .imageOnly
        view.addSubview(right)
        right.image = NSImage(named: "splash_right_arrow")
        right.alternateImage = NSImage(named: "splash_right_arrow")
        right.target = self
        right.action = #selector(onRightButtonClick)

        left.translatesAutoresizingMaskIntoConstraints = false
        right.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            left.heightAnchor.constraint(equalToConstant: 28),
            left.widthAnchor.constraint(equalToConstant: 28),
            left.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            left.leftAnchor.constraint(equalTo: view.leftAnchor, constant: 28),
            right.heightAnchor.constraint(equalToConstant: 28),
            right.widthAnchor.constraint(equalToConstant: 28),
            right.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            right.rightAnchor.constraint(equalTo: view.rightAnchor, constant: -28),
        ])
    }

    private func setupPageControl() {
        let frame = view.frame
        let control = SPLPageControl(frame: .zero)
        pageControl = control
        control.focusRingType = .none
        control.delegate = self
        control.numberOfPages = 2
        control.indicatorDiameterSize = 10
        control.indicatorMargin = 12
        control.currentPage = 0
        control.setDrawingBlock { frame, _, isSelected, _ in
            NSColor.white.set()
            NSBezierPath(ovalIn: frame).fill()
            (isSelected ? NSColor(hex: 0xF19A3B) : NSColor(hex: 0xEBEBEB)).set()
            NSBezierPath(ovalIn: frame).fill()
        }
        view.addSubview(control)
        let size = control.intrinsicContentSize
        control.frame = NSRect(x: (frame.size.width - size.width) / 2, y: 27, width: size.width, height: size.height)
    }

    func pageControl(_ pageControl: SPLPageControl, didSelectPageAt index: Int) {
        if index == curSplashType.rawValue { return }
        pageChange()
    }

    private func pageChange() {
        switch curSplashType {
        case .mainApp: page2ToPage1()
        case .menubar: page1ToPage2()
        }
    }

    private func page1ToPage2() {
        disableTransitionButton()
        pageControl.currentPage = 1
        transition(from: menubarViewController, to: mainAppViewController, options: .slideForward) { [weak self] in
            MainActor.assumeIsolated {
                self?.curSplashType = .mainApp
                self?.enableTransitionButton()
            }
        }
    }

    private func page2ToPage1() {
        disableTransitionButton()
        pageControl.currentPage = 0
        transition(from: mainAppViewController, to: menubarViewController, options: .slideBackward) { [weak self] in
            MainActor.assumeIsolated {
                self?.curSplashType = .menubar
                self?.enableTransitionButton()
            }
        }
    }

    @objc private func onRightButtonClick() {
        if curSplashType == .mainApp { return }
        pageChange()
    }

    @objc private func onLeftButtonClick() {
        if curSplashType == .menubar { return }
        pageChange()
    }

    private func enableTransitionButton() {
        rightArrowButton.isEnabled = true
        leftArrowButton.isEnabled = true
    }

    private func disableTransitionButton() {
        rightArrowButton.isEnabled = false
        leftArrowButton.isEnabled = false
    }
}

/// Port of KXSplashMenuBarViewController: status bar page with the cross-fading screenshots.
final class SPLSplashMenuBarViewController: NSViewController {
    private var cleanAndReleaseView: NSImageView!
    private var systemFunctionView: NSImageView!
    private var timer: Timer?
    private let animationDuration: TimeInterval = 0.6
    private let timerInterval: TimeInterval = 3

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 780, height: 432))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupMenubarView()
        cleanAndReleaseView = setupPage("splash_clean_release", alpha: 1)
        systemFunctionView = setupPage("splash_system_func", alpha: 0)
        setupTitleView()
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        timer?.invalidate()
        let timer = Timer.scheduledTimer(timeInterval: timerInterval, target: self, selector: #selector(onTimerAction),
                                         userInfo: nil, repeats: true)
        timer.fireDate = Date(timeIntervalSinceNow: timerInterval - animationDuration * 2)
        self.timer = timer
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        timer?.invalidate()
        timer = nil
    }

    private func setupMenubarView() {
        let menubar = KXViewHelper.createNormalImageView()
        view.addSubview(menubar)
        menubar.image = NSImage(named: "splash_menu_bar")
        menubar.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            menubar.widthAnchor.constraint(equalToConstant: 262),
            menubar.heightAnchor.constraint(equalToConstant: 21),
            menubar.topAnchor.constraint(equalTo: view.topAnchor, constant: 29),
            menubar.centerXAnchor.constraint(equalTo: view.centerXAnchor, constant: 3),
        ])
    }

    private func setupPage(_ imageName: String, alpha: CGFloat) -> NSImageView {
        let page = KXViewHelper.createNormalImageView()
        view.addSubview(page)
        page.image = NSImage(named: imageName)
        page.alphaValue = alpha

        let cleanTab = KXViewHelper.createNormalLabel(9, fontColor: NSColor(hex: 0x515151))
        KXAppThemeHelper.setTitleColorForTextField(cleanTab)
        page.addSubview(cleanTab)
        cleanTab.stringValue = KXL("清理释放", "Main")

        let systemTab = KXViewHelper.createNormalLabel(9, fontColor: NSColor(hex: 0x515151))
        KXAppThemeHelper.setTitleColorForTextField(systemTab)
        page.addSubview(systemTab)
        systemTab.stringValue = KXL("系统功能", "Main")

        for sub in [page, cleanTab, systemTab] as [NSView] { sub.translatesAutoresizingMaskIntoConstraints = false }
        NSLayoutConstraint.activate([
            page.widthAnchor.constraint(equalToConstant: 262),
            page.heightAnchor.constraint(equalToConstant: 364),
            page.topAnchor.constraint(equalTo: view.topAnchor, constant: 29),
            page.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            cleanTab.leftAnchor.constraint(equalTo: page.leftAnchor, constant: 39),
            cleanTab.topAnchor.constraint(equalTo: page.topAnchor, constant: 39),
            systemTab.leftAnchor.constraint(equalTo: page.leftAnchor, constant: 103),
            systemTab.topAnchor.constraint(equalTo: page.topAnchor, constant: 39),
        ])
        return page
    }

    private func setupTitleView() {
        let title = KXViewHelper.createNormalLabel(24, fontColor: NSColor(hex: 0x515151), fonttype: .regular)
        KXAppThemeHelper.setTitleColorForTextField(title)
        view.addSubview(title)
        title.stringValue = KXL("查看网速，快捷清理", "Main")

        let desc = KXViewHelper.createNormalLabel(14, fontColor: NSColor(hex: 0x7E7E7E), fonttype: .regular)
        view.addSubview(desc)
        desc.stringValue = KXL("方便查看实时状态指标，轻轻一点，快速清理垃圾释放内存", "Main")

        title.translatesAutoresizingMaskIntoConstraints = false
        desc.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            title.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            title.topAnchor.constraint(equalTo: view.topAnchor, constant: 360),
            desc.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            desc.topAnchor.constraint(equalTo: view.topAnchor, constant: 401),
        ])
    }

    @objc private func onTimerAction() {
        let (fadeOut, fadeIn): (NSView, NSView) = cleanAndReleaseView.alphaValue == 0
            ? (systemFunctionView, cleanAndReleaseView) : (cleanAndReleaseView, systemFunctionView)
        let duration = animationDuration
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = duration
            fadeOut.animator().alphaValue = 0
        }, completionHandler: {
            MainActor.assumeIsolated {
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = duration
                    fadeIn.animator().alphaValue = 1
                })
            }
        })
    }
}

/// Port of KXSplashMainAppViewController: main app page with the "立即体验" button.
final class SPLSplashMainAppViewController: NSViewController {
    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 780, height: 432))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let pageImage = NSImageView()
        view.addSubview(pageImage)
        pageImage.image = NSImage(named: "splash_main_page")

        let title = KXViewHelper.createNormalLabel(24, fontColor: NSColor(hex: 0x515151), fonttype: .regular)
        KXAppThemeHelper.setTitleColorForTextField(title)
        view.addSubview(title)
        title.stringValue = KXL("多维扫描，深度清理", "Main")

        let desc = KXViewHelper.createNormalLabel(14, fontColor: NSColor(hex: 0x7E7E7E), fonttype: .regular)
        view.addSubview(desc)
        desc.stringValue = KXL("全方位深度分析系统，揪出占用磁盘元凶，彻底卸载软件", "Main")

        let button = KXRectangleButton()
        view.addSubview(button)
        button.target = self
        button.action = #selector(onClickButton)
        button.title = KXL("立即体验", "Main")
        button.font = .systemFont(ofSize: 18)

        for sub in [pageImage, title, desc, button] as [NSView] { sub.translatesAutoresizingMaskIntoConstraints = false }
        NSLayoutConstraint.activate([
            pageImage.widthAnchor.constraint(equalToConstant: 424),
            pageImage.heightAnchor.constraint(equalToConstant: 302),
            pageImage.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            pageImage.topAnchor.constraint(equalTo: view.topAnchor, constant: 28),
            title.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            title.topAnchor.constraint(equalTo: view.topAnchor, constant: 305),
            desc.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            desc.topAnchor.constraint(equalTo: view.topAnchor, constant: 346),
            button.widthAnchor.constraint(equalToConstant: 140),
            button.heightAnchor.constraint(equalToConstant: 40),
            button.topAnchor.constraint(equalTo: view.topAnchor, constant: 383),
            button.centerXAnchor.constraint(equalTo: view.centerXAnchor),
        ])
    }

    @objc private func onClickButton() {
        (view.window?.windowController as? SPLSplashWindowController)?.finish()
    }
}
