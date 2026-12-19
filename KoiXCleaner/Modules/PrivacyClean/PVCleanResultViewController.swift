// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of PrivacyCleanResultViewController.
final class PVCleanResultViewController: KXBaseViewController {
    var cleanNum = 0

    private let scanProgressCircleView = NSImageView()
    private let cleanTitleLabel = KXViewHelper.createNormalLabel(32, fontColor: KXAppThemeHelper.getTitleColor())
    private let cleanSubTitleLabel = KXViewHelper.createNormalLabel(14, fontColor: NSColor(hex: 0x515151))

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 780, height: 482))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupViews()
        KXToolUI.status(in: view, title: nil)
        KXToolPage.fitCentered(view)
    }

    private func setupViews() {
        scanProgressCircleView.image = NSImage(named: "KXStar")
        scanProgressCircleView.imageScaling = .scaleProportionallyUpOrDown
        // 180×180, centered, bottom 211
        scanProgressCircleView.frame = NSRect(x: (view.bounds.width - 180) / 2, y: 211, width: 180, height: 180)
        scanProgressCircleView.autoresizingMask = [.minXMargin, .maxXMargin]
        view.addSubview(scanProgressCircleView)

        cleanTitleLabel.stringValue = KXL("PrivacyCleanResultViewController_setupViews_cleanTitleLabel_1", "Privacy")
        cleanTitleLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(cleanTitleLabel)

        cleanSubTitleLabel.stringValue = KXL("PrivacyCleanResultViewController_setupViews_cleanSubTitleLabel_2", "Privacy")
        cleanSubTitleLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(cleanSubTitleLabel)

        let cleanButton = KXViewHelper.createNormalGreenButton(20, title: KXL("PrivacyCleanResultViewController_setupViews_cleanButton _3", "Privacy"))
        cleanButton.target = self
        cleanButton.action = #selector(cleanButtonClicked)
        // 148×48, centered, bottom 58
        cleanButton.frame = NSRect(x: (view.bounds.width - 148) / 2, y: 58, width: 148, height: 48)
        cleanButton.autoresizingMask = [.minXMargin, .maxXMargin]
        view.addSubview(cleanButton)

        NSLayoutConstraint.activate([
            cleanTitleLabel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -156),
            cleanTitleLabel.centerXAnchor.constraint(equalTo: scanProgressCircleView.centerXAnchor),
            cleanSubTitleLabel.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -131),
            cleanSubTitleLabel.centerXAnchor.constraint(equalTo: scanProgressCircleView.centerXAnchor),
        ])
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        if cleanNum > 0 {
            let normal: [NSAttributedString.Key: Any] = [.foregroundColor: NSColor(hex: 0x94979B), .font: NSFontHelper.getLightSystemFont(14)]
            let colored: [NSAttributedString.Key: Any] = [.foregroundColor: NSColor(hex: 0x04D999), .font: NSFontHelper.getLightSystemFont(14)]
            let number = String(cleanNum)
            let text = NSMutableAttributedString(string: KXLF("PrivacyCleanResultViewController_viewWillAppear_NSString_1", "Privacy", number), attributes: normal)
            text.addAttributes(colored, range: NSRange(location: 0, length: (number as NSString).length))
            cleanSubTitleLabel.attributedStringValue = text
        } else {
            cleanSubTitleLabel.stringValue = KXL("PrivacyCleanResultViewController_viewWillAppear_cleanSubTitleLabel_2", "Privacy")
        }
    }

    /// "Done": back to the start page.
    @objc private func cleanButtonClicked() {
        (view.kxToolController as? PVToolController)?.showStartViewController()
    }
}
