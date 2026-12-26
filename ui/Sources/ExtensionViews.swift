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

    /// How many pinned extensions the screen has room for: a small iPhone 1, a wide one or a narrow window 3, an iPad up to 6.
    var pinLimit: Int { view.bounds.width >= 1000 ? 6 : view.bounds.width >= 600 ? 3 : downloaded ? 0 : 1 }

    /// Pinned extensions and the button for all of them: beside the address, or inside its capsule where space is short.
    func updateExtensions() {
        let extensions = model.extensions
        guard isViewLoaded, !extensions.isEmpty || !extensionLooks.isEmpty || !extensionBar.isHidden else { return }
        let inside = view.bounds.width < 600, usable = !extensions.isEmpty && model.current?.isPrivate == false
        let looks = usable ? extensions.pinned.prefix(pinLimit).map(extensions.look) : []
        extensionBar.isHidden = !usable
        if inside != extensionsInside {
            extensionsInside = inside
            extensionBar.arrangedSubviews.forEach { $0.removeFromSuperview() }
            extensionLooks = []
            extensionBar.spacing = inside ? 0 : 8
            if inside { addressBar.leading = extensionBar } else { addressBar.leading = nil; placeExtensionBar() }
        }
        // The last button stays: its menu may be open while extensions are pinned.
        if extensionBar.arrangedSubviews.isEmpty { extensionBar.addArrangedSubview(allExtensionsButton()) }
        if looks.map(\.id) != extensionLooks.map(\.id) {
            extensionBar.arrangedSubviews.dropLast().forEach { $0.removeFromSuperview() }
            for (index, look) in looks.enumerated() { extensionBar.insertArrangedSubview(button(look.id), at: index) }
            extensionLooks = []
        }
        if inside { addressBar.setNeedsLayout() }
        guard looks != extensionLooks else { return }
        extensionLooks = looks
        for case let (look, button as UIButton) in zip(looks, extensionBar.arrangedSubviews) {
            button.configuration?.image = extensions.picture(look, size: inside ? 24 : 28)
            button.accessibilityLabel = look.title
            button.accessibilityValue = look.badge
            button.isEnabled = look.enabled
        }
    }

    private func plainButton(_ action: UIAction?) -> UIButton {
        let button = UIButton(configuration: extensionsInside ? .plain() : .glass(), primaryAction: action)
        button.configuration?.cornerStyle = .capsule
        button.configuration?.contentInsets = .zero
        button.widthAnchor.constraint(equalToConstant: extensionsInside ? 36 : 48).isActive = true
        button.heightAnchor.constraint(equalToConstant: 48).isActive = true
        return button
    }

    private func allExtensionsButton() -> UIButton {
        let button = plainButton(nil)
        button.configuration?.image = UIImage(systemName: "puzzlepiece.extension", withConfiguration: UIImage.SymbolConfiguration(scale: extensionsInside ? .medium : .large))
        button.configuration?.baseForegroundColor = extensionsInside ? .secondaryLabel : .label
        button.accessibilityLabel = L("Extensions")
        button.showsMenuAsPrimaryAction = true
        button.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] done in done(self?.extensionItems() ?? []) }])
        return button
    }

    /// Every extension with what it does here, and the way to pin and manage them.
    private func extensionItems() -> [UIMenuElement] {
        let extensions = model.extensions, limit = pinLimit
        let pins = extensions.buttons.map { one in
            UIAction(title: one.name, image: extensions.picture(extensions.look(of: one), size: 24), attributes: .keepsMenuPresented, state: extensions.isPinned(one) ? .on : .off) { action in
                extensions.setPinned(one, !extensions.isPinned(one))
                action.state = extensions.isPinned(one) ? .on : .off
            }
        }
        let title = limit == 0 ? L("Pin to the Address Bar") : L("Pin to the Address Bar") + " (" + String(format: L("%d fit here"), limit) + ")"
        return extensionStrip() + [UIMenu(options: .displayInline, children: (pins.isEmpty ? [] : [UIMenu(title: title, image: UIImage(systemName: "pin"), children: pins)]) + [
            UIAction(title: L("Manage Extensions"), image: UIImage(systemName: "puzzlepiece.extension")) { [weak self] _ in self?.showPanel(.extensions) },
        ])]
    }

    private func button(_ id: String) -> UIButton {
        let button = plainButton(UIAction { [model] _ in if let one = model.extensions.find(id) { model.extensions.click(one) } })
        button.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] done in
            guard let self, let one = model.extensions.find(id), let tab = model.current else { return done([]) }
            done(entries(one, contexts: ["action", "browser_action", "page_action", "page"], tab: tab) + [UIMenu(options: .displayInline, children: manage(one))])
        }])
        return button
    }

    private func manage(_ one: Extension) -> [UIMenuElement] {
        let extensions = model.extensions
        var items: [UIMenuElement] = []
        if one.options != nil { items.append(UIAction(title: L("Options"), image: UIImage(systemName: "slider.horizontal.3")) { _ in extensions.openOptions(one) }) }
        items.append(UIAction(title: L("Unpin"), image: UIImage(systemName: "pin.slash")) { _ in extensions.setPinned(one, false) })
        items.append(UIAction(title: L("Manage Extensions"), image: UIImage(systemName: "puzzlepiece.extension")) { [weak self] _ in self?.showPanel(.extensions) })
        return items
    }

    /// A row of icons for extensions that have no button on screen, and what they add for this page.
    private func extensionStrip() -> [UIMenuElement] {
        let extensions = model.extensions
        guard !extensions.isEmpty, let tab = model.current, !tab.isPrivate else { return [] }
        let hidden = extensions.buttons.filter { one in !extensionLooks.contains { $0.id == one.id } }
        var parts: [UIMenuElement] = []
        for start in stride(from: 0, to: hidden.count, by: 4) {
            let row = hidden[start..<min(start + 4, hidden.count)].map { one in
                let look = extensions.look(of: one)
                let action = UIAction(title: look.badge.isEmpty ? one.name : one.name + ", " + look.badge, image: extensions.picture(look, size: 28), attributes: look.enabled ? [] : .disabled) { _ in extensions.click(one) }
                action.accessibilityLabel = look.title
                return action
            }
            let menu = UIMenu(options: .displayInline, children: row)
            menu.preferredElementSize = .small
            parts.append(menu)
        }
        let more = hidden.compactMap { one -> UIMenu? in
            let items = entries(one, contexts: ["action", "browser_action", "page_action", "page"], tab: tab)
            return items.isEmpty ? nil : UIMenu(title: one.name, image: extensions.picture(extensions.look(of: one), size: 24), children: items)
        }
        if !more.isEmpty { parts.append(UIMenu(title: L("From Extensions"), image: UIImage(systemName: "puzzlepiece.extension"), children: more)) }
        return parts
    }

    /// What extensions add to the menu of a link or image.
    func extensionMenu(link: String?, image: String?, tab: Tab) -> [UIMenuElement] {
        guard !tab.isPrivate, !tab.webKit else { return [] }
        let contexts = Set([link.map { _ in "link" }, image.map { _ in "image" }].compactMap { $0 })
        return model.extensions.list.filter(\.enabled).flatMap { one -> [UIMenuElement] in
            let items = entries(one, contexts: contexts, link: link, image: image, tab: tab)
            return items.count < 2 ? items : [UIMenu(title: one.name, image: one.icon.map { _ in model.extensions.picture(model.extensions.look(of: one), size: 24) }, children: items)]
        }
    }

    private func entries(_ one: Extension, below parent: Any? = nil, contexts: Set<String>, link: String? = nil, image: String? = nil, tab: Tab) -> [UIMenuElement] {
        var groups: [[UIMenuElement]] = [[]]
        for item in model.extensions.menu(one, below: parent, contexts: contexts, link: link, image: image, tab: tab) {
            if item["type"] as? String == "separator" { groups.append([]); continue }
            let title = one.files.localized(item["title"] as? String ?? "").replacingOccurrences(of: "%s", with: "").replacingOccurrences(of: "&", with: "")
            let below = entries(one, below: item["id"], contexts: contexts, link: link, image: image, tab: tab)
            if !below.isEmpty { groups[groups.count - 1].append(UIMenu(title: title, children: below)); continue }
            let action = UIAction(title: title, attributes: item["enabled"] as? Bool == false ? .disabled : [], state: item["checked"] as? Bool == true ? .on : .off) { [model] _ in
                model.extensions.choose(item, one, link: link, image: image, tab: tab)
            }
            groups[groups.count - 1].append(action)
        }
        groups.removeAll(where: \.isEmpty)
        return groups.count < 2 ? groups.first ?? [] : groups.map { UIMenu(options: .displayInline, children: $0) }
    }

    // MARK: Pages

    /// A popover at the button on iPad, a sheet on iPhone.
    func showPopup(_ address: String, of one: Extension) {
        closePopup(animated: false)
        guard let page = model.engine.openExtensionPage?(address, popup: true) else { return }
        let popup = ExtensionPage(page, of: one, popup: true, controller: self)
        popup.modalPresentationStyle = .popover
        let source = extensionLooks.firstIndex { $0.id == one.id }.map { extensionBar.arrangedSubviews[$0] } ?? extensionBar.arrangedSubviews.last ?? menuButton
        popup.popoverPresentationController?.sourceView = source
        popup.popoverPresentationController?.sourceRect = source.bounds
        let sheet = popup.popoverPresentationController?.adaptiveSheetPresentationController
        sheet?.detents = [.custom { [weak popup] room in min(popup?.preferredContentSize.height ?? 400, room.maximumDetentValue) }, .large()]
        sheet?.prefersGrabberVisible = true
        sheet?.prefersScrollingExpandsWhenScrolledToEdge = false
        presentOnTop(popup)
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
        } else if let below = content.presentingViewController { below.dismiss(animated: true) } else { content.close() }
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
final class ExtensionPage: UIViewController {
    let page: any SolenTab, one: Extension, popup: Bool
    var isPanel = false, closed = false, scaled = false
    var onClose: () -> Void = {}
    private weak var controller: BrowserController?

    init(_ page: any SolenTab, of one: Extension, popup: Bool, controller: BrowserController) {
        self.page = page
        self.one = one
        self.popup = popup
        self.controller = controller
        super.init(nibName: nil, bundle: nil)
        controller.extensionPages.append(self)
        if popup { preferredContentSize = CGSize(width: 320, height: 240) }
        fit()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        view.addSubview(page.view)
        page.setShown(true)
        page.focus()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        page.view.frame = view.bounds.inset(by: view.safeAreaInsets)
    }

    /// Chrome's limits for popups.
    func fit() {
        let size = page.contentSize
        guard popup, size.width > 0, size.height > 0 else { return }
        let wanted = CGSize(width: min(max(size.width, 25), 800), height: min(max(size.height, 25), 600))
        guard wanted != preferredContentSize else { return }
        preferredContentSize = wanted
        popoverPresentationController?.adaptiveSheetPresentationController.invalidateDetents()
        // Engines without patch 0033 open popups at a quarter of their size. Remove this with the next engine.
        guard !scaled, let debugger = Debugger(page) else { return }
        scaled = true
        Task { @MainActor in
            _ = await debugger.send("Emulation.setPageScaleFactor", ["pageScaleFactor": 1], within: 2)
            debugger.end()
        }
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
        var y = view.safeAreaInsets.top + (isWide ? 108 : 8)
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
                    } else { Icon(image: question.image, name: question.title, size: 64) }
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

    var body: some View {
        List {
            ForEach(extensions.list) { one in
                NavigationLink { ExtensionDetails(extensions: extensions, id: one.id) } label: {
                    HStack(spacing: 12) {
                        Icon(image: one.icon, name: one.name, size: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(one.name).lineLimit(1)
                            if extensions.waiting[one.id] != nil {
                                Text(L("A new version needs your permission")).font(.caption).foregroundStyle(.orange)
                            } else if !one.about.isEmpty { Text(one.about).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                        }
                        Spacer(minLength: 0)
                        Toggle(one.name, isOn: Binding(get: { one.enabled }, set: { extensions.setEnabled(one, $0) })).labelsHidden()
                    }
                }
            }
            Section {
                Button(L("Open the Chrome Web Store"), systemImage: "bag") { dismiss(); extensions.openStore() }
                Button(L("Add from a File"), systemImage: "folder") { choosing = true }
            }
        }
        .overlay { if extensions.list.isEmpty { ContentUnavailableView(L("No extensions yet"), systemImage: "puzzlepiece.extension").allowsHitTesting(false) } }
        .navigationTitle(L("Extensions"))
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.zip, .folder, UTType(filenameExtension: "crx") ?? .data]) { result in
            if case let .success(file) = result { extensions.install(from: file) }
        }
    }
}

private struct ExtensionDetails: View {
    @ObservedObject var extensions: Extensions
    let id: String
    @Environment(\.dismiss) private var dismiss
    @State private var removing = false

    var body: some View {
        if let one = extensions.find(id) {
            Form {
                Section {
                    HStack(spacing: 14) {
                        Icon(image: one.icon, name: one.name, size: 48)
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
                    if one.options != nil, one.enabled { Button(L("Options"), systemImage: "slider.horizontal.3") { extensions.openOptions(one) } }
                    if extensions.waiting[id] != nil { Button(L("Review the New Version"), systemImage: "arrow.down.app") { extensions.review(one) } }
                }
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
        }
    }
}

extension Extensions {
    /// The store offers its button only to a desktop browser.
    func openStore() {
        let page = model.add(Self.storeAddress).page
        if page?.desktopSite == false { page?.desktopSite = true }
    }
}
