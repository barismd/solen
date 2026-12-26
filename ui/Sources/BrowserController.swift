import QuickLook
import SwiftUI
import UIKit

/// iPhone: the page with a floating bar below. iPad: tabs and bar above the page.
final class BrowserController: UIViewController {
    let model: Model
    private let pageArea = UIView()
    private let bar = UIView()
    let extensionBar = UIStackView()
    var extensionLooks: [Extensions.Look] = []
    var extensionsInside = false
    /// The PDF file on show.
    fileprivate var document: URL?
    /// Something was downloaded since the start, so the bar has a button for it.
    var downloaded = false { didSet { view.setNeedsLayout() } }
    var extensionPages: [ExtensionPage] = []
    var sidePanel: UINavigationController?
    weak var tools: DeveloperTools?
    var banners: [BannerView] = []
    let addressBar = AddressBar()
    private let backButton = UIButton(configuration: .glass())
    private let forwardButton = UIButton(configuration: .glass())
    private let downloadsButton = UIButton(configuration: .glass())
    private let tabsButton = UIButton(configuration: .glass())
    let menuButton = UIButton(configuration: .glass())
    private let row = UIStackView()
    private lazy var strip = UIHostingController(rootView: TabStrip(model: model))
    private var failure: UIHostingController<Failure>?
    private lazy var startPage = UIHostingController(rootView: StartPage(model: model, open: { [weak self] in self?.submit($0) }))
    private lazy var suggestions = UIHostingController(rootView: Suggestions(pages: [], open: { [weak self] in self?.submit($0) }, search: { [weak self] text in self.map { $0.submit($0.model.search(for: text)) } }))
    private var asking: Task<Void, Never>?
    private let watcher = LoginWatcher()
    private lazy var offer = UIHostingController(rootView: LoginOffer { [watcher] login in Task { if let login { await watcher.fill(login) } else { await watcher.fillDetails() } } })
    private var refused: Set<Login> = []
    let translation = PageTranslation()
    private lazy var translator = UIHostingController(rootView: TranslationHost(translation: translation))
    private var findBar: FindBar?
    private weak var shownPage: UIView?
    private weak var stoppedTab: Tab?
    private var fullscreen = false
    private var appearance: (any UITraitChangeRegistration)?
    private var keyboard: CGFloat = 0

    init(model: Model) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
        model.onChange = { [weak self] in self?.update() }
        model.extensions.screen = self
    }

    required init?(coder: NSCoder) { fatalError() }

    var pageSize: CGSize { pageArea.bounds.size }
    var isWide: Bool { traitCollection.horizontalSizeClass == .regular && view.bounds.width >= 600 }
    private var isLow: Bool { traitCollection.verticalSizeClass == .compact }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        view.addSubview(pageArea)
        for child in [startPage, suggestions, strip] as [UIViewController] {
            addChild(child)
            view.addSubview(child.view)
            child.didMove(toParent: self)
        }
        addChild(offer)
        offer.view.backgroundColor = .clear
        offer.view.isHidden = true
        offer.safeAreaRegions = []
        view.addSubview(offer.view)
        offer.didMove(toParent: self)
        watcher.onOffer = { [weak self] logins in
            guard let self, offer.rootView.logins != logins else { return }
            offer.rootView.logins = logins
            showOffer()
        }
        watcher.onDetails = { [weak self] there in
            guard let self, offer.rootView.details != there, !there || Details.saved != Details() else { return }
            offer.rootView.details = there
            showOffer()
        }
        watcher.onProblem = { [weak self] in self?.showNote($0) }
        watcher.onSave = { [weak self] login, save in
            guard let self, !refused.contains(login) else { return }
            ask(L("Save Password?"), login.user.isEmpty ? login.host : login.user + "\n" + login.host, accept: L("Save"), refuse: L("Not Now")) { [weak self] accepted, _ in
                if accepted { save() } else { self?.refused.insert(login) }
            }
        }
        translation.onProblem = { [weak self] in self?.showNote($0) }
        addChild(translator)
        translator.view.isUserInteractionEnabled = false
        translator.view.backgroundColor = .clear
        view.insertSubview(translator.view, at: 0)
        translator.didMove(toParent: self)
        strip.view.backgroundColor = .clear
        strip.safeAreaRegions = []
        suggestions.view.isHidden = true
        view.addSubview(bar)
        bar.addSubview(row)
        row.spacing = 8
        row.alignment = .center
        extensionBar.spacing = 8
        extensionBar.isHidden = true
        for item in [backButton, forwardButton, addressBar, extensionBar, downloadsButton, tabsButton, menuButton] { row.addArrangedSubview(item) }

        func set(_ button: UIButton, _ symbol: String, _ name: String, _ action: @escaping () -> Void) {
            button.configuration?.image = UIImage(systemName: symbol)
            button.configuration?.cornerStyle = .capsule
            button.configuration?.baseForegroundColor = .label
            button.accessibilityLabel = L(name)
            button.addAction(UIAction { _ in action() }, for: .primaryActionTriggered)
            button.widthAnchor.constraint(equalToConstant: 48).isActive = true
            button.heightAnchor.constraint(equalToConstant: 48).isActive = true
            button.setContentHuggingPriority(.required, for: .horizontal)
        }
        set(backButton, "chevron.backward", "Back") { [weak self] in self?.model.current?.page?.goBack() }
        set(forwardButton, "chevron.forward", "Forward") { [weak self] in self?.model.current?.page?.goForward() }
        set(downloadsButton, "arrow.down.circle", "Downloads") { [weak self] in self?.showPanel(.downloads) }
        set(tabsButton, "square.on.square", "Tabs") { [weak self] in self?.showTabs() }
        set(menuButton, "ellipsis", "Menu") {}
        menuButton.showsMenuAsPrimaryAction = true
        menuButton.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] done in done(self?.menuItems() ?? []) }])

        addressBar.onSubmit = { [weak self] in self?.submit($0) }
        addressBar.onEdit = { [weak self] in self?.edited($0) }
        addressBar.onReload = { [weak self] in
            guard let tab = self?.model.current else { return }
            if tab.loading { tab.page?.stop() } else { tab.page?.reload() }
        }
        addressBar.onSwipe = { [weak self] in self?.step($0) }

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(keyboardChanged), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        center.addObserver(self, selector: #selector(memoryLow), name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
        registerForTraitChanges([UITraitHorizontalSizeClass.self, UITraitVerticalSizeClass.self]) { (self: Self, _) in self.view.setNeedsLayout() }
        update()
    }

    // The scene, unlike this view, always has the system's style: private tabs make the view dark.
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        view.window?.tintColor = .solen
        guard appearance == nil else { return }
        appearance = view.window?.windowScene?.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [model] (_: UIWindowScene, _) in model.engine.appearanceDidChange?() }
        model.engine.appearanceDidChange?()
    }

    @objc private func memoryLow() { model.unload(keeping: 0) }

    @objc private func keyboardChanged(_ note: Notification) {
        guard let end = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        keyboard = max(0, view.bounds.maxY - view.convert(end, from: nil).minY)
        UIView.animate(withDuration: 0.25) { self.view.setNeedsLayout(); self.view.layoutIfNeeded() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let safe = view.bounds.inset(by: view.safeAreaInsets)
        let editing = !suggestions.view.isHidden || findBar != nil
        // An iPhone held upright has room for the address only without buttons that do nothing.
        backButton.isHidden = !isWide && !isLow && (editing || !backButton.isEnabled)
        forwardButton.isHidden = !(isWide || isLow)
        tabsButton.isHidden = findBar != nil
        downloadsButton.isHidden = !downloaded || (!isWide && editing)
        strip.view.isHidden = !isWide || fullscreen
        bar.isHidden = fullscreen
        if fullscreen {
            pageArea.frame = view.bounds
        } else if isWide {
            strip.view.frame = CGRect(x: safe.minX, y: safe.minY, width: safe.width, height: 40)
            bar.frame = CGRect(x: safe.minX, y: safe.minY + 40, width: safe.width, height: 60)
            pageArea.frame = CGRect(x: safe.minX, y: bar.frame.maxY, width: safe.width, height: view.bounds.maxY - bar.frame.maxY)
        } else {
            let bottom = editing && keyboard > 0 ? view.bounds.maxY - keyboard : max(safe.maxY, view.bounds.maxY - 20)
            bar.frame = CGRect(x: safe.minX, y: bottom - 60, width: safe.width, height: 60)
            pageArea.frame = CGRect(x: safe.minX, y: safe.minY, width: safe.width, height: max(safe.maxY, view.bounds.maxY - 20) - 60 - safe.minY)
        }
        if let panel = sidePanel?.view {
            panel.isHidden = !isWide || fullscreen
            if !panel.isHidden {
                pageArea.frame.size.width -= 360
                panel.frame = CGRect(x: pageArea.frame.maxX, y: pageArea.frame.minY, width: 360, height: pageArea.frame.height)
            }
        }
        if let tools, let panel = tools.navigationController, panel.parent === self {
            panel.view.isHidden = !isWide || fullscreen || model.current !== tools.examined
            if !panel.view.isHidden {
                let height = (pageArea.frame.height * 0.5).rounded()
                pageArea.frame.size.height -= height
                panel.view.frame = CGRect(x: pageArea.frame.minX, y: pageArea.frame.maxY, width: pageArea.frame.width, height: height)
            }
        }
        updateExtensions()
        layoutBanners()
        row.frame = bar.bounds.insetBy(dx: 12, dy: 6)
        shownPage?.frame = pageArea.bounds
        startPage.view.frame = pageArea.frame
        failure?.view.frame = pageArea.frame
        suggestions.view.frame = isWide
            ? CGRect(x: safe.minX + 80, y: bar.frame.maxY, width: safe.width - 160, height: min(suggestions.rootView.height, view.bounds.height - keyboard - bar.frame.maxY - 12))
            : CGRect(x: 0, y: 0, width: view.bounds.width, height: bar.frame.minY)
        if !offer.view.isHidden {
            let size = offer.sizeThatFits(in: CGSize(width: 320, height: 60))
            offer.view.frame = CGRect(x: isWide ? pageArea.frame.maxX - size.width - 16 : (view.bounds.width - size.width) / 2, y: isWide ? bar.frame.maxY + 10 : bar.frame.minY - size.height - 10, width: size.width, height: size.height)
        }
        findBar?.frame = addressBar.convert(addressBar.bounds, to: bar)
    }

    private func showOffer() {
        offer.view.isHidden = offer.rootView.logins.isEmpty && !offer.rootView.details
        view.setNeedsLayout()
    }

    private func update() {
        guard isViewLoaded, let tab = model.current else { return }
        if shownPage !== tab.page?.view {
            shownPage?.removeFromSuperview()
            if let page = tab.page?.view {
                page.frame = pageArea.bounds
                pageArea.addSubview(page)
                shownPage = page
            }
            endFind()
        }
        startPage.view.isHidden = !tab.address.isEmpty || !suggestions.view.isHidden
        showFailure(of: tab)
        backButton.isEnabled = tab.canGoBack
        forwardButton.isEnabled = tab.canGoForward
        let extensionID = tab.address.hasPrefix("chrome-extension:") ? URL(string: tab.address)?.host() : nil
        addressBar.show(tab, of: extensionID.flatMap(model.extensions.find))
        askNext()
        watcher.look(at: tab)
        view.setNeedsLayout()
        overrideUserInterfaceStyle = tab.isPrivate ? .dark : .unspecified
        if !tab.crashed { stoppedTab = nil } else if stoppedTab !== tab, presentedViewController == nil {
            stoppedTab = tab
            tellStopped(tab)
        }
    }

    private func showFailure(of tab: Tab) {
        let wanted = tab.failure != 0 && !tab.address.isEmpty
        if let failure, !wanted || failure.rootView.tab !== tab {
            failure.willMove(toParent: nil)
            failure.view.removeFromSuperview()
            failure.removeFromParent()
            self.failure = nil
        }
        guard wanted, failure == nil else { return }
        let page = UIHostingController(rootView: Failure(tab: tab))
        addChild(page)
        view.insertSubview(page.view, aboveSubview: pageArea)
        page.didMove(toParent: self)
        failure = page
    }

    /// The page crashed or needed more memory than the engine has here.
    private func tellStopped(_ tab: Tab) {
        let alert = UIAlertController(title: L("This page stopped"), message: L("It may need too much memory."), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L("Reload"), style: .default) { _ in tab.page?.reload() })
        if !tab.webKit { alert.addAction(UIAlertAction(title: L("Open with WebKit"), style: .default) { [model] _ in model.switchEngine(tab) }) }
        alert.addAction(UIAlertAction(title: L("Cancel"), style: .cancel))
        present(alert, animated: true)
    }

    func placeExtensionBar() { row.insertArrangedSubview(extensionBar, at: (row.arrangedSubviews.firstIndex(of: addressBar) ?? 0) + 1) }

    // MARK: Documents

    /// The engine cannot draw PDF files, so they are downloaded and the system shows them, with search and sharing.
    func showDocument(_ path: String) -> Bool {
        guard path.lowercased().hasSuffix(".pdf"), presentedViewController == nil, UIApplication.shared.applicationState == .active else { return false }
        let preview = QLPreviewController()
        document = URL(filePath: path)
        preview.dataSource = self
        present(preview, animated: true)
        return true
    }

    // MARK: Full screen

    func setFullscreen(_ on: Bool, for page: any SolenTab) {
        guard page === model.current?.page || !on else { return }
        fullscreen = on
        view.backgroundColor = on ? .black : .systemBackground
        setNeedsStatusBarAppearanceUpdate()
        setNeedsUpdateOfHomeIndicatorAutoHidden()
        startPage.view.isHidden = on || model.current?.address.isEmpty == false
        view.setNeedsLayout()
        view.layoutIfNeeded()
    }

    /// What a page in full screen asked for.
    var orientations = UIInterfaceOrientationMask.all {
        didSet {
            guard orientations != oldValue else { return }
            setNeedsUpdateOfSupportedInterfaceOrientations()
            view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: orientations)) { _ in }
        }
    }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        orientations != .all ? orientations : traitCollection.userInterfaceIdiom == .pad ? .all : .allButUpsideDown
    }

    override var prefersStatusBarHidden: Bool { fullscreen }
    override var prefersHomeIndicatorAutoHidden: Bool { fullscreen }

    // MARK: Actions

    private func submit(_ text: String) {
        addressBar.endEditing()
        if model.extensions.entered(text) { return }
        guard let tab = model.current else { return }
        model.load(text, in: tab)
    }

    private func edited(_ text: String?) {
        asking?.cancel()
        // The last ones stay until there are new ones, so that the list does not jump.
        if text?.isEmpty != false || model.current?.isPrivate == true { suggestions.rootView.searches = [] }
        if model.extensions.typed(text) { suggestions.rootView.searches = []; return suggest([]) }
        suggest(text.map(model.suggestions))
        guard let text, !text.isEmpty else { return }
        asking = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, let found = await self?.model.searches(for: text), !Task.isCancelled, let self else { return }
            suggestions.rootView.searches = found
            suggest(suggestions.rootView.pages)
        }
    }

    /// Pages below the text in the address field; nil ends it.
    func suggest(_ found: [Page]?) {
        let pages = found ?? []
        suggestions.rootView.pages = pages
        suggestions.view.isHidden = found == nil || (isWide && pages.isEmpty && suggestions.rootView.searches.isEmpty)
        suggestions.view.layer.cornerRadius = isWide ? 22 : 0
        suggestions.view.clipsToBounds = true
        startPage.view.isHidden = model.current?.address.isEmpty == false || !suggestions.view.isHidden
        view.setNeedsLayout()
        UIView.animate(withDuration: 0.2) { self.view.layoutIfNeeded() }
    }

    private func step(_ by: Int) {
        guard let current = model.current, let index = model.tabs.firstIndex(where: { $0 === current }) else { return }
        let next = (by > 0 ? Array(model.tabs[(index + 1)...]) : model.tabs[..<index].reversed()).first { model.group(of: $0)?.collapsed != true }
        if let next { model.select(next) } else if by > 0, !current.address.isEmpty { model.open("") }
    }

    func showTabs() {
        let show = { [self] in
            let grid = UIHostingController(rootView: TabGrid(model: model, close: { [weak self] in self?.dismiss(animated: true) }))
            grid.modalPresentationStyle = .fullScreen
            grid.modalTransitionStyle = .crossDissolve
            present(grid, animated: true)
        }
        guard let tab = model.current, let page = tab.page, !tab.address.isEmpty else { return show() }
        page.snapshot(withWidth: 260) { image in
            if let image { tab.picture = image }
            show()
        }
    }

    func showPanel(_ panel: Panel) {
        let view = PanelView(model: model, panel: panel, open: { [weak self] address in
            self?.dismiss(animated: true)
            self?.submit(address)
        })
        top.present(UIHostingController(rootView: view), animated: true)
    }

    private func menuItems() -> [UIMenuElement] {
        guard let tab = model.current else { return [] }
        func item(_ name: String, _ symbol: String, on: Bool = false, stays: Bool = false, _ action: @escaping () -> Void) -> UIAction {
            UIAction(title: L(name), image: UIImage(systemName: symbol), attributes: stays ? .keepsMenuPresented : [], state: on ? .on : .off) { _ in action() }
        }
        /// Three beside each other with their names, so that everything fits without scrolling.
        func row(_ items: [UIMenuElement]) -> UIMenu {
            let row = UIMenu(options: .displayInline, children: items)
            row.preferredElementSize = .medium
            return row
        }
        var first = [item("New Tab", "plus.square") { [model] in model.open("") }, item("New Private Tab", "hand.raised") { [model] in model.open("", isPrivate: true) }]
        var page: [UIMenuElement] = []
        if !tab.address.isEmpty {
            first.append(item("Share", "square.and.arrow.up") { [weak self] in self?.share() })
            let marked = model.isBookmarked(tab.address)
            if tab.playing { page.append(item("Picture in Picture", "pip.enter") { tab.page?.enterPictureInPicture() }) }
            page.append(item(marked ? "Remove Bookmark" : "Add Bookmark", marked ? "bookmark.slash" : "bookmark") { [model] in model.toggleBookmark(tab) })
            if !tab.isPrivate { page.append(item("Add to Reading List", "eyeglasses") { [model] in model.addReading(tab.name, tab.address) }) }
            page.append(item("Find on Page", "magnifyingglass") { [weak self] in self?.beginFind() })
            page += pageTools(tab)
            var more: [UIMenuElement] = []
            if tab.zoom != nil {
                // Without the number: the menu stays open and would show an old one.
                let sizes = UIMenu(title: L("Page Zoom"), options: .displayInline, children: [
                    item("Smaller", "textformat.size.smaller", stays: true) { tab.changeZoom(by: -1) },
                    item("Actual Size", "1.magnifyingglass", stays: true) { tab.setZoom(1) },
                    item("Larger", "textformat.size.larger", stays: true) { tab.changeZoom(by: 1) },
                ])
                sizes.preferredElementSize = .small
                more.append(sizes)
            }
            more.append(item("Desktop Site", "desktopcomputer", on: tab.page?.desktopSite == true) { tab.page?.desktopSite.toggle() })
            if tab.page?.responds(to: #selector(getter: SolenTab.zoom)) == true { more.append(item("Website Settings", "slider.horizontal.3") { [weak self] in self?.showSite(tab) }) }
            if tab.canPrint {
                more.append(item("Print or Save as PDF", "printer") { [weak self] in self?.printPage(tab) })
                more.append(item("Save Page", "square.and.arrow.down") { [weak self] in self?.savePage(tab) })
                more.append(item("Developer Tools", "hammer") { [weak self] in self?.toggleTools() })
            }
            if !tab.isPrivate { more.append(item("Open with WebKit", "safari", on: tab.webKit) { [model] in model.switchEngine(tab) }) }
            page.append(UIMenu(title: L("More Tools"), image: UIImage(systemName: "ellipsis.circle"), children: more))
        }
        return [
            row(first),
            UIMenu(options: .displayInline, children: page),
            row([
                item("Bookmarks", "book") { [weak self] in self?.showPanel(.bookmarks) },
                item("Reading List", "list.bullet.rectangle") { [weak self] in self?.showPanel(.reading) },
                item("History", "clock") { [weak self] in self?.showPanel(.history) },
                item("Downloads", "arrow.down.circle") { [weak self] in self?.showPanel(.downloads) },
            ] + (model.extensions.possible ? [item("Extensions", "puzzlepiece.extension") { [weak self] in self?.showPanel(.extensions) }] : []) + [
                item("Settings", "gearshape") { [weak self] in self?.showPanel(.settings) },
            ]),
        ]
    }

    /// What needs more from the engine than showing the page.
    private func pageTools(_ tab: Tab) -> [UIMenuElement] {
        func item(_ name: String, _ symbol: String, _ action: @escaping () -> Void) -> UIAction {
            UIAction(title: L(name), image: UIImage(systemName: symbol)) { _ in action() }
        }
        var tools: [UIMenuElement] = []
        if tab.canRunScripts {
            tools.append(item("Reader", "doc.plaintext") { [weak self] in Task { if await !tab.toggleReader() { self?.showNote(L("There is no article on this page.")) } } })
            let on = translation.isOn(tab)
            tools.append(item(on ? "Show Original" : "Translate Page", "translate") { [translation] in Task { if on { await translation.stop() } else { await translation.start(tab) } } })
        }
        return tools
    }

    func showSite(_ tab: Tab) { top.present(UIHostingController(rootView: SiteSettings(model: model, tab: tab)), animated: true) }

    private func savePage(_ tab: Tab) {
        guard !tab.printing else { return }
        Task { [weak self] in
            let file = await tab.saved(with: self?.model.extensions.debuggers[tab.number]?.debugger)
            if file != nil { self?.downloaded = true }
            self?.showNote(file.map { L("Downloaded") + ": " + $0.lastPathComponent } ?? L("The page could not be saved."))
        }
    }

    private func printPage(_ tab: Tab) {
        guard !tab.printing else { return }
        showNote(L("Preparing the page…"))
        Task { [weak self] in
            guard let data = await tab.pdf(with: self?.model.extensions.debuggers[tab.number]?.debugger), let self else { self?.showNote(L("The page could not be printed.")); return }
            let sheet = UIPrintInteractionController.shared, info = UIPrintInfo.printInfo()
            info.jobName = tab.name
            sheet.printInfo = info
            sheet.printingItem = data
            if isWide { sheet.present(from: menuButton.bounds, in: menuButton, animated: true) } else { sheet.present(animated: true) }
        }
    }

    private func share(_ address: String? = nil) {
        guard let url = URL(string: address ?? model.current?.address ?? "") else { return }
        share([url]) { _ in }
    }

    func share(_ items: [Any], _ done: @escaping (Bool) -> Void) {
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        sheet.completionWithItemsHandler = { _, shared, _, _ in done(shared) }
        sheet.popoverPresentationController?.sourceView = menuButton
        present(sheet, animated: true)
    }

    func showNote(_ text: String) {
        let label = UILabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.numberOfLines = 2
        label.textAlignment = .center
        let glass = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
        glass.cornerConfiguration = .capsule()
        let size = label.sizeThatFits(CGSize(width: view.bounds.width - 88, height: 80))
        glass.frame = CGRect(x: view.bounds.midX - size.width / 2 - 20, y: isWide ? bar.frame.maxY + 12 : bar.frame.minY - size.height - 32, width: size.width + 40, height: size.height + 20)
        label.frame = CGRect(x: 20, y: 10, width: size.width, height: size.height)
        glass.contentView.addSubview(label)
        view.addSubview(glass)
        UIAccessibility.post(notification: .announcement, argument: text)
        UIView.animate(withDuration: 0.4, delay: 3, options: .allowUserInteraction) { glass.alpha = 0 } completion: { _ in glass.removeFromSuperview() }
    }

    /// What is in front of everything else.
    var top: UIViewController {
        var top: UIViewController = self
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }

    /// iOS drops what is presented while another sheet, such as the file picker, is still leaving.
    func presentOnTop(_ next: UIViewController) {
        guard top.presentedViewController == nil else { return DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.presentOnTop(next) } }
        top.present(next, animated: true)
    }

    /// Alerts wait for each other instead of getting lost.
    private struct Asked {
        let page: (any SolenTab)?
        let host: String?
        let alert: UIAlertController
        let withdraw: () -> Void
        func isFrom(_ other: (any SolenTab)?) -> Bool { page == nil || (page as AnyObject?) === (other as AnyObject?) }
    }
    private var questions: [Asked] = []
    private var onScreen: Asked?

    /// One question at a time. A question of a `page` waits until its tab is shown, and `withdrawn` is called instead of
    /// `done` when the page goes away before there is an answer.
    func ask(_ title: String, _ message: String, accept: String, refuse: String? = nil, fields: Bool = false, of page: (any SolenTab)? = nil,
             withdrawn: @escaping () -> Void = {}, done: @escaping (Bool, [String]) -> Void) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        if fields {
            alert.addTextField { $0.placeholder = L("User Name"); $0.textContentType = .username; $0.autocapitalizationType = .none }
            alert.addTextField { $0.placeholder = L("Password"); $0.textContentType = .password; $0.isSecureTextEntry = true }
        }
        let finish = { [weak self, weak alert] (accepted: Bool) in
            done(accepted, alert?.textFields?.map { $0.text ?? "" } ?? [])
            self?.onScreen = nil
            self?.askNext()
        }
        alert.addAction(UIAlertAction(title: refuse ?? (fields ? L("Cancel") : L("Don't Allow")), style: .cancel) { _ in finish(false) })
        alert.addAction(UIAlertAction(title: accept, style: .default) { _ in finish(true) })
        questions.append(Asked(page: page, host: page.flatMap { URL(string: $0.address)?.host() }, alert: alert, withdraw: withdrawn))
        askNext()
    }

    func askNext() {
        guard onScreen == nil, let next = questions.firstIndex(where: { $0.isFrom(model.current?.page) }) else { return }
        let one = questions.remove(at: next)
        onScreen = one
        top.present(one.alert, animated: true)
    }

    /// The page went to another website or its tab was closed.
    func withdrawQuestions(of page: any SolenTab, closed: Bool = false) {
        let host = URL(string: page.address)?.host()
        func gone(_ one: Asked) -> Bool { one.page != nil && one.isFrom(page) && (closed || one.host != host) }
        let old = questions.filter(gone)
        questions.removeAll(where: gone)
        old.forEach { $0.withdraw() }
        guard let one = onScreen, gone(one) else { return }
        one.withdraw()
        let next = { [weak self] in
            self?.onScreen = nil
            self?.askNext()
        }
        if let below = one.alert.presentingViewController { below.dismiss(animated: true, completion: next) } else { next() }
    }

    func menu(link: String?, image: String?, isPrivate: Bool) -> [UIMenuElement] {
        func item(_ name: String, _ symbol: String, _ action: @escaping () -> Void) -> UIAction {
            UIAction(title: L(name), image: UIImage(systemName: symbol)) { _ in action() }
        }
        var items: [UIMenuElement] = []
        if let link {
            items += [
                item("Open in New Tab", "plus.square.on.square") { [model] in model.open(link, isPrivate: isPrivate, always: true) },
                item("Open in Background", "square.stack") { [model] in model.openInBackground(link, isPrivate: isPrivate) },
                item("Open in Private Tab", "hand.raised") { [model] in model.open(link, isPrivate: true, always: true) },
                item("Copy Link", "link") { UIPasteboard.general.url = URL(string: link) },
                item("Share Link", "square.and.arrow.up") { [weak self] in self?.share(link) },
            ]
        }
        if let image {
            items.append(item("Open Image in New Tab", "photo") { [model] in model.open(image, isPrivate: isPrivate, always: true) })
        }
        return items
    }

    // MARK: Find on page

    private func beginFind() {
        guard findBar == nil else { return }
        let find = FindBar { [weak self] text, forward, next in self?.model.current?.page?.find(text, forward: forward, next: next) }
        find.onDone = { [weak self] in self?.endFind() }
        findBar = find
        addressBar.isUserInteractionEnabled = false
        addressBar.alpha = 0
        bar.addSubview(find)
        view.setNeedsLayout()
        _ = find.becomeFirstResponder()
    }

    func found(_ match: Int, of count: Int, on page: any SolenTab) {
        if model.current?.page === page { findBar?.show(match, of: count) }
    }

    private func endFind() {
        guard let find = findBar else { return }
        findBar = nil
        model.current?.page?.find("", forward: true, next: false)
        find.endEditing(true)
        find.removeFromSuperview()
        addressBar.isUserInteractionEnabled = true
        addressBar.alpha = 1
        view.setNeedsLayout()
    }

    // MARK: Keyboard

    override var canBecomeFirstResponder: Bool { true }

    override var keyCommands: [UIKeyCommand]? {
        func key(_ input: String, _ flags: UIKeyModifierFlags, _ name: String, _ action: Selector) -> UIKeyCommand {
            let command = UIKeyCommand(title: L(name), action: action, input: input, modifierFlags: flags)
            command.wantsPriorityOverSystemBehavior = true
            return command
        }
        return [
            key("t", .command, "New Tab", #selector(keyNewTab)),
            key("n", [.command, .shift], "New Private Tab", #selector(keyNewPrivateTab)),
            key("w", .command, "Close Tab", #selector(keyClose)),
            key("l", .command, "Search or enter address", #selector(keyAddress)),
            key("r", .command, "Reload", #selector(keyReload)),
            key("f", .command, "Find on Page", #selector(keyFind)),
            key("i", [.command, .alternate], "Developer Tools", #selector(keyTools)),
            key("t", [.command, .shift], "Reopen Closed Tab", #selector(keyReopen)),
            key("p", .command, "Print or Save as PDF", #selector(keyPrint)),
            key("s", .command, "Save Page", #selector(keySave)),
            key("+", .command, "Larger", #selector(keyLarger)),
            key("-", .command, "Smaller", #selector(keySmaller)),
            key("0", .command, "Actual Size", #selector(keyActualSize)),
            key("[", .command, "Back", #selector(keyBack)),
            key("]", .command, "Forward", #selector(keyForward)),
            key("\t", .control, "Next Tab", #selector(keyNext)),
            key("\t", [.control, .shift], "Previous Tab", #selector(keyPrevious)),
        ] + extensionKeys(#selector(keyExtension))
    }

    @objc private func keyExtension(_ command: UIKeyCommand) {
        guard let words = command.propertyList as? [String], words.count == 2, let one = model.extensions.find(words[0]) else { return }
        model.extensions.run(words[1], of: one)
    }

    @objc private func keyNewTab() { model.open(""); addressBar.beginEditing() }
    @objc private func keyNewPrivateTab() { model.open("", isPrivate: true); addressBar.beginEditing() }
    @objc private func keyClose() { if let tab = model.current { model.close(tab) } }
    @objc private func keyAddress() { addressBar.beginEditing() }
    @objc private func keyReload() { model.current?.page?.reload() }
    @objc private func keyTools() { toggleTools() }
    @objc private func keyFind() { if model.current?.address.isEmpty == false { beginFind() } }
    @objc private func keyReopen() { model.reopen() }
    @objc private func keySave() { if let tab = model.current, tab.canPrint, !tab.address.isEmpty { savePage(tab) } }
    @objc private func keyPrint() { if let tab = model.current, tab.canPrint, !tab.address.isEmpty { printPage(tab) } }
    @objc private func keyLarger() { model.current?.changeZoom(by: 1) }
    @objc private func keySmaller() { model.current?.changeZoom(by: -1) }
    @objc private func keyActualSize() { model.current?.setZoom(1) }
    @objc private func keyBack() { model.current?.page?.goBack() }
    @objc private func keyForward() { model.current?.page?.goForward() }
    @objc private func keyNext() { step(1) }
    @objc private func keyPrevious() { step(-1) }
}

final class FindBar: UIView, UITextFieldDelegate {
    private let field = UITextField()
    private let search: (String, Bool, Bool) -> Void
    var onDone: () -> Void = {}

    private let matches = UILabel()

    init(search: @escaping (String, Bool, Bool) -> Void) {
        self.search = search
        super.init(frame: .zero)
        matches.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        matches.setContentHuggingPriority(.required, for: .horizontal)
        matches.setContentCompressionResistancePriority(.required, for: .horizontal)
        let glass = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
        glass.cornerConfiguration = .capsule()
        glass.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(glass)
        field.placeholder = L("Find on Page")
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.returnKeyType = .search
        field.delegate = self
        field.addAction(UIAction { [weak self] _ in self?.run(forward: true, next: false) }, for: .editingChanged)
        func button(_ symbol: String, _ name: String, _ action: @escaping () -> Void) -> UIButton {
            let button = UIButton(type: .system, primaryAction: UIAction(image: UIImage(systemName: symbol)) { _ in action() })
            button.accessibilityLabel = L(name)
            button.widthAnchor.constraint(equalToConstant: 40).isActive = true
            return button
        }
        let stack = UIStackView(arrangedSubviews: [
            field, matches,
            button("chevron.up", "Previous") { [weak self] in self?.run(forward: false, next: true) },
            button("chevron.down", "Next") { [weak self] in self?.run(forward: true, next: true) },
            button("xmark", "Done") { [weak self] in self?.onDone() },
        ])
        stack.isLayoutMarginsRelativeArrangement = true
        stack.directionalLayoutMargins = .init(top: 0, leading: 16, bottom: 0, trailing: 6)
        stack.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        glass.contentView.addSubview(stack)
    }

    required init?(coder: NSCoder) { fatalError() }
    private func run(forward: Bool, next: Bool) {
        if field.text?.isEmpty != false { matches.text = nil }
        search(field.text ?? "", forward, next)
    }
    func show(_ match: Int, of count: Int) {
        matches.text = field.text?.isEmpty != false ? nil : match > 0 ? "\(match)/\(count)" : "\(count)"
        matches.textColor = count == 0 ? .systemRed : .secondaryLabel
    }
    override var canBecomeFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { field.becomeFirstResponder() }
    func textFieldShouldReturn(_ textField: UITextField) -> Bool { run(forward: true, next: true); return false }
}

extension BrowserController: QLPreviewControllerDataSource {
    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { document == nil ? 0 : 1 }
    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem { (document ?? URL.documentsDirectory) as NSURL }
}
