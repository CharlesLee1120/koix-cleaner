// KoiX Cleaner
// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Sidebar of pages ("General / Status bar") on the left, the selected page
/// scrolling on the right, all on one flat background.
final class PREFTabViewController: NSViewController {
    private let pages: [(controller: PREFPageViewController, symbol: String)]
    private var items: [PREFSidebarItem] = []
    private let scrollView = NSScrollView()
    private let documentView = PREFFlippedView()
    private var currentIndex = -1

    init() {
        let general = PREFGeneralViewController()
        general.title = KXL(" 通用 ", "Main").trimmingCharacters(in: .whitespaces)
        let statusBar = PREFStatusBarViewController()
        statusBar.title = KXL("状态栏", "Main")
        pages = [(general, "gearshape"), (statusBar, "menubar.rectangle")]
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func loadView() {
        view = PREFBackgroundView(frame: NSRect(origin: .zero, size: PREFMetrics.windowSize))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let sidebar = buildSidebar()
        view.addSubview(sidebar)

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.automaticallyAdjustsContentInsets = false
        documentView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = documentView
        view.addSubview(scrollView)

        let clip = scrollView.contentView
        NSLayoutConstraint.activate([
            sidebar.topAnchor.constraint(equalTo: view.topAnchor, constant: PREFMetrics.topInset - 6),
            sidebar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            sidebar.widthAnchor.constraint(equalToConstant: PREFMetrics.sidebarWidth - 28),

            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: PREFMetrics.sidebarWidth),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            documentView.topAnchor.constraint(equalTo: clip.topAnchor),
            documentView.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            documentView.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
        ])
        select(0)
    }

    private func buildSidebar() -> NSView {
        let heading = NSTextField(labelWithString: KXL("偏好设置", "Main"))
        heading.font = .prefSerif(22)
        heading.textColor = .labelColor
        heading.translatesAutoresizingMaskIntoConstraints = false
        // Line the heading up with the items' icons.
        let headingRow = NSView()
        headingRow.translatesAutoresizingMaskIntoConstraints = false
        headingRow.addSubview(heading)
        NSLayoutConstraint.activate([
            heading.leadingAnchor.constraint(equalTo: headingRow.leadingAnchor, constant: 10),
            heading.trailingAnchor.constraint(lessThanOrEqualTo: headingRow.trailingAnchor),
            heading.topAnchor.constraint(equalTo: headingRow.topAnchor),
            heading.bottomAnchor.constraint(equalTo: headingRow.bottomAnchor),
        ])

        items = pages.enumerated().map { idx, page in
            let item = PREFSidebarItem(title: page.controller.title ?? "", symbol: page.symbol,
                                       target: self, action: #selector(sidebarItemClicked(_:)))
            item.tag = idx
            return item
        }
        let stack = NSStackView(views: [headingRow] + items)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 2
        stack.setCustomSpacing(18, after: headingRow)
        stack.setHuggingPriority(.required, for: .vertical)
        stack.translatesAutoresizingMaskIntoConstraints = false
        for row in [headingRow] + items { row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        return stack
    }

    @objc private func sidebarItemClicked(_ sender: PREFSidebarItem) {
        select(sender.tag)
    }

    private func select(_ index: Int) {
        guard index != currentIndex, pages.indices.contains(index) else { return }
        if pages.indices.contains(currentIndex) { pages[currentIndex].controller.view.removeFromSuperview() }
        currentIndex = index
        for (idx, item) in items.enumerated() { item.isCurrent = idx == index }

        let pageView = pages[index].controller.view
        documentView.addSubview(pageView)
        NSLayoutConstraint.activate([
            pageView.topAnchor.constraint(equalTo: documentView.topAnchor, constant: PREFMetrics.topInset),
            pageView.leadingAnchor.constraint(equalTo: documentView.leadingAnchor, constant: PREFMetrics.contentMargin),
            pageView.bottomAnchor.constraint(equalTo: documentView.bottomAnchor, constant: -36),
        ])
        scrollView.contentView.scroll(to: .zero)
        scrollView.reflectScrolledClipView(scrollView.contentView)
        view.window?.title = pages[index].controller.title ?? ""
    }
}

final class PREFFlippedView: NSView {
    override var isFlipped: Bool { true }
}
