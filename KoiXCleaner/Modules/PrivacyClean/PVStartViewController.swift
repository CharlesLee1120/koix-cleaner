// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Port of PrivacyStartViewController (KoiX launch page).
final class PVStartViewController: KXBaseViewController {
    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 780, height: 482))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupViews()
    }

    private func setupViews() {
        let button = LMViewHelper.createNormalGreenButton(15, title: KXLocalized("开始扫描", "Start scan"))
        button.target = self
        button.action = #selector(scanButtonClicked)
        KXToolUI.launch(in: view, title: KXLocalized("隐私清理", "Privacy"),
                        headline: KXLocalized("管理浏览器留下的记录", "Review browsing data"),
                        description: KXLocalized("按浏览器查看记录。清除 Cookie 可能会让你退出登录。", "Review data by browser. Clearing cookies may sign you out."),
                        button: button, picker: nil, scopes: [
                            ["clock", KXLocalized("浏览记录", "History"), KXLocalized("访问过的网页和下载记录", "Visited pages and downloads")],
                            ["globe", KXLocalized("网站数据", "Website data"), KXLocalized("Cookie 和缓存", "Cookies and cache")],
                        ])
    }

    @objc private func scanButtonClicked() {
        (view.window?.windowController as? PVWindowController)?.showScanViewController()
    }
}
