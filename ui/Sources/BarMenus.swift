import UIKit

/// What a long press on the buttons and on the address offers. A tap does what it always did.
extension BrowserController {
    private func item(_ name: String, _ symbol: String, danger: Bool = false, _ action: @escaping () -> Void) -> UIAction {
        UIAction(title: L(name), image: UIImage(systemName: symbol), attributes: danger ? .destructive : []) { _ in action() }
    }

    /// Made anew each time it opens.
    private func menu(_ items: @escaping () -> [UIMenuElement]) -> UIMenu { UIMenu(children: [UIDeferredMenuElement.uncached { $0(items()) }]) }

    func addMenus(back: UIButton, forward: UIButton, tabs: UIButton, newTab: UIButton) {
        back.menu = menu { [weak self] in self?.pages(back: true) ?? [] }
        forward.menu = menu { [weak self] in self?.pages(back: false) ?? [] }
        tabs.menu = menu { [weak self] in self?.tabItems() ?? [] }
        newTab.menu = menu { [weak self] in self.map { $0.newItems() + $0.closedItems() } ?? [] }
    }

    /// The pages that Back or Forward leads to, the nearest first.
    private func pages(back: Bool) -> [UIMenuElement] {
        guard let page = model.current?.page, let pages = page.pagesBehind?(back) else { return [] }
        return pages.prefix(20).enumerated().map { number, one in
            UIAction(title: one.last == "about:blank" ? L("New Tab") : String((one.first?.isEmpty == false ? one.first : one.last)?.prefix(80) ?? ""), image: one.last.flatMap(Icons.image)?.preparingThumbnail(of: CGSize(width: 60, height: 60))) { _ in page.go?(by: back ? -number - 1 : number + 1) }
        }
    }

    private func newItems() -> [UIMenuElement] {
        [item("New Tab", "plus") { [model] in model.open("", isPrivate: false, always: true) }, item("New Private Tab", "hand.raised") { [model] in model.open("", isPrivate: true, always: true) }]
    }

    private func closedItems() -> [UIMenuElement] {
        guard !model.isPrivate, !model.recentlyClosed.isEmpty else { return [] }
        return [UIMenu(title: L("Recently Closed"), image: UIImage(systemName: "clock.arrow.circlepath"), children: model.recentlyClosed.prefix(15).map { page in
            UIAction(title: page.title) { [model] _ in model.reopen(page) }
        })]
    }

    private func tabItems() -> [UIMenuElement] {
        var close: [UIMenuElement] = []
        let all = model.tabs(private: model.isPrivate).filter { !$0.pinned }
        if model.isPrivate {
            close = [item("Leave Private Mode", "arrow.uturn.backward") { [model] in model.enter(private: false) }, item("Close All Private Tabs", "xmark.square", danger: true) { [model] in model.closeAll(private: true) }]
        } else if all.count > 1 {
            // With their number, and once more the question, because so many are gone at once.
            let sure = UIAction(title: String(format: L("%d Tabs"), all.count), image: UIImage(systemName: "xmark"), attributes: .destructive) { [model] _ in model.closeAll(private: false) }
            close = [UIMenu(title: L("Close All Tabs"), image: UIImage(systemName: "xmark.square"), options: .destructive, children: [sure])]
        }
        if let current = model.current, !current.address.isEmpty { close.append(item("Close Tab", "xmark", danger: true) { [model] in model.close(current) }) }
        return [UIMenu(options: .displayInline, children: newItems() + closedItems()), UIMenu(options: .displayInline, children: close)]
    }

    /// Of the address.
    func addressMenu(of tab: Tab?) -> UIMenu {
        guard let tab, !tab.address.isEmpty else { return UIMenu(children: paste(in: tab)) }
        return UIMenu(children: [
            item("Copy Link", "link") { UIPasteboard.general.url = URL(string: tab.address) }, item("Share Link", "square.and.arrow.up") { [weak self] in self?.share(tab.address) },
            // The clipboard can take its time to answer. The menu does not wait for it: the finger might be gone by then.
            UIDeferredMenuElement.uncached { [weak self] done in done(self?.paste(in: tab) ?? []) },
        ])
    }

    /// iOS knows these two, names them, and does not ask whether Solen may read the clipboard.
    private func paste(in tab: Tab?) -> [UIMenuElement] {
        let board = UIPasteboard.general, hasURL = board.hasURLs
        guard hasURL || board.hasStrings else { return [] }
        return [UIAction(identifier: hasURL ? .pasteAndGo : .pasteAndSearch) { [weak self] _ in
            if let text = board.url?.absoluteString ?? board.string, !text.isEmpty { self?.take(text, in: tab) }
        }]
    }

    // MARK: Changing tabs

    /// The page that is left slides away over the one that comes. Only a picture of it moves.
    func slide(_ page: UIView, to way: CGFloat, below bar: UIView, _ change: () -> Void) {
        let picture = UIAccessibility.isReduceMotionEnabled ? nil : page.snapshotView(afterScreenUpdates: false)
        UISelectionFeedbackGenerator().selectionChanged()
        change()
        guard let picture else { return }
        picture.frame = page.convert(page.bounds, to: view)
        picture.isUserInteractionEnabled = false
        picture.layer.shadowOpacity = 0.25
        picture.layer.shadowRadius = 16
        view.insertSubview(picture, belowSubview: bar)
        UIView.animate(withDuration: 0.3, delay: 0, options: .curveEaseInOut) { picture.frame.origin.x += way * (picture.frame.width + 30) } completion: { _ in picture.removeFromSuperview() }
    }
}

/// Lies over the whole window while Solen is out of sight, so that the system's picture of the apps shows no private page.
final class PrivateCover {
    private let cover = UIView()
    private var watching: [any NSObjectProtocol] = []

    init(over view: UIView, when isPrivate: @escaping () -> Bool) {
        let sign = UIImageView(image: UIImage(systemName: "hand.raised.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 54)))
        sign.tintColor = .secondaryLabel
        sign.contentMode = .center
        sign.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        sign.frame = cover.bounds
        cover.addSubview(sign)
        cover.backgroundColor = .systemBackground
        cover.overrideUserInterfaceStyle = .dark
        cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        let center = NotificationCenter.default
        watching = [
            center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak view, cover] _ in
                guard isPrivate(), let window = view?.window else { return }
                cover.frame = window.bounds
                window.addSubview(cover)
            },
            center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [cover] _ in cover.removeFromSuperview() },
        ]
    }

    deinit { watching.forEach(NotificationCenter.default.removeObserver) }
}
