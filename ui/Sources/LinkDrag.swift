import UIKit

/// iPad: a link of a page can be taken and dropped on a half of the page, between the tabs, or in another app, also out of its menu.
/// iOS wants to know at once what is taken, a page answers later. So the page is asked when the finger goes down, long before the link is lifted.
/// The finger belongs to iOS once the link is lifted, and the engine's menu would never come, or end the drag. So iOS shows the menu of such a
/// link itself: it lets the same finger go on from the menu to the drag.
final class LinkDrag: NSObject, UIDragInteractionDelegate, UIContextMenuInteractionDelegate {
    private struct Found { let url: URL, title: String, picture: String?, tab: Tab }
    private var found: Found?, asked = 0
    /// Where the finger went down, and whether the page has a menu of its own there.
    private var place = CGPoint.zero, pageHasMenu = false
    private weak var view: UIView?
    /// The tab with this place of the view, and the place in its page.
    var tab: (CGPoint) -> (Tab, CGPoint)? = { _ in nil }
    /// The entries of the menu for a link, and a picture in it.
    var menu: (String, String?, Tab) -> [UIMenuElement] = { _, _, _ in [] }

    func add(to view: UIView) {
        self.view = view
        let notice = TouchNotice(), drag = UIDragInteraction(delegate: self)
        notice.cancelsTouchesInView = false
        notice.onTouch = { [weak self] in self?.look(at: $0) }
        drag.isEnabled = UIDevice.current.userInterfaceIdiom == .pad
        view.addGestureRecognizer(notice)
        view.addInteraction(drag)
        if drag.isEnabled { view.addInteraction(UIContextMenuInteraction(delegate: self)) }
    }

    private func look(at place: CGPoint) {
        found = nil
        pageHasMenu = false
        self.place = place
        asked += 1
        guard let (tab, place) = tab(place), let width = tab.page?.view.bounds.width, width > 0 else { return }
        let number = asked
        Task { @MainActor [weak self] in
            let answer = await tab.run(Self.script(place, width, Self.describe)) as? [String]
            guard let self, asked == number, let answer, answer.count == 3, let url = URL(string: answer[0]) else { return }
            found = Found(url: url, title: answer[1], picture: answer[2].isEmpty ? nil : answer[2], tab: tab)
        }
    }

    /// Through shadow trees and frames of the same website. A page that says `draggable="false"` keeps its link. A finger is thick: as in Blink,
    /// a link just beside the place counts when nothing else there can be touched.
    private static func script(_ place: CGPoint, _ width: CGFloat, _ answer: String) -> String {
        """
        (() => {
          const view = visualViewport, part = view.width / \(width), start = [\(place.x) * part + view.offsetLeft, \(place.y) * part + view.offsetTop];
          for (const [dx, dy] of [[0, 0], [0, -9], [0, 9], [-9, 0], [9, 0]]) {
            let x = start[0] + dx * part, y = start[1] + dy * part, root = document, one;
            for (;;) {
              one = root.elementFromPoint(x, y);
              if (!one) return null;
              if (one.shadowRoot && one.shadowRoot !== root) { root = one.shadowRoot; continue; }
              let inner = null;
              try { inner = one.localName === 'iframe' ? one.contentDocument : null; } catch {}
              if (!inner) break;
              const box = one.getBoundingClientRect();
              x -= box.left + one.clientLeft; y -= box.top + one.clientTop; root = inner;
            }
            const hit = one;
            while (one && !(one.localName === 'a' && one.href)) one = one.parentElement ?? one.getRootNode().host;
            if (one) return \(answer);
            if (hit.closest('button, input, textarea, select, label, img, video, canvas, [onclick], [contenteditable]')) return null;
          }
          return null;
        })()
        """
    }

    private static let describe = "one.draggable && /^https?:/.test(one.href) ? [one.href, (one.innerText || one.title || '').trim().slice(0, 80), hit.localName === 'img' ? hit.currentSrc || hit.src : ''] : null"
    /// A page may show a menu of its own instead, as after the engine's long press.
    private static let offer = "!hit.dispatchEvent(new MouseEvent('contextmenu', { bubbles: true, cancelable: true, composed: true, view: hit.ownerDocument.defaultView, clientX: x, clientY: y, button: 2 }))"

    /// A picture: iOS takes the preview before a view has laid out its texts, and leaves them out.
    private static func chip(_ found: Found) -> UIView {
        let host = found.url.host() ?? "", title = found.title.isEmpty ? host : found.title, cut = NSMutableParagraphStyle()
        cut.lineBreakMode = .byTruncatingTail
        let lines = [
            NSAttributedString(string: title, attributes: [.font: UIFont.systemFont(ofSize: UIFont.preferredFont(forTextStyle: .subheadline).pointSize, weight: .semibold), .foregroundColor: UIColor.label, .paragraphStyle: cut]),
            NSAttributedString(string: host, attributes: [.font: UIFont.preferredFont(forTextStyle: .caption1), .foregroundColor: UIColor.secondaryLabel, .paragraphStyle: cut]),
        ]
        let sizes = lines.map { $0.size() }, width = min(ceil(sizes.map(\.width).max() ?? 0), 250), height = sizes.reduce(0) { $0 + ceil($1.height) }
        let picture = UIGraphicsImageRenderer(size: CGSize(width: width + 32, height: height + 20)).image { context in
            UIColor.secondarySystemGroupedBackground.setFill()
            context.fill(context.format.bounds)
            var y = 10.0
            for (line, size) in zip(lines, sizes) { line.draw(in: CGRect(x: 16, y: y, width: width, height: ceil(size.height))); y += ceil(size.height) }
        }
        return UIImageView(image: picture)
    }

    private func preview() -> UITargetedDragPreview? {
        guard let found, let view else { return nil }
        let chip = Self.chip(found), look = UIDragPreviewParameters()
        look.visiblePath = UIBezierPath(roundedRect: chip.bounds, cornerRadius: 14)
        return UITargetedDragPreview(view: chip, parameters: look, target: UIDragPreviewTarget(container: view, center: place))
    }

    // MARK: Menu

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard let found else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            guard let self, !pageHasMenu else { return nil }
            return UIMenu(title: String(found.url.absoluteString.prefix(120)), children: menu(found.url.absoluteString, found.picture, found.tab))
        }
    }

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration, highlightPreviewForItemWithIdentifier identifier: any NSCopying) -> UITargetedPreview? {
        preview()
    }

    func dragInteraction(_ interaction: UIDragInteraction, itemsForBeginning session: any UIDragSession) -> [UIDragItem] {
        guard let found, let width = found.tab.page?.view.bounds.width, let (_, place) = tab(place) else { return [] }
        let number = asked
        Task { @MainActor [weak self] in
            let own = await found.tab.run(Self.script(place, width, Self.offer)) as? Bool == true
            if let self, asked == number { pageHasMenu = own }
        }
        return TabDrag(link: found.url, isPrivate: found.tab.isPrivate).items
    }

    func dragInteraction(_ interaction: UIDragInteraction, previewForLifting item: UIDragItem, session: any UIDragSession) -> UITargetedDragPreview? {
        preview()
    }
}
