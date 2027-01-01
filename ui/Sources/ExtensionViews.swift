import SwiftUI
import UIKit
import UniformTypeIdentifiers
import UserNotifications

// MARK: Buttons and menus

extension Extensions {
    /// The icon with its badge.
    func picture(_ look: Look, size: CGFloat) -> UIImage {
        let image = icon(look), box = CGRect(x: 0, y: 0, width: size, height: size)
        return UIGraphicsImageRenderer(size: box.size).image { _ in
            let place = box.insetBy(dx: size * 0.1, dy: size * 0.1)
            if let image { image.draw(in: place, blendMode: .normal, alpha: look.enabled ? 1 : 0.4) } else { UIImage(systemName: "puzzlepiece.extension")?.withTintColor(.secondaryLabel).draw(in: place) }
            guard !look.badge.isEmpty else { return }
            func color(_ numbers: [Int]) -> UIColor? {
                numbers.count == 4 && numbers[3] > 0 ? UIColor(red: CGFloat(numbers[0]) / 255, green: CGFloat(numbers[1]) / 255, blue: CGFloat(numbers[2]) / 255, alpha: CGFloat(numbers[3]) / 255) : nil
            }
            let back = color(look.back) ?? .systemBlue
            var light: CGFloat = 0
            back.getWhite(&light, alpha: nil)
            let text = String(look.badge.prefix(4)) as NSString
            let style: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: size * 0.34, weight: .bold), .foregroundColor: color(look.front) ?? (light > 0.7 ? .black : .white)]
            let words = text.size(withAttributes: style), width = min(max(words.width + size * 0.16, words.height), size)
            let badge = CGRect(x: size - width, y: size - words.height, width: width, height: words.height)
            back.setFill()
            UIBezierPath(roundedRect: badge, cornerRadius: size * 0.12).fill()
            text.draw(at: CGPoint(x: badge.midX - words.width / 2, y: badge.minY), withAttributes: style)
        }.withRenderingMode(.alwaysOriginal)
    }
}

extension BrowserController {
    /// The hardware keyboard's shortcuts.
    func extensionKeys(_ action: Selector) -> [UIKeyCommand] {
        model.extensions.list.filter(\.enabled).flatMap { one in
            one.commands.filter { !$0.key.isEmpty && !$0.flags.isDisjoint(with: [.command, .control, .alternate]) }.map { UIKeyCommand(title: $0.title, action: action, input: $0.key, modifierFlags: $0.flags, propertyList: [one.id, $0.name]) }
        }
    }

    /// Pinned extensions and the button for all of them: in one capsule beside the address, or among the buttons of the lower row.
    func updateExtensions() {
        let extensions = model.extensions
        guard isViewLoaded, !extensions.isEmpty || !extensionLooks.isEmpty || !extensionBar.isHidden else { return }
        let isPrivate = model.current?.isPrivate == true, low = isTall
        let usable = isPrivate ? !extensions.observers(private: true).isEmpty : !extensions.isEmpty
        let looks = usable ? extensions.pinned.filter { !isPrivate || $0.seesPrivate }.prefix(pinLimit).map(extensions.look) : []
        extensionBar.isHidden = !usable
        extensionCapsule.isHidden = !usable || low
        if low != extensionsLow {
            extensionsLow = low
            extensionBar.arrangedSubviews.forEach { $0.removeFromSuperview() }
            extensionLooks = []
            extensionBar.distribution = low ? .fillEqually : .fill
            extensionBar.translatesAutoresizingMaskIntoConstraints = false
            // The lower row has taken it already.
            if !low {
                extensionBar.removeFromSuperview()
                let ground = extensionCapsule.contentView
                ground.addSubview(extensionBar)
                NSLayoutConstraint.activate([
                    extensionBar.leadingAnchor.constraint(equalTo: ground.leadingAnchor, constant: 4), extensionBar.trailingAnchor.constraint(equalTo: ground.trailingAnchor, constant: -4),
                    extensionBar.topAnchor.constraint(equalTo: ground.topAnchor), extensionBar.bottomAnchor.constraint(equalTo: ground.bottomAnchor),
                ])
            }
        }
        // The last button stays: its menu may be open, and hangs on it, while extensions are pinned.
        if extensionBar.arrangedSubviews.isEmpty { extensionBar.addArrangedSubview(allExtensionsButton()) }
        if looks.map(\.id) != extensionLooks.map(\.id) {
            extensionBar.arrangedSubviews.dropLast().forEach { $0.removeFromSuperview() }
            for (index, look) in looks.enumerated() { extensionBar.insertArrangedSubview(button(look.id), at: index) }
            extensionLooks = []
        }
        guard looks != extensionLooks else { return }
        extensionLooks = looks
        for case let (look, button as UIButton) in zip(looks, extensionBar.arrangedSubviews) {
            button.configuration?.image = extensions.picture(look, size: 26)
            button.accessibilityLabel = look.title
            button.accessibilityValue = look.badge
            button.isEnabled = look.enabled
        }
    }

    private func plainButton(_ action: UIAction?) -> UIButton {
        let button = UIButton(configuration: .plain(), primaryAction: action)
        button.configuration?.cornerStyle = .capsule
        button.configuration?.contentInsets = .zero
        if extensionsLow != true {
            button.widthAnchor.constraint(equalToConstant: 40).isActive = true
            button.heightAnchor.constraint(equalToConstant: 48).isActive = true
        }
        button.isPointerInteractionEnabled = true
        return button
    }

    private func allExtensionsButton() -> UIButton {
        let button = plainButton(UIAction { [weak self] _ in self?.showExtensionMenu() })
        button.configuration?.image = UIImage(systemName: "puzzlepiece.extension", withConfiguration: extensionsLow == true ? UIImage.SymbolConfiguration(pointSize: 18, weight: .medium) : UIImage.SymbolConfiguration(scale: .large))
        button.configuration?.baseForegroundColor = .label
        button.accessibilityLabel = L("Extensions")
        return button
    }

    private func button(_ id: String) -> UIButton {
        let button = plainButton(UIAction { [model] _ in if let one = model.extensions.find(id) { model.extensions.click(one) } })
        button.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] done in done(self?.wholeMenu(id) ?? []) }])
        return button
    }

    /// What an extension adds itself, and what can be done with it: at its button and in the list of all.
    func wholeMenu(_ id: String, run: @escaping (@escaping () -> Void) -> Void = { $0() }) -> [UIMenuElement] {
        guard let one = model.extensions.find(id), let tab = model.current else { return [] }
        let extensions = model.extensions, own = tab.isPrivate && !one.seesPrivate ? [] : entries(one, contexts: ["action", "browser_action", "page_action", "page"], tab: tab, run: run)
        func item(_ name: String, _ symbol: String, danger: Bool = false, _ action: @escaping () -> Void) -> UIAction {
            UIAction(title: L(name), image: UIImage(systemName: symbol), attributes: danger ? .destructive : []) { _ in run(action) }
        }
        var items: [UIMenuElement] = []
        if one.actionKey != nil {
            let pinned = extensions.isPinned(one)
            // Not through `run`: the list stays open.
            items.append(UIAction(title: L(pinned ? "Unpin" : "Pin"), image: UIImage(systemName: pinned ? "pin.slash" : "pin")) { _ in extensions.setPinned(one, !pinned) })
        }
        if one.options != nil { items.append(item("Options", "slider.horizontal.3") { extensions.openOptions(one) }) }
        items.append(item("Manage Extension", "gearshape") { [weak self] in self?.showExtension(id) })
        return [UIMenu(options: .displayInline, children: own), UIMenu(options: .displayInline, children: items),
                UIMenu(options: .displayInline, children: [item("Remove from Solen", "trash", danger: true) { [weak self] in self?.askRemoval(of: one) }])]
    }

    func showExtension(_ id: String) {
        presentOnTop(UIHostingController(rootView: NavigationStack { ExtensionDetails(extensions: model.extensions, id: id, alone: true) }))
    }

    private func askRemoval(of one: Extension) {
        let question = UIAlertController(title: String(format: L("Remove “%@”?"), one.name), message: L("The extension and its data are removed."), preferredStyle: .alert)
        question.addAction(UIAlertAction(title: L("Cancel"), style: .cancel))
        question.addAction(UIAlertAction(title: L("Remove"), style: .destructive) { [model] _ in model.extensions.remove(one) })
        presentOnTop(question)
    }

    /// What extensions add to the menu of a link, an image or a text.
    func extensionMenu(link: String? = nil, image: String? = nil, text: String? = nil, isEditable: Bool = false, tab: Tab) -> [UIMenuElement] {
        let contexts = Set([link == nil ? nil : "link", image == nil ? nil : "image", text?.isEmpty == false ? "selection" : nil, isEditable ? "editable" : nil].compactMap { $0 })
        let what = Chosen(link: link, image: image, text: text, isEditable: isEditable)
        return model.extensions.observers(private: tab.isPrivate).flatMap { one -> [UIMenuElement] in
            let items = entries(one, contexts: contexts, on: what, tab: tab)
            return items.count < 2 ? items : [UIMenu(title: one.name, image: one.icon.map { _ in model.extensions.picture(model.extensions.look(of: one), size: 24) }, children: items)]
        }
    }

    /// `run`: what has to happen around the choice of an entry.
    func entries(_ one: Extension, below parent: Any? = nil, contexts: Set<String>, on what: Chosen = Chosen(), tab: Tab, run: @escaping (@escaping () -> Void) -> Void = { $0() }) -> [UIMenuElement] {
        var groups: [[UIMenuElement]] = [[]]
        for item in model.extensions.menu(one, below: parent, contexts: contexts, on: what, tab: tab) {
            if item["type"] as? String == "separator" { groups.append([]); continue }
            let title = one.files.localized(item["title"] as? String ?? "").replacingOccurrences(of: "%s", with: what.text ?? "").replacingOccurrences(of: "&", with: "")
            let below = entries(one, below: item["id"], contexts: contexts, on: what, tab: tab, run: run)
            if !below.isEmpty { groups[groups.count - 1].append(UIMenu(title: title, children: below)); continue }
            let action = UIAction(title: title, attributes: item["enabled"] as? Bool == false ? .disabled : [], state: item["checked"] as? Bool == true ? .on : .off) { [model] _ in
                run { model.extensions.choose(item, one, on: what, tab: tab) }
            }
            groups[groups.count - 1].append(action)
        }
        groups.removeAll(where: \.isEmpty)
        return groups.count < 2 ? groups.first ?? [] : groups.map { UIMenu(options: .displayInline, children: $0) }
    }

    // MARK: Pages

    /// A popover at the button, as large as its page. Also on iPhone, where a sheet would have empty strips around most of them.
    func showPopup(_ address: String, of one: Extension) {
        closePopup(animated: false)
        guard let page = model.engine.openExtensionPage?(address, popup: true) else { return }
        let popup = ExtensionPage(page, of: one, popup: true, controller: self)
        popup.modalPresentationStyle = .popover
        point(popup, at: one.id)
        popup.popoverPresentationController?.delegate = popup
        popup.loadViewIfNeeded()
        // Once its size is known it opens at the tap, and fills while it opens.
        if popup.knowsSize {
            presentOnTop(popup) { StopAtTop.hold(popup) }
            popup.page.focus()
            return
        }
        // A page draws only on screen, so the first time it begins behind the shown one, out of sight, until it knows its size.
        popup.page.view.frame = CGRect(origin: pageArea.frame.origin, size: popup.preferredContentSize)
        view.insertSubview(popup.page.view, belowSubview: pageArea)
        popup.whenSized { [weak self, weak popup] in
            guard let self, let popup, !popup.closed else { return }
            popup.view.addSubview(popup.page.view)
            popup.view.setNeedsLayout()
            // The extension's button may have come or gone in the meantime.
            point(popup, at: one.id)
            presentOnTop(popup) { StopAtTop.hold(popup) }
            popup.page.focus()
        }
    }

    func point(_ popup: UIViewController, at id: String) {
        let source = extensionLooks.firstIndex { $0.id == id }.map { extensionBar.arrangedSubviews[$0] } ?? (extensionBar.window == nil ? menuButton : extensionBar.arrangedSubviews.last ?? menuButton)
        popup.popoverPresentationController?.sourceView = source
        popup.popoverPresentationController?.sourceRect = source.bounds
        // Never beside the button: with the keyboard there it would be a thin strip.
        popup.popoverPresentationController?.permittedArrowDirections = [.up, .down]
    }

    func closePopup(animated: Bool = true) {
        guard let popup = extensionPages.first(where: \.popup) else { return }
        if let below = popup.presentingViewController { below.dismiss(animated: animated) } else { popup.close() }
    }

    /// An options page as a sheet.
    func showExtensionPage(_ address: String, of one: Extension) {
        guard let page = model.engine.openExtensionPage?(address, popup: false) else { return }
        let sheet = wrap(ExtensionPage(page, of: one, popup: false, controller: self))
        sheet.modalPresentationStyle = .pageSheet
        presentOnTop(sheet)
    }

    /// Beside the page on iPad, a half-high sheet on iPhone that leaves the page usable.
    func showSidePanel(_ address: String, of one: Extension) {
        closePopup(animated: false)
        closeSidePanel()
        guard let page = model.engine.openExtensionPage?(address, popup: false) else { return }
        let content = ExtensionPage(page, of: one, popup: false, controller: self), path = String(address.dropFirst(one.base.count)), panel = wrap(content)
        content.isPanel = true
        content.onClose = { [model] in model.extensions.send("sidePanel.onClosed", [["windowId": 1, "path": path] as JSON], to: one.id) }
        if isWide {
            sidePanel = panel
            addChild(panel)
            view.insertSubview(panel.view, at: 1)
            panel.didMove(toParent: self)
            view.setNeedsLayout()
        } else {
            panel.sheetPresentationController?.detents = [.medium(), .large()]
            panel.sheetPresentationController?.largestUndimmedDetentIdentifier = .medium
            panel.sheetPresentationController?.prefersGrabberVisible = true
            presentOnTop(panel)
        }
        model.extensions.send("sidePanel.onOpened", [["windowId": 1, "path": path] as JSON], to: one.id)
    }

    func closeSidePanel(of id: String? = nil) {
        guard let content = extensionPages.first(where: { $0.isPanel && (id == nil || $0.one.id == id) }) else { return }
        remove(content)
    }

    private func wrap(_ content: ExtensionPage) -> UINavigationController {
        content.title = content.one.name
        content.navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self, weak content] _ in if let content { self?.remove(content) } })
        return UINavigationController(rootViewController: content)
    }

    private func remove(_ content: ExtensionPage) {
        if let panel = sidePanel, panel === content.navigationController {
            sidePanel = nil
            panel.willMove(toParent: nil)
            panel.view.removeFromSuperview()
            panel.removeFromParent()
            view.setNeedsLayout()
            content.close()
        } else if let below = content.presentingViewController {
            // The answer to a question must not get lost with the page below it.
            if questionIsAbove(content) { pageBelowQuestion = content } else { below.dismiss(animated: true) }
        } else { content.close() }
    }

    func closeExtensionPages(where gone: (String) -> Bool) { extensionPages.filter { gone($0.one.id) }.forEach(remove) }

    func extensionPageChanged(_ page: any SolenTab) -> Bool {
        guard let content = extensionPages.first(where: { $0.page === page }) else { return false }
        content.fit()
        return true
    }

    /// The page closed itself.
    func extensionPageClosed(_ page: any SolenTab) -> Bool {
        guard let content = extensionPages.first(where: { $0.page === page }) else { return false }
        content.closed = true
        extensionPages.removeAll { $0 === content }
        content.onClose()
        remove(content)
        return true
    }

    func askInstall(_ question: Question, _ done: @escaping (Bool) -> Void) {
        var answer: ((Bool) -> Void)? = done
        let sheet = UIHostingController(rootView: InstallView(question: question) { yes in
            let once = answer
            answer = nil
            once?(yes)
        })
        sheet.sheetPresentationController?.detents = [.medium(), .large()]
        presentOnTop(sheet)
    }
}

/// A page of an extension that is not a tab: popup, options or side panel.
final class ExtensionPage: UIViewController, UIPopoverPresentationControllerDelegate {
    let page: any SolenTab, one: Extension, popup: Bool
    var isPanel = false, closed = false
    var onClose: () -> Void = {}
    private weak var controller: BrowserController?

    init(_ page: any SolenTab, of one: Extension, popup: Bool, controller: BrowserController) {
        self.page = page
        self.one = one
        self.popup = popup
        self.controller = controller
        super.init(nibName: nil, bundle: nil)
        controller.extensionPages.append(self)
        if popup { preferredContentSize = Self.looks[one.id].map { CGSize(width: $0[0], height: $0[1]) } ?? CGSize(width: 320, height: 240) }
        fit()
    }

    /// The last size and colour of each popup. The next time it opens with them, instead of growing before the user's eyes.
    private static var looks: [String: [Double]] {
        get { (UserDefaults.standard.dictionary(forKey: "popupLooks") as? [String: [Double]] ?? [:]).filter { $0.value.count == 5 } }
        set { UserDefaults.standard.set(newValue, forKey: "popupLooks") }
    }
    var knowsSize: Bool { Self.looks[one.id] != nil }
    private func keepLook() {
        guard popup, let wanted, wanted.width > 60, wanted.height > 60 else { return }
        Self.looks[one.id] = [wanted.width, wanted.height] + color
    }
    private var color = [1.0, 1, 1] { didSet { view.backgroundColor = UIColor(red: color[0], green: color[1], blue: color[2], alpha: 1) } }
    private var sized: (() -> Void)?
    private var settling: Task<Void, Never>?

    /// Runs `show` as soon as the size of the page stays the same for a moment, but never much later than a user would accept.
    func whenSized(_ show: @escaping () -> Void) {
        sized = show
        if wanted != nil { settle() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.showNow() }
    }

    private func settle() {
        settling?.cancel()
        settling = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(90))
            if !Task.isCancelled { self?.showNow() }
        }
    }

    private func showNow() {
        takeColor()
        guard let show = sized else { return }
        sized = nil
        settling?.cancel()
        show()
    }

    /// Chrome's limits for popups.
    private var wanted: CGSize? {
        let size = page.contentSize
        return size.width > 0 && size.height > 0 ? CGSize(width: min(max(size.width, 25), 800), height: min(max(size.height, 25), 600)) : nil
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        if popup, let look = Self.looks[one.id] { color = Array(look[2...]) } else { view.backgroundColor = .systemBackground }
        view.addSubview(page.view)
        page.setShown(true)
        if !popup { page.focus() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        page.view.frame = view.bounds.inset(by: view.safeAreaInsets)
    }

    func adaptivePresentationStyle(for controller: UIPresentationController, traitCollection: UITraitCollection) -> UIModalPresentationStyle { .none }

    /// The arrow has the colour of the page. And the page does not give way to a finger: it is as large as its popup, there is nothing to pull. As in Chrome, no scroll bar is drawn as long as all of it is in sight.
    private func takeColor() {
        guard popup else { return }
        let script = "(() => { if (!window.solenStill) { window.solenStill = new CSSStyleSheet(); document.adoptedStyleSheets.push(solenStill); const root = document.documentElement, look = () => { const all = root.scrollHeight <= innerHeight + 1 && root.scrollWidth <= innerWidth + 1; solenStill.replaceSync('html { overscroll-behavior: none' + (all ? '; scrollbar-width: none' : '') + ' }') }; new ResizeObserver(look).observe(root); addEventListener('resize', look); look() } for (const one of [document.body, document.documentElement]) { const c = one && getComputedStyle(one).backgroundColor.match(/[\\d.]+/g); if (c && (c[3] ?? 1) > 0) return c.slice(0, 3).join(' ') } return matchMedia('(prefers-color-scheme: dark)').matches && getComputedStyle(document.documentElement).colorScheme.includes('dark') ? '18 18 18' : '255 255 255' })()"
        page.runScript?(script) { [weak self] answer in
            let parts = answer.trimmingCharacters(in: .init(charactersIn: "\"")).split(separator: " ").compactMap { Double($0) }
            guard let self, parts.count == 3 else { return }
            color = parts.map { $0 / 255 }
            keepLook()
        }
    }

    /// The page has another size, or tells its first one.
    func fit() {
        guard popup, let wanted else { return }
        if wanted != preferredContentSize {
            preferredContentSize = wanted
            if sized != nil { page.view.frame.size = wanted }
        }
        settle()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // Also gone if the sheet below it was dismissed; the panel beside the page is a child.
        let front = navigationController ?? self
        if front.isBeingDismissed || (front.presentingViewController == nil && front.parent == nil) { close() }
    }

    func close() {
        guard !closed else { return }
        closed = true
        controller?.extensionPages.removeAll { $0 === self }
        page.setShown(false)
        page.view.removeFromSuperview()
        page.close()
        onClose()
    }
}

// MARK: Notifications

/// A chrome.notifications message.
struct Banner {
    enum Event { case tapped, button(Int), closed(Bool) }
    let key, title, text: String
    let image: UIImage?
    let buttons: [String]
    let stays: Bool
    let event: (Event) -> Void
}

final class BannerView: UIVisualEffectView {
    let banner: Banner

    init(_ banner: Banner, remove: @escaping (BannerView, Bool) -> Void) {
        self.banner = banner
        super.init(effect: UIBlurEffect(style: .systemThickMaterial))
        layer.cornerRadius = 24
        clipsToBounds = true
        let image = UIImageView(image: banner.image ?? UIImage(systemName: "puzzlepiece.extension"))
        image.contentMode = .scaleAspectFit
        image.widthAnchor.constraint(equalToConstant: 36).isActive = true
        image.heightAnchor.constraint(equalToConstant: 36).isActive = true
        func label(_ text: String, _ style: UIFont.TextStyle, _ lines: Int) -> UILabel {
            let label = UILabel()
            label.text = text
            label.font = .preferredFont(forTextStyle: style)
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = lines
            return label
        }
        let close = UIButton(type: .close, primaryAction: UIAction { [weak self] _ in if let self { remove(self, true) } })
        close.setContentHuggingPriority(.required, for: .horizontal)
        let head = UIStackView(arrangedSubviews: [image, UIStackView(arrangedSubviews: [label(banner.title, .headline, 2), label(banner.text, .subheadline, 5)]), close])
        (head.arrangedSubviews[1] as? UIStackView)?.axis = .vertical
        head.spacing = 12
        head.alignment = .top
        let stack = UIStackView(arrangedSubviews: [head])
        stack.axis = .vertical
        stack.spacing = 10
        if !banner.buttons.isEmpty {
            let row = UIStackView(arrangedSubviews: banner.buttons.enumerated().map { index, title in
                var look = UIButton.Configuration.gray()
                look.title = title
                look.cornerStyle = .capsule
                return UIButton(configuration: look, primaryAction: UIAction { [weak self] _ in
                    banner.event(.button(index))
                    if let self { remove(self, true) }
                })
            })
            row.spacing = 8
            row.distribution = .fillEqually
            stack.addArrangedSubview(row)
        }
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 14), stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -14),
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16), stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
        ])
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        self.remove = remove
    }

    required init?(coder: NSCoder) { fatalError() }
    private var remove: (BannerView, Bool) -> Void = { _, _ in }
    @objc private func tapped() {
        banner.event(.tapped)
        remove(self, true)
    }
}

extension BrowserController {
    func showBanner(_ banner: Banner) {
        hideBanner(banner.key)
        guard UIApplication.shared.applicationState == .active else {
            // Solen is not in front: iOS shows it. A tap opens Solen, but the extension does not hear of it.
            let content = UNMutableNotificationContent()
            content.title = banner.title
            content.body = banner.text
            return UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: banner.key, content: content, trigger: nil))
        }
        let view = BannerView(banner) { [weak self] view, byUser in self?.remove(view, byUser) }
        banners.append(view)
        if banners.count > 3 { remove(banners[0], false) }
        self.view.addSubview(view)
        layoutBanners()
        UIAccessibility.post(notification: .announcement, argument: banner.title + ". " + banner.text)
        if !banner.stays { DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self, weak view] in if let view { self?.remove(view, false) } } }
    }

    /// Without telling the extension.
    func hideBanner(_ key: String) {
        for view in banners where view.banner.key == key { view.removeFromSuperview() }
        banners.removeAll { $0.banner.key == key }
    }

    private func remove(_ view: BannerView, _ byUser: Bool) {
        guard banners.contains(where: { $0 === view }) else { return }
        banners.removeAll { $0 === view }
        view.banner.event(.closed(byUser))
        UIView.animate(withDuration: 0.25) { view.alpha = 0 } completion: { _ in view.removeFromSuperview() }
        layoutBanners()
    }

    func layoutBanners() {
        guard !banners.isEmpty else { return }
        let width = min(view.bounds.width - 24, 400)
        var y = topEdge + 8
        for banner in banners {
            let height = banner.contentView.systemLayoutSizeFitting(CGSize(width: width, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel).height
            banner.frame = CGRect(x: isWide ? view.bounds.maxX - view.safeAreaInsets.right - width - 12 : (view.bounds.width - width) / 2, y: y, width: width, height: height)
            y += height + 8
        }
    }
}

// MARK: Installing and managing

private struct PowerList: View {
    let powers: Powers
    var body: some View {
        let sentences = powers.sentences
        if sentences.isEmpty { Label(L("Needs no special permissions"), systemImage: "checkmark.circle") }
        ForEach(sentences, id: \.text) { Label($0.text, systemImage: $0.symbol) }
    }
}

struct InstallView: View {
    let question: Question
    let done: (Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 14) {
                    if let icon = question.icon {
                        AsyncImage(url: icon) { $0.resizable().scaledToFit() } placeholder: { Color.clear }.frame(width: 64, height: 64)
                    } else { Icon(image: question.image, name: question.title.trimmingCharacters(in: .punctuationCharacters), size: 64, tiled: false) }
                    Text(question.title).font(.title3.bold()).multilineTextAlignment(.center)
                    VStack(alignment: .leading, spacing: 12) {
                        Text(L("It can:")).font(.subheadline).foregroundStyle(.secondary)
                        PowerList(powers: question.powers)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(24)
            }
            HStack(spacing: 12) {
                Button { dismiss() } label: { Text(L("Cancel")).frame(maxWidth: .infinity) }.buttonStyle(.bordered)
                Button { done(true); dismiss() } label: { Text(question.accept).frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
            .padding([.horizontal, .bottom], 20)
        }
        .onDisappear { done(false) }
    }
}

struct ExtensionList: View {
    @ObservedObject var extensions: Extensions
    @Environment(\.dismiss) private var dismiss
    @State private var choosing = false
    /// iOS lets one choose either files or folders: where folders are allowed, files are not.
    @State private var choosesFolder = false

    var body: some View {
        List {
            ForEach(extensions.list) { one in
                NavigationLink { ExtensionDetails(extensions: extensions, id: one.id) } label: {
                    HStack(spacing: 12) {
                        Icon(image: one.icon, name: one.name, size: 32, tiled: false)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(one.name).lineLimit(1)
                            if extensions.waiting[one.id] != nil {
                                Text(L("A new version needs your permission")).font(.caption).foregroundStyle(.orange)
                            } else if !one.about.isEmpty { Text(one.about).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                        }
                        Spacer(minLength: 0)
                        Toggle(one.name, isOn: Binding(get: { one.enabled }, set: { extensions.setEnabled(one, $0) })).labelsHidden()
                    }
                    // Otherwise the row is only a switch for VoiceOver, without a way to the details, which have the switch too.
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(one.name)
                    .accessibilityValue(one.enabled ? L("On") : L("Off"))
                }
            }
            Section {
                Button(L("Open the Chrome Web Store"), systemImage: "bag") { dismiss(); extensions.openStore() }
                Button(L("Add from a File"), systemImage: "doc.zipper") { choosesFolder = false; choosing = true }
                Button(L("Add from a Folder"), systemImage: "folder") { choosesFolder = true; choosing = true }
            }
        }
        .overlay { if extensions.list.isEmpty { ContentUnavailableView(L("No extensions yet"), systemImage: "puzzlepiece.extension").allowsHitTesting(false) } }
        .navigationTitle(L("Extensions"))
        .choosesFile($choosing, choosesFolder ? [.folder] : [.zip, UTType(filenameExtension: "crx") ?? .data], extensions.install)
    }
}

struct ExtensionDetails: View {
    @ObservedObject var extensions: Extensions
    let id: String
    /// Not inside the list of all extensions.
    var alone = false
    @Environment(\.dismiss) private var dismiss
    @State private var removing = false

    var body: some View {
        if let one = extensions.find(id) {
            Form {
                Section {
                    HStack(spacing: 14) {
                        Icon(image: one.icon, name: one.name, size: 48, tiled: false)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(one.name).font(.headline)
                            Text(L("Version") + " " + one.version).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if !one.about.isEmpty { Text(one.about).font(.subheadline) }
                }
                Section {
                    Toggle(L("On"), isOn: Binding(get: { one.enabled }, set: { extensions.setEnabled(one, $0) }))
                    if one.actionKey != nil { Toggle(L("Pin to the Address Bar"), isOn: Binding(get: { extensions.isPinned(one) }, set: { extensions.setPinned(one, $0) })) }
                    if let allowed = one.userScripts { Toggle(L("Allow User Scripts"), isOn: Binding(get: { allowed }, set: { extensions.setUserScripts(one, $0) })) }
                    if one.options != nil, one.enabled { Button(L("Options"), systemImage: "slider.horizontal.3") { extensions.openOptions(one) } }
                    if extensions.waiting[id] != nil { Button(L("Review the New Version"), systemImage: "arrow.down.app") { extensions.review(one) } }
                }
                Section {
                    Toggle(L("Allow in Private Tabs"), isOn: Binding(get: { one.seesPrivate }, set: { extensions.setPrivate(one, $0) }))
                } footer: { Text(L("It works there with the same settings and permissions. Solen does not keep what you do in private tabs, but this extension may.")) }
                Section {
                    Toggle(L("Work in the Background"), isOn: Binding(get: { extensions.worksInBackground(one) == true }, set: { extensions.setWorksInBackground(one, $0) }))
                } footer: { Text(L("While one of its pages is open, the extension keeps working at full speed, even when the screen is locked. This uses more power.")) }
                Section(L("It can:")) { PowerList(powers: Powers(one.manifest)) }
                if one.commands.contains(where: { !$0.shown.isEmpty }) {
                    Section(L("Keyboard Shortcuts")) {
                        ForEach(one.commands.filter { !$0.shown.isEmpty }, id: \.name) { LabeledContent($0.title, value: $0.shown) }
                    }
                }
                Section {
                    Button(L("Remove Extension"), role: .destructive) { removing = true }
                        .confirmationDialog(L("The extension and its data are removed."), isPresented: $removing, titleVisibility: .visible) {
                            Button(L("Remove Extension"), role: .destructive) { dismiss(); extensions.remove(one) }
                        }
                }
            }
            .navigationTitle(one.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { if alone { ToolbarItem(placement: .topBarTrailing) { Button(L("Done")) { dismiss() } } } }
        }
    }
}

extension Extensions {
    func openStore() { _ = model.add(Self.storeAddress) }
}
