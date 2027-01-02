import QuickLook
import SwiftUI
import UIKit

/// iPhone: the page with a floating bar below. iPad: tabs and bar above the page. Both leave while a page is scrolled down.
final class BrowserController: UIViewController {
    let model: Model
    let pageArea = UIView()
    /// iPad: the ground of tabs and address, which leave together over the upper edge.
    private let header = UIView()
    private let bar = UIView()
    let extensionBar = UIStackView()
    /// Around the extensions in the row of the address.
    let extensionCapsule = Glass(touchable: true)
    var extensionLooks: [Extensions.Look] = []
    /// Whether the extensions stand in the lower row.
    var extensionsLow: Bool?
    /// The PDF file on show.
    fileprivate var document: URL?
    /// Something was downloaded since the start, so the bar has a button for it.
    var downloaded = false { didSet { if downloaded != oldValue { view.setNeedsLayout() } } }
    var extensionPages: [ExtensionPage] = []
    var sidePanel: UINavigationController?
    weak var tools: DeveloperTools?
    var banners: [BannerView] = []
    let addressBar = AddressBar()
    private let halfBars = [HalfBar(), HalfBar()]
    /// Of a split window: swaps the sides or ends it.
    private let splitButton = UIButton(configuration: .bar())
    private let backButton = UIButton(configuration: .bar())
    private let forwardButton = UIButton(configuration: .bar())
    private let edgeSwipe = EdgeSwipe(), pullToReload = PullToReload()
    private let downloadsButton = DownloadsButton(configuration: .bar())
    /// There while a notification waits to be read.
    private let noticesButton = UIButton(configuration: .bar())
    /// iPhone; the strip of an iPad has its own.
    private let newTabButton = UIButton(configuration: .bar())
    private let tabsButton = UIButton(configuration: .bar())
    let menuButton = UIButton(configuration: .bar())
    private let row = UIStackView()
    /// iPhone held upright: one box with the address and, below it under the thumb, everything else.
    private let lowRow = LowRow()
    /// Beside the address while it is typed there.
    private let cancelButton = UIButton(configuration: .bar())
    fileprivate let barPull = UIPanGestureRecognizer()
    private var lift: Lift?
    private lazy var strip = TabStrip(model: model) { [weak self] in self?.presentOnTop($0) }
    /// For a tab without an address and for one that could not be opened, one for each half of the window.
    private lazy var startPages = [0, 1].map { _ in UIHostingController(rootView: StartPage?.none) }
    /// Only a start page that is seen has its content. Else every visit would make it again behind the page, and SwiftUI does not give
    /// back the memory of a part that is gone as long as the rest is there.
    private func showStartPage(_ shown: Bool, _ side: Int) {
        let page = startPages[side]
        page.view.isHidden = !shown
        guard shown != (page.rootView != nil) else { return }
        page.rootView = shown ? StartPage(model: model, open: { [weak self] in self?.submit($0, side: side) }) : nil
    }
    private var failures: [UIHostingController<Failure>?] = [nil, nil]
    private lazy var suggestions = UIHostingController(rootView: Suggestions(open: { [weak self] in self?.submit($0) }, show: { [weak self] in self?.show($0) }, search: { [weak self] text in self.map { $0.submit($0.model.search(for: text)) } }, delete: { [weak self] in self?.delete($0) }))
    private var asking: Task<Void, Never>?
    private let watcher = LoginWatcher(), headerWatcher = HeaderWatcher()
    private lazy var offer = UIHostingController(rootView: LoginOffer { [watcher] login in Task { if let login { await watcher.fill(login) } else { await watcher.fillDetails() } } })
    private var refused: Set<Login> = []
    let translation = PageTranslation()
    private lazy var translator = UIHostingController(rootView: TranslationHost(translation: translation))
    private var findBar: FindBar?
    /// The page of the current tab.
    private weak var shownPage: UIView?
    private let split = SplitView()
    private let splitTarget = SplitTarget(), linkDrag = LinkDrag()
    private let smallBar = SmallBar()
    private let slimBar = SlimBar()
    let toolsBar = ToolsBar()
    /// The system keeps taps on the line with the clock for itself and tells only scroll views of them.
    private let clock = UIScrollView()
    /// What is scrolled away at the top of a page is seen here behind the clock, as in Safari.
    private let clockGlass = EdgeFade()
    /// The part of the height for the developer tools.
    var toolsShare = UserDefaults.standard.object(forKey: "toolsShare") as? Double ?? 0.5
    private let mark = UIView()
    private var privateCover: PrivateCover?
    /// The places of the halves, in the coordinates of the window; without a split window only the first counts.
    private var places = [CGRect.zero, CGRect.zero]
    private weak var stoppedTab: Tab?
    /// The page asked for the whole screen, or the user did.
    private var pageIsFullscreen = false, userIsFullscreen = false
    private var fullscreen: Bool { pageIsFullscreen || userIsFullscreen }
    /// The installed website in front. It has the window for itself.
    private var app: WebApp? { model.app(of: model.current) }
    /// Neither tabs nor an address bar.
    private var bare: Bool { fullscreen || app != nil }
    private lazy var appBar = AppBar(close: { [model] in model.current.map(model.returnToApp) }, back: { [model] in model.current?.page?.goBack() }, reload: { [model] in model.current?.page?.reload() }, openInTab: { [model] in model.current.map(model.openInTab) })
    private let splash = AppSplash()
    private var appearance: NSObjectProtocol?
    private var keyboard: CGFloat = 0

    init(model: Model) {
        self.model = model
        super.init(nibName: nil, bundle: nil)
        model.onChange = { [weak self] in self?.update() }
        model.onNotices = { [weak self] in self?.view.setNeedsLayout() }
        model.onTransfers = { [weak self] in if let self { downloadsButton.show(model.transfers) } }
        model.showPanel = { [weak self] in self?.showPanel($0) }
        model.addIcon = { [weak self] app in if let self { offer(HomeIcon(app, model.picture(of: app))) } }
        model.extensions.screen = self
    }

    required init?(coder: NSCoder) { fatalError() }

    var pageSize: CGSize { pageArea.bounds.size }
    var isWide: Bool { traitCollection.horizontalSizeClass == .regular && view.bounds.width >= 600 }
    private var isLow: Bool { traitCollection.verticalSizeClass == .compact }
    /// Whether the bar has two rows while nothing is typed there.
    var isTall: Bool { !isWide && !isLow }
    private var isTyping: Bool { !suggestions.view.isHidden || findBar != nil }
    /// Two pages fit side by side on iPad and on the inner display of a folding iPhone held sideways. Any other iPhone is too low for that
    /// when it is wide enough. A pair waits until there is room again.
    var fitsTwo: Bool { isWide && (traitCollection.userInterfaceIdiom == .pad || (traitCollection.verticalSizeClass == .regular && view.bounds.width > view.bounds.height)) }
    private var isHalved: Bool { fitsTwo && !fullscreen && model.beside != nil }
    private var wasHalved = false

    /// The tab in the left half (0) or the right one (1); a single one is 0.
    private func tab(on side: Int) -> Tab? {
        guard isHalved, let current = model.current else { return side == 0 ? model.current : nil }
        return current.isRight == (side == 1) ? current : model.beside
    }
    private var side: Int { isHalved && model.current?.isRight == true ? 1 : 0 }
    /// The address field of the current tab.
    private var address: AddressBar { isHalved ? halfBars[side].address : addressBar }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        pageArea.backgroundColor = .systemBackground
        view.addSubview(pageArea)
        for part in [splash, appBar] { part.isHidden = true; view.addSubview(part) }
        split.onEnd = { [weak self] left in if let self { model.endSplit(keeping: tab(on: left ? 0 : 1)) } }
        split.onChange = { [weak self] in self?.view.setNeedsLayout() }
        mark.backgroundColor = .tintColor
        mark.isUserInteractionEnabled = false
        pageArea.addSubview(split)
        pageArea.addSubview(mark)
        splitTarget.canTake = { [weak self] drag in
            guard let self, fitsTwo, app == nil, drag.isPrivate == model.isPrivate else { return false }
            if drag.link != nil { return model.current?.address.isEmpty == false }
            guard let tab = drag.tabs.first, drag.group == nil, drag.tabs.count == 1 else { return false }
            return tab !== model.current && tab !== model.beside
        }
        splitTarget.onDrop = { [weak self] drag, right in
            guard let self, let current = model.current, let tab = drag.taken(by: model).first else { return }
            if let old = self.tab(on: right ? 1 : 0), isHalved { model.put(tab, inPlaceOf: old) } else if right { model.pair(current, tab, select: tab) } else { model.pair(tab, current, select: tab) }
        }
        splitTarget.add(to: pageArea)
        linkDrag.tab = { [weak self] place in
            guard let self, let tab = tab(on: isHalved && places[1].contains(view.convert(place, from: pageArea)) ? 1 : 0), let page = tab.page?.view else { return nil }
            return (tab, page.convert(place, from: pageArea))
        }
        linkDrag.menu = { [weak self] link, picture, tab in
            guard let self else { return [] }
            return menu(link: link, image: picture, of: tab, isPrivate: tab.isPrivate) + extensionMenu(link: link, image: picture, tab: tab)
        }
        linkDrag.add(to: pageArea)
        let notice = TouchNotice()
        notice.cancelsTouchesInView = false
        notice.onTouch = { [weak self] place in
            guard let self, isHalved, suggestions.view.isHidden, let other = tab(on: 1 - side), places[1 - side].contains(place), !split.frame.contains(view.convert(place, to: pageArea)) else { return }
            DispatchQueue.main.async { [model] in if model.beside === other { model.select(other) } }
        }
        view.addGestureRecognizer(notice)
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched))
        pinch.cancelsTouchesInView = false
        pinch.delaysTouchesEnded = false
        pinch.delegate = self
        view.addGestureRecognizer(pinch)
        edgeSwipe.page = { [weak self] in self?.pageArea.frame ?? .zero }
        edgeSwipe.action = { [weak self] back, place in
            // With two pages each edge belongs to the page beside it. A swipe over the bar of an iPhone changes the tab.
            guard let self else { return nil }
            // As in Chrome for Android, where going back ends the full screen of a page first.
            if pageIsFullscreen { return back ? { self.leavePageFullscreen() } : nil }
            // As on Android: what comes before the first page of an app is everything else.
            if app != nil, let tab = model.current {
                if !back { return tab.canGoForward ? { tab.page?.goForward() } : nil }
                return { if tab.canGoBack { tab.page?.goBack() } else if tab.opener != nil { self.model.close(tab) } else { self.showTabs() } }
            }
            let page = pageArea.frame
            // At the side of the page, or in the room beside it that belongs to iOS; not in the panel of an extension.
            guard suggestions.view.isHidden, page.minY...page.maxY ~= place.y, place.x < page.maxX || page.maxX >= view.bounds.width - view.safeAreaInsets.right, isWide || !bar.frame.contains(place), let tab = tab(on: isHalved && place.x > view.bounds.midX ? 1 : 0), back ? tab.canGoBack : tab.canGoForward else { return nil }
            return { if back { tab.page?.goBack() } else { tab.page?.goForward() } }
        }
        edgeSwipe.add(to: view)
        for child in startPages + [suggestions] as [UIViewController] {
            addChild(child)
            view.addSubview(child.view)
            child.didMove(toParent: self)
        }
        addChild(offer)
        offer.view.backgroundColor = .clear
        offer.view.isHidden = true
        offer.keepsTo([])
        view.addSubview(offer.view)
        offer.didMove(toParent: self)
        watcher.onOffer = { [weak self] logins in
            guard let self, offer.rootView.logins != logins else { return }
            offer.rootView.logins = logins
            showOffer()
        }
        watcher.onDetails = { [weak self] there in
            guard let self, offer.rootView.details != there, !there || (Details.saved != Details() && model.extensions.wishes.fillsDetails(on: model.current?.address ?? "")) else { return }
            offer.rootView.details = there
            showOffer()
        }
        headerWatcher.onChange = { [weak self] in self?.paintGround() }
        watcher.onProblem = { [weak self] in self?.showNote($0) }
        watcher.onSave = { [weak self] login, save in
            guard let self, !refused.contains(login), model.extensions.wishes.savesPasswords else { return }
            let sheet = UIHostingController(rootView: SaveLogin(login: login, icon: model.current?.icon) { [weak self] yes in if yes { save() } else { self?.refused.insert(login) } })
            sheet.sheetPresentationController?.detents = [.custom { min(340, $0.maximumDetentValue) }]
            sheet.sheetPresentationController?.prefersGrabberVisible = true
            sheet.preferredContentSize = CGSize(width: 440, height: 340)
            presentOnTop(sheet)
        }
        translation.onProblem = { [weak self] in self?.showNote($0) }
        addChild(translator)
        translator.view.isUserInteractionEnabled = false
        translator.view.backgroundColor = .clear
        view.insertSubview(translator.view, at: 0)
        translator.didMove(toParent: self)
        suggestions.view.isHidden = true
        suggestions.keepsTo(.container)
        header.backgroundColor = .systemBackground
        view.addSubview(header)
        header.addSubview(strip)
        view.addSubview(bar)
        bar.addSubview(lowRow)
        bar.addSubview(row)
        halfBars.forEach(bar.addSubview)
        row.spacing = 8
        row.alignment = .center
        barPull.addTarget(self, action: #selector(barPulled))
        barPull.delegate = self
        bar.addGestureRecognizer(barPull)
        extensionBar.isHidden = true
        extensionCapsule.isHidden = true

        func set(_ button: UIButton, _ symbol: String, _ name: String, _ action: @escaping () -> Void) {
            button.configuration?.image = UIImage(systemName: symbol)
            button.configuration?.cornerStyle = .capsule
            button.configuration?.baseForegroundColor = .label
            button.accessibilityLabel = L(name)
            // For very large text: held, the name shows in the middle of the screen.
            (button.showsLargeContentViewer, button.largeContentTitle, button.largeContentImage) = (true, L(name), UIImage(systemName: symbol))
            button.addInteraction(UILargeContentViewerInteraction())
            button.addAction(UIAction { _ in action() }, for: .primaryActionTriggered)
        }
        set(backButton, "chevron.backward", "Back") { [weak self] in self?.model.current?.page?.goBack() }
        set(forwardButton, "chevron.forward", "Forward") { [weak self] in self?.model.current?.page?.goForward() }
        set(downloadsButton, DownloadsButton.symbol, "Downloads") { [weak self] in self?.showPanel(.downloads) }
        set(noticesButton, "bell.badge", "Notifications") { [weak self] in self?.showPanel(.notifications) }
        // An empty tab has nothing to wait for but an address.
        set(newTabButton, "plus", "New Tab") { [weak self] in
            guard let self else { return }
            if model.current?.address.isEmpty == true { address.beginEditing() } else { model.open("", isPrivate: model.isPrivate) }
        }
        set(tabsButton, "square.on.square", "Tabs") { [weak self] in self?.showTabs() }
        set(menuButton, "ellipsis", "Menu") { [weak self] in self?.showPageMenu() }
        set(splitButton, "rectangle.split.2x1", "Split View") {}
        set(cancelButton, "xmark", "Cancel") { [weak self] in self?.address.endEditing() }
        addMenus(back: backButton, forward: forwardButton, tabs: tabsButton, newTab: newTabButton)
        splitButton.showsMenuAsPrimaryAction = true
        splitButton.menu = UIMenu(children: [
            UIAction(title: L("Swap Sides"), image: UIImage(systemName: "rectangle.2.swap")) { [model] _ in model.swapHalves() },
            UIAction(title: L("End Split View"), image: UIImage(systemName: "rectangle")) { [model] _ in model.endSplit() },
        ])

        for button in [backButton, forwardButton, splitButton, cancelButton, noticesButton, downloadsButton, newTabButton, tabsButton, menuButton] {
            // Not in the lower row, which gives each its share.
            let sizes = [button.widthAnchor.constraint(equalToConstant: 48), button.heightAnchor.constraint(equalToConstant: 48)]
            sizes.forEach { $0.priority = .init(999); $0.isActive = true }
        }

        for (field, side) in [(addressBar, 0), (halfBars[0].address, 0), (halfBars[1].address, 1)] {
            field.onSubmit = { [weak self] in self?.submit($0, side: side) }
            field.onEdit = { [weak self] text in
                guard let self else { return }
                if text != nil, let tab = tab(on: side), tab !== model.current { model.select(tab) }
                edited(text)
            }
            field.menu = { [weak self] in self.map { $0.addressMenu(of: $0.tab(on: side)) } ?? UIMenu() }
            field.onReader = { [weak self] in if let self, let tab = tab(on: side) { toggleReader(tab) } }
            field.onSite = { [weak self] in if let self, let tab = tab(on: side) { showSite(tab) } }
            field.onReload = { [weak self] in
                guard let tab = self?.tab(on: side) else { return }
                if tab.loading { tab.page?.stop() } else { tab.page?.reload() }
            }
        }
        addressBar.onSwipe = { [weak self] in self?.step($0) }

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(keyboardChanged), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        if #available(iOS 17, *) { registerForTraitChanges([UITraitHorizontalSizeClass.self, UITraitVerticalSizeClass.self]) { (self: Self, _) in self.view.setNeedsLayout() } }
        for small in [smallBar, slimBar] as [UIControl] {
            small.isHidden = true
            small.addAction(UIAction { [weak self] _ in self?.showBar() }, for: .touchUpInside)
            view.addSubview(small)
        }
        clock.delegate = self
        clock.showsVerticalScrollIndicator = false
        clock.isAccessibilityElement = false
        view.insertSubview(clock, at: 0)
        clockGlass.isHidden = true
        view.insertSubview(clockGlass, aboveSubview: pageArea)
        toolsBar.onMove = { [weak self] in self?.moveTools(to: $0, over: $1) }
        view.addSubview(toolsBar)
        privateCover = PrivateCover(over: view) { [model] in model.isPrivate || model.showsPrivateTabs }
        update()
    }

    // MARK: The bar that leaves

    /// How much of the bar is there, from 0 to 1. The page decides that while it is scrolled, and has the size for a page without the bar.
    private var barShown = 1.0
    /// A page that has just come says nothing true about the bar for a moment.
    private var barIsHeld = false
    private var holding = 0

    /// The line with the clock belongs to the small form of the bar.
    private var slimHeight: CGFloat { max(view.safeAreaInsets.top, 24) }
    private var headerHeight: CGFloat { view.safeAreaInsets.top + (rowBesideClock == nil ? 100 : 60) }
    /// An iPhone Duo held upright has the clock in the corner of a high line, which is otherwise free: the tabs go there.
    private var rowBesideClock: CGRect? {
        #if compiler(>=6.4)  // Xcode 26, which the tests on old iPhones need, does not know these regions.
        guard #available(iOS 27.1, *), isWide, view.safeAreaInsets.top >= 60 else { return nil }
        let safe = view.bounds.inset(by: view.safeAreaInsets)
        guard let clock = view.reservedRegions(kind: .occlusion, options: []).map(\.frame).first(where: { $0.maxY <= safe.minY + 1 && $0.minX > view.bounds.width * 0.6 }) else { return nil }
        return CGRect(x: safe.minX, y: min(max(clock.midY - 20, 0), safe.minY - 40), width: clock.minX - safe.minX, height: 40)
        #else
        return nil
        #endif
    }
    /// How far the bar can go: that much more of the page is to be seen without it.
    private var barRoom: CGFloat { isWide ? headerHeight - slimHeight : view.bounds.maxY - lowBarPlace }
    private var lowBarHeight: CGFloat { isTall && !isTyping ? 102 : 60 }
    private var lowBarPlace: CGFloat {
        let bottom = max(view.bounds.maxY - view.safeAreaInsets.bottom, view.bounds.maxY - 20)
        return (keyboard > 0 && (!suggestions.view.isHidden || findBar != nil) ? view.bounds.maxY - keyboard : bottom) - lowBarHeight
    }

    private var barMoves: Bool {
        guard let tab = model.current, let page = tab.page, page.responds(to: #selector(SolenTab.setBarRoomAbove(_:below:))), !tab.address.isEmpty, tab.failure == 0, !tab.crashed else { return false }
        return !bare && !isHalved && findBar == nil && suggestions.view.isHidden && !address.isEditing && sidePanel == nil && tools == nil
    }

    /// iPhone: the page goes on behind the glass, also while the bar stays, for finding text and for the developer tools.
    private var barLiesOnPage: Bool {
        guard !isWide, !bare, !isHalved, let tab = model.current, let page = tab.page, page.responds(to: #selector(SolenTab.keepBar(_:))) else { return barMoves }
        return !tab.address.isEmpty && tab.failure == 0 && !tab.crashed
    }

    func barMoved(_ part: CGFloat, on page: any SolenTab) {
        guard let tab = model.tab(of: page) else { return }
        tab.barPart = part
        guard tab === model.current, !barIsHeld, barMoves, part != barShown else { return }
        barShown = part
        placeBar()
        // What hangs on the bar follows when it stands still.
        if part == 0 || part == 1 { view.setNeedsLayout() }
    }

    /// The page view calls this through the chain of responders.
    @objc(page:pulledBy:released:) func pagePulled(_ page: UIView, by distance: CGFloat, released: Bool) {
        guard let tab = [model.current, model.beside].compactMap({ $0 }).first(where: { $0.page.map { page.isDescendant(of: $0.view) } == true }) else { return }
        let place = page.convert(page.bounds, to: view), room = bar.frame.maxY < view.bounds.midY ? bar.frame.maxY : view.safeAreaInsets.top
        pullToReload.move(distance, released: released, middle: place.midX, top: max(place.minY, room), in: view, below: bar) { tab.page?.reload() }
    }

    /// As everywhere on iOS: a tap on the clock first brings the bars back, then the beginning of the page.
    fileprivate func clockTapped() {
        if barShown < 1, barMoves { showBar() } else if let tab = model.current { Task { await tab.run("scrollTo({ top: 0, behavior: 'smooth' })") } }
    }

    func showBar() {
        guard barShown < 1 else { return }
        model.current?.page?.showBar?(true, animated: true)
    }

    /// Another page came to the front, the tab went to another address, or full screen ended: it begins with the bar.
    private func holdBar() {
        holding += 1
        let number = holding
        barIsHeld = true
        if barShown < 1 {
            UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) { [self] in barShown = 1; placeBar() }
            model.current?.page?.showBar?(true, animated: false)
        } else if let tab = model.current, tab.barPart < 1 { tab.page?.showBar?(true, animated: false) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self, holding == number else { return }
            barIsHeld = false
            guard barMoves, let part = model.current?.barPart, part != barShown else { return }
            UIView.animate(withDuration: 0.2) { self.barShown = part; self.placeBar() }
            view.setNeedsLayout()
        }
    }

    private func placeBar() {
        let shown = barMoves ? barShown : 1, away = (1 - shown) * barRoom, strong = max(0, shown * 1.5 - 0.5)
        if isWide {
            header.frame.origin.y = -away
            strip.alpha = strong
            bar.alpha = strong
            slimBar.isHidden = shown == 1 || bare
            slimBar.alpha = min(1, (1 - shown) * 2)
            if !bare { pageArea.frame.origin.y = headerHeight - away }
        } else {
            bar.frame.origin.y = lowBarPlace + away + (1 - shown) * 4
            bar.alpha = strong
            smallBar.isHidden = shown == 1 || bare
            smallBar.alpha = min(1, (1 - shown) * 2)
        }
    }

    /// The page is drawn up to the upper edge of the screen. A turned iPhone shows no clock.
    private var goesBehindClock: Bool { !isWide && !bare && view.safeAreaInsets.top > 0 }

    /// The page needs to know how much of it the bar covers.
    private func tellRoom() {
        for side in 0..<2 {
            guard let tab = tab(on: side), let page = tab.page else { continue }
            let moves = barMoves && tab === model.current
            if !moves, tab.barPart < 1 { page.showBar?(true, animated: false); tab.barPart = 1 }
            page.keepBar?(!moves)
            page.goBehindClock?(goesBehindClock ? pageArea.frame.minY : 0)
            // At the line of iOS an app ends, as in Chrome, unless it says that it looks after its edges itself.
            let edge = view.safeAreaInsets.bottom, ends = bare && !fullscreen && page.coversEdges == false
            page.setBarRoomAbove?(moves && isWide ? barRoom : 0, below: ends ? edge : !isWide && barLiesOnPage && tab === model.current ? barRoom : 0)
            page.setSafeArea?(pageIsFullscreen ? view.safeAreaInsets : UIEdgeInsets(top: 0, left: 0, bottom: (bare || isWide) && !ends ? edge : 0, right: 0))
        }
    }

    // The scene, unlike this view, always has the system's style: private tabs make the view dark.
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        view.window?.tintColor = .solen
        guard appearance == nil else { return }
        if #available(iOS 17, *) {
            appearance = view.window?.windowScene?.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [model] (_: UIWindowScene, _) in model.engine.appearanceDidChange?() }
        } else if let window = view.window {
            let watcher = StyleWatcher { [model] in model.engine.appearanceDidChange?() }
            window.insertSubview(watcher, at: 0)
            appearance = watcher
            // Before iOS 17 shortcuts reach nobody while nothing takes the keys: at the start, and after the address was typed.
            takeKeys()
            NotificationCenter.default.addObserver(forName: UIResponder.keyboardDidHideNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self, self.presentedViewController == nil { self.takeKeys() } }
            }
        }
        model.engine.appearanceDidChange?()
    }

    override func traitCollectionDidChange(_ before: UITraitCollection?) {
        super.traitCollectionDidChange(before)
        if #unavailable(iOS 17) { view.setNeedsLayout() }
    }

    @objc private func keyboardChanged(_ note: Notification) {
        guard let end = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        keyboard = max(0, view.bounds.maxY - view.convert(end, from: nil).minY)
        UIView.animate(withDuration: 0.25) { self.view.setNeedsLayout(); self.view.layoutIfNeeded() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let safe = view.bounds.inset(by: view.safeAreaInsets), wide = isWide, halved = isHalved, moves = barMoves
        if halved != wasHalved { wasHalved = halved; DispatchQueue.main.async { [weak self] in self?.update() } }
        if !moves { barShown = 1 }
        let editing = isTyping, tall = isTall
        // Not as a part of an animation, during which the row measures what is no longer true.
        UIView.performWithoutAnimation {
            arrange(tall)
            lowRow.isHidden = !tall || findBar != nil
            lowRow.onlyAddress = editing
            backButton.isHidden = halved
            forwardButton.isHidden = halved
            addressBar.isHidden = halved
            splitButton.isHidden = !halved
            halfBars.forEach { $0.isHidden = !halved }
            cancelButton.isHidden = !tall || suggestions.view.isHidden
            row.isHidden = tall && cancelButton.isHidden
            tabsButton.isHidden = findBar != nil && !wide
            downloadsButton.isHidden = !downloaded || (!wide && editing)
            noticesButton.isHidden = !model.hasUnread || (!wide && editing)
            updateExtensions()
            // It is the one that can be missed, when the others would be too narrow to hit.
            let others = [backButton, forwardButton, noticesButton, downloadsButton, tabsButton, menuButton].filter { !$0.isHidden }.count + (extensionBar.isHidden ? 0 : extensionBar.arrangedSubviews.count)
            newTabButton.isHidden = !tall || (safe.width - 40) / CGFloat(others + 1) < 44
        }
        if (bar.superview === header) != wide { if wide { header.addSubview(bar) } else { view.insertSubview(bar, aboveSubview: header) } }
        header.isHidden = !wide || bare
        bar.isHidden = bare
        if fullscreen {
            // A camera or round corners must not cover what the user reads; a page that asked for the whole screen looks after that itself.
            pageArea.frame = pageIsFullscreen ? view.bounds : CGRect(x: safe.minX, y: safe.minY, width: safe.width, height: view.bounds.maxY - safe.minY)
        } else if bare {
            let top = safe.minY + (appBar.isHidden ? 0 : AppBar.height)
            appBar.frame = CGRect(x: safe.minX, y: safe.minY, width: safe.width, height: AppBar.height)
            pageArea.frame = CGRect(x: safe.minX, y: top, width: safe.width, height: view.bounds.maxY - top)
            splash.frame = view.bounds
        } else if wide {
            header.frame.size = CGSize(width: view.bounds.width, height: headerHeight)
            header.frame.origin.x = 0
            strip.frame = rowBesideClock ?? CGRect(x: safe.minX, y: safe.minY, width: safe.width, height: 40)
            bar.frame = CGRect(x: safe.minX, y: headerHeight - 60, width: safe.width, height: 60)
            slimBar.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: slimHeight)
            pageArea.frame = CGRect(x: safe.minX, y: headerHeight, width: safe.width, height: view.bounds.height - (moves ? slimHeight : headerHeight))
            smallBar.isHidden = true
        } else {
            bar.frame = CGRect(x: safe.minX, y: lowBarPlace, width: safe.width, height: lowBarHeight)
            lowRow.frame = CGRect(x: 12, y: 6, width: safe.width - (cancelButton.isHidden ? 24 : 80), height: editing ? LowRow.addressHeight : 96)
            pageArea.frame = CGRect(x: safe.minX, y: safe.minY, width: safe.width, height: (barLiesOnPage ? view.bounds.maxY : lowBarPlace) - safe.minY)
            // Not `frame`, which a finger on it changes.
            let size = smallBar.sizeThatFits(CGSize(width: min(320, view.bounds.width - 80), height: 0))
            smallBar.bounds.size = size
            smallBar.center = CGPoint(x: view.bounds.midX, y: view.bounds.maxY - max(10, view.safeAreaInsets.bottom - 8) - size.height / 2)
            slimBar.isHidden = true
        }
        placeBar()
        if let panel = sidePanel?.view {
            panel.isHidden = !wide || bare
            if !panel.isHidden {
                pageArea.frame.size.width -= 360
                panel.frame = CGRect(x: pageArea.frame.maxX, y: pageArea.frame.minY, width: 360, height: pageArea.frame.height)
            }
        }
        layoutTools()
        model.extensions.resized(pageArea.frame.size)
        layoutBanners()
        layoutRow(halved)
        lowRow.setNeedsLayout()
        lowRow.layoutIfNeeded()  // Others ask below where the address is.
        let halves = split.halves(of: pageArea.bounds), own = halved ? [halves.left, halves.right] : [pageArea.bounds, .zero]
        for side in 0..<2 {
            places[side] = own[side].offsetBy(dx: pageArea.frame.minX, dy: pageArea.frame.minY)
            tab(on: side)?.page?.view.frame = own[side]
            startPages[side].view.frame = places[side]
            // It goes on under the glass, like a page.
            let under = wide || bare ? 0 : max(0, view.bounds.maxY - places[side].maxY)
            startPages[side].view.frame.size.height += under
            startPages[side].additionalSafeAreaInsets.bottom = max(0, under - view.safeAreaInsets.bottom)
            failures[side]?.view.frame = places[side]
        }
        split.isHidden = !halved
        mark.isHidden = !halved
        if halved {
            split.frame = CGRect(x: halves.left.maxX, y: 0, width: SplitView.gap, height: pageArea.bounds.height)
            mark.frame = CGRect(x: own[side].minX, y: 0, width: own[side].width, height: 2)
            pageArea.bringSubviewToFront(split)
            pageArea.bringSubviewToFront(mark)
        }
        tellRoom()
        clock.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: slimHeight)
        clock.contentSize = CGSize(width: view.bounds.width, height: slimHeight + 20)
        clock.contentOffset.y = 10
        clock.scrollsToTop = model.current?.address.isEmpty == false
        paintGround()
        if !slimBar.isHidden || moves { slimBar.reflect(shownPage) }
        slimBar.setNeedsLayout()
        let field = address.convert(address.bounds, to: view), least = min(420, safe.width - 24), across = max(field.width, least)
        suggestions.view.frame = wide
            ? CGRect(x: min(max(field.midX - across / 2, safe.minX + 12), safe.maxX - 12 - across), y: headerHeight, width: across, height: min(suggestions.rootView.height, view.bounds.height - keyboard - headerHeight - 12))
            : view.bounds  // Behind the bar and the keyboard, too, which are not opaque.
        suggestions.additionalSafeAreaInsets.bottom = wide ? 0 : max(0, view.bounds.height - bar.frame.minY - view.safeAreaInsets.bottom)
        if !offer.view.isHidden {
            let size = offer.sizeThatFits(in: CGSize(width: 320, height: 60))
            offer.view.frame = CGRect(x: wide ? places[side].maxX - size.width - 16 : (view.bounds.width - size.width) / 2, y: wide ? topEdge + 10 : lowEdge - size.height - 10, width: size.width, height: size.height)
        }
        findBar?.frame = address.convert(address.bounds, to: bar)
    }

    /// The buttons stand beside the address, or on an iPhone held upright below it.
    private func arrange(_ low: Bool) {
        let ends = [backButton, forwardButton], others = [noticesButton, downloadsButton, newTabButton, tabsButton, menuButton]
        guard addressBar.superview == nil || (menuButton.superview === lowRow.content) != low else { return }
        row.arrangedSubviews.forEach { $0.removeFromSuperview() }
        lowRow.address = low ? addressBar : nil
        addressBar.hasGlass = !low
        lowRow.items = low ? ends + [extensionBar] + others : []
        for item in low ? [cancelButton] : ends + [addressBar, splitButton, extensionCapsule] + others { row.addArrangedSubview(item) }
        for button in ends + others {
            // In the box the glass is around all of them.
            var look = low ? UIButton.Configuration.plain() : .bar()
            (look.image, look.attributedTitle, look.contentInsets) = (button.configuration?.image, button.configuration?.attributedTitle, .zero)
            look.cornerStyle = .capsule
            look.baseForegroundColor = .label
            look.preferredSymbolConfigurationForImage = low ? UIImage.SymbolConfiguration(pointSize: 18, weight: .medium) : nil
            button.configuration = look
        }
    }

    /// Both addresses have the same width, wherever the divider is; what belongs to both halves stands at the end.
    private func layoutRow(_ halved: Bool) {
        let whole = CGRect(x: 12, y: 6, width: bar.bounds.width - 24, height: 48)
        guard halved else { row.frame = isTall ? CGRect(x: whole.maxX - 48, y: whole.minY, width: 48, height: whole.height) : whole; return }
        let ends = row.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width, each = ((whole.width - ends - 24) / 2).rounded(.down)
        row.frame = CGRect(x: whole.maxX - ends, y: whole.minY, width: ends, height: whole.height)
        for (side, half) in halfBars.enumerated() { half.frame = CGRect(x: whole.minX + CGFloat(side) * (each + 12), y: whole.minY, width: each, height: whole.height) }
    }

    /// The developer tools take the upper part of the page's place, down to the keyboard at most.
    private func layoutTools() {
        let there = tools != nil && !fullscreen && (model.current === tools?.examined || (isHalved && model.beside === tools?.examined))
        toolsBar.isHidden = !there
        tools?.view.isHidden = !there
        guard there, let panel = tools?.view else { return }
        // The page may go on under the bar, the tools not.
        var area = pageArea.frame
        let end = area.maxY
        if !isWide { area.size.height = min(area.height, max(0, lowBarPlace - area.minY)) }
        let room = min(area.maxY, view.bounds.maxY - keyboard) - area.minY - ToolsBar.height
        let height = min(max((area.height - ToolsBar.height) * toolsShare, 120), max(room, 120)).rounded()
        panel.frame = CGRect(x: area.minX, y: area.minY, width: area.width, height: height)
        if !toolsMoving { toolsBar.frame = CGRect(x: area.minX, y: panel.frame.maxY, width: area.width, height: ToolsBar.height) }
        let top = panel.frame.maxY + ToolsBar.height
        pageArea.frame = CGRect(x: area.minX, y: top, width: area.width, height: max(end - top, 60))
        toolsRange = area
    }
    private var toolsRange = CGRect.zero, toolsMoving = false

    /// Tools and page follow when the finger lets go: laying out two pages for every step would only stutter.
    private func moveTools(to middle: CGFloat, over: Bool) {
        let share = min(max((middle - ToolsBar.height / 2 - toolsRange.minY) / max(toolsRange.height - ToolsBar.height, 1), 0.2), 0.85)
        toolsMoving = !over
        toolsBar.center.y = toolsRange.minY + (toolsRange.height - ToolsBar.height) * share + ToolsBar.height / 2
        guard over else { return }
        toolsShare = share
        UserDefaults.standard.set(share, forKey: "toolsShare")
        view.setNeedsLayout()
    }

    /// Where notes and banners may begin, and where they have to end on an iPhone.
    var topEdge: CGFloat { isWide && !bare ? header.frame.maxY : view.safeAreaInsets.top }
    private var lowEdge: CGFloat { bare ? view.bounds.maxY - view.safeAreaInsets.bottom : barShown < 0.5 && barMoves ? smallBar.frame.minY : bar.frame.minY }

    private func showOffer() {
        offer.view.isHidden = offer.rootView.logins.isEmpty && !offer.rootView.details
        view.setNeedsLayout()
    }

    private var shownAddress = ""

    private func update() {
        guard isViewLoaded, let tab = model.current else { return }
        // Without a page there is nothing to fill the screen with, and an address is needed.
        if userIsFullscreen, tab.address.isEmpty || tab.failure != 0 || tab.crashed { userIsFullscreen = false; showFullscreen() }
        let tabs = [self.tab(on: 0), self.tab(on: 1)], pages = tabs.compactMap { $0?.page?.view }
        for view in pageArea.subviews where view !== split && view !== mark && !splitTarget.owns(view) && !pages.contains(view) { view.removeFromSuperview() }
        for page in pages where page.superview !== pageArea {
            page.frame = pageArea.bounds
            pageArea.addSubview(page)
        }
        // What was typed belonged to a tab that is not shown any more, or to a field that is not.
        if let typedTab, typedTab !== tab || typedHalf != isHalved { ([addressBar] + halfBars.map(\.address)).forEach { $0.endEditing() } }
        let begin = tab.address.prefix { $0 != "#" }
        if shownPage !== tab.page?.view {
            shownPage = tab.page?.view
            endFind()
            holdBar()
        } else if begin != shownAddress { holdBar() }
        shownAddress = String(begin)
        for (side, one) in tabs.enumerated() {
            showStartPage(!bare && one?.address.isEmpty == true, side)
            showFailure(of: one, side)
        }
        showApp(in: tab)
        backButton.isEnabled = tab.canGoBack
        forwardButton.isEnabled = tab.canGoForward
        let owner = model.extensions.owner
        if isHalved { for (half, one) in zip(halfBars, tabs) { if let one { half.show(one, of: owner(one)) } } } else { addressBar.show(tab, of: owner(tab)) }
        for one in tabs { one?.followReader { [weak self] in self?.update() } }
        askNext()
        if isWide { slimBar.show(tab) } else { smallBar.show(tab) }
        watcher.look(at: tab)
        view.setNeedsLayout()
        overrideUserInterfaceStyle = tab.isPrivate ? .dark : .unspecified
        paintGround()
        if !tab.crashed { stoppedTab = nil } else if stoppedTab !== tab, presentedViewController == nil {
            stoppedTab = tab
            tellStopped(tab)
        }
    }

    /// The bar over pages that are not its own, its icon until there is a page, and the way the device is to be held.
    private func showApp(in tab: Tab) {
        let app = app, own = app.map { tab.opener == nil && ($0.contains(tab.address) || $0.isStart(tab.address)) && tab.failure != -200 } ?? true
        appBar.isHidden = fullscreen || app == nil || (own && app?.display != "minimal-ui")
        if !appBar.isHidden { appBar.show(tab, own: own) }
        splash.isHidden = app == nil || !own || tab.drawn || tab.failure != 0 || tab.crashed
        if let app, !splash.isHidden { splash.show(app, model.picture(of: app)) }
        appOrientations = own ? app?.orientations ?? .all : .all
        // There is no button for it, and nobody can know.
        if let app, app.told < 3, toldApp !== tab {
            toldApp = tab
            model.change(app) { $0.told += 1 }
            showNote(L("Swipe from the left edge to see your tabs."))
        }
    }
    private weak var toldApp: Tab?

    private func showFailure(of tab: Tab?, _ side: Int) {
        let wanted = tab.map { $0.failure != 0 && !$0.address.isEmpty } == true
        if let old = failures[side], !wanted || old.rootView.tab !== tab {
            old.willMove(toParent: nil)
            old.view.removeFromSuperview()
            old.removeFromParent()
            failures[side] = nil
        }
        guard wanted, let tab, failures[side] == nil else { return }
        let page = UIHostingController(rootView: Failure(tab: tab))
        addChild(page)
        view.insertSubview(page.view, aboveSubview: pageArea)
        page.didMove(toParent: self)
        failures[side] = page
    }

    /// The page crashed or needed more memory than the engine has here.
    private func tellStopped(_ tab: Tab) {
        let alert = UIAlertController(title: L("This page stopped"), message: L("It may need too much memory."), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L("Reload"), style: .default) { _ in tab.page?.reload() })
        if let url = PageMenu.inSafari(tab.address) { alert.addAction(UIAlertAction(title: L("Open in Safari"), style: .default) { _ in UIApplication.shared.open(url) }) }
        alert.addAction(UIAlertAction(title: L("Cancel"), style: .cancel))
        present(alert, animated: true)
    }

    // MARK: Documents

    /// The engine cannot draw PDF files, so they are downloaded and the system shows them, with search and sharing.
    func showDocument(_ path: String) -> Bool {
        guard path.lowercased().hasSuffix(".pdf"), presentedViewController == nil, UIApplication.shared.applicationState == .active else { return false }
        let preview = QLPreviewController()
        document = URL(filePath: path)
        preview.dataSource = self
        preview.delegate = self
        present(preview, animated: true)
        return true
    }

    // MARK: Pulling the bar up

    /// The page gets smaller with the finger; let go high enough, all tabs are there.
    @objc private func barPulled(_ pan: UIPanGestureRecognizer) {
        let way = pan.translation(in: view)
        switch pan.state {
        case .began:
            let shown = [failures[0]?.view, startPages[0].view].compactMap { $0 }.first { !$0.isHidden } ?? pageArea
            lift = Lift(of: shown, in: view, below: bar)
        case .changed: lift?.move(way)
        default:
            let lift = lift
            self.lift = nil
            // A quick swipe is enough.
            if pan.state == .ended, -way.y > Lift.far || pan.velocity(in: view).y < -700 { lift?.leave(); showTabs() } else { lift?.fall() }
        }
    }

    fileprivate var canPullBar: Bool {
        let speed = barPull.velocity(in: view)
        return !isWide && speed.y < 0 && -speed.y > abs(speed.x) && !isTyping && !address.isEditing && presentedViewController == nil && lift == nil
    }

    // MARK: Full screen

    func setFullscreen(_ on: Bool, for page: any SolenTab) {
        guard page === model.current?.page || !on else { return }
        let new = on && !pageIsFullscreen
        pageIsFullscreen = on
        showFullscreen()
        // Always, as in Chrome: a page can look like the whole device, and need not have a button for leaving.
        if new { takeKeys(); showNote(L("Swipe from the left edge to leave full screen.")) }
    }

    private func leavePageFullscreen() { if pageIsFullscreen { model.current?.page?.leaveFullscreen() } }

    /// Escape reaches this only when something takes the keys.
    private func takeKeys() { if view.window?.holdsKeys == false { becomeFirstResponder() } }

    /// The page alone, without tabs and address, until the user pinches twice.
    func enterFullscreen() {
        userIsFullscreen = true
        showFullscreen()
        // There may be no page to fill the screen with.
        guard userIsFullscreen else { return }
        takeKeys()
        showNote(L("Pinch in twice to leave full screen."))
    }

    /// The page's own full screen first, then the user's.
    @objc private func escapeFullscreen() { if pageIsFullscreen { leavePageFullscreen() } else { leaveFullscreen() } }

    /// Two pinches in a row, Escape, or something that needs the bars.
    private func leaveFullscreen() {
        leavePageFullscreen()
        guard userIsFullscreen else { return }
        userIsFullscreen = false
        showFullscreen()
        holdBar()
    }

    override func accessibilityPerformEscape() -> Bool { defer { escapeFullscreen() }; return fullscreen }

    private var lastPinch = Date.distantPast
    @objc private func pinched(_ pinch: UIPinchGestureRecognizer) {
        guard userIsFullscreen, pinch.state == .ended, pinch.scale < 0.85 else { return }
        if Date.now.timeIntervalSince(lastPinch) < 4 { lastPinch = .distantPast; leaveFullscreen() } else {
            lastPinch = .now
            showNote(L("Pinch in once more to leave full screen."))
        }
    }

    /// As in Safari: beside the page goes on its background, and behind the clock the colour that it wants for the browser.
    private func paintGround() {
        var beside = UIColor.systemBackground, behindClock: UIColor?
        if pageIsFullscreen { beside = .black } else if let app {
            let page = model.current?.page
            beside = (splash.isHidden ? page?.pageColor ?? nil : nil) ?? UIColor(web: app.ground) ?? beside
            behindClock = !appBar.isHidden ? .systemBackground : splash.isHidden ? (page?.themeColor ?? nil) ?? UIColor(web: app.theme) ?? beside : beside
            appBar.backgroundColor = .systemBackground
        } else if !isWide, let tab = model.current, let page = tab.page, !tab.address.isEmpty, tab.failure == 0, !tab.crashed, let color = page.pageColor ?? nil {
            beside = color
            // A turned iPhone shows no clock.
            if view.safeAreaInsets.top > 0 { behindClock = (page.themeColor ?? nil) ?? color }
        }
        // A colour quite unlike the page's own is that of a header right below, which goes on here while it is there.
        let named = app != nil ? nil : behindClock.flatMap { abs($0.light - beside.light) > 0.25 ? $0 : nil }
        headerWatcher.look(at: app == nil ? model.current : nil, named: named, ground: beside)
        let header = named == nil ? nil : headerWatcher.header
        if named != nil { behindClock = header ?? beside }
        clockIsDark = behindClock.map { !$0.isLight }
        clockGlass.isHidden = !goesBehindClock || model.current?.page?.responds(to: #selector(SolenTab.goBehindClock(_:))) != true
        // The start page has nothing to go on with.
        let even = behindClock == nil || header != nil
        clockGlass.frame = CGRect(x: 0, y: 0, width: view.bounds.width, height: view.safeAreaInsets.top)
        clockGlass.paint(behindClock ?? beside, even: even, dark: clockIsDark ?? (traitCollection.userInterfaceStyle == .dark))
        guard view.backgroundColor != beside || clock.backgroundColor != behindClock else { return }
        view.backgroundColor = beside
        clock.backgroundColor = behindClock
    }
    private var clockIsDark: Bool? { didSet { if clockIsDark != oldValue { setNeedsStatusBarAppearanceUpdate() } } }
    override var preferredStatusBarStyle: UIStatusBarStyle { clockIsDark.map { $0 ? .lightContent : .darkContent } ?? .default }

    private func showFullscreen() {
        setNeedsStatusBarAppearanceUpdate()
        setNeedsUpdateOfHomeIndicatorAutoHidden()
        update()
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
    /// What the app in front asks for in its manifest.
    private var appOrientations = UIInterfaceOrientationMask.all {
        didSet {
            guard appOrientations != oldValue else { return }
            setNeedsUpdateOfSupportedInterfaceOrientations()
            view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: appOrientations)) { _ in }
        }
    }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        orientations != .all ? orientations : appOrientations != .all ? appOrientations : traitCollection.userInterfaceIdiom == .pad ? .all : .allButUpsideDown
    }

    private var isImmersive: Bool { fullscreen || (app?.display == "fullscreen" && appBar.isHidden) }
    override var prefersStatusBarHidden: Bool { isImmersive }
    override var prefersHomeIndicatorAutoHidden: Bool { isImmersive }

    // MARK: Actions

    private func submit(_ text: String, side: Int) {
        if let tab = tab(on: side), tab !== model.current { model.select(tab) }
        submit(text)
    }

    private func submit(_ text: String) {
        address.endEditing()
        if model.extensions.entered(text) { return }
        if let panel = Panel(chrome: text), panel != .extensions || model.extensions.possible { return showPanel(panel) }
        guard let tab = model.current else { return }
        model.load(text, in: tab)
    }

    /// The tab whose address is being typed, and whether it had half of the bar.
    private weak var typedTab: Tab?
    private var typedHalf = false

    private func edited(_ text: String?) {
        typedTab = text == nil ? nil : model.current
        typedHalf = isHalved
        asking?.cancel()
        // The last ones stay until there are new ones, so that the list does not jump.
        if text?.isEmpty != false || model.current?.isPrivate == true { suggestions.rootView.searches = [] }
        suggestions.rootView.start = text?.isEmpty == true && !isWide ? StartPage(model: model, open: { [weak self] in self?.submit($0) }) : nil
        if model.extensions.typed(text) { suggestions.rootView.searches = []; return suggest(Found()) }
        let found = text.map { model.suggestions(for: $0) }
        suggest(found)
        guard let text, !text.isEmpty, let found else { return connected = [] }
        connect(ahead: found)
        asking = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, let found = await self?.model.searches(for: text), !Task.isCancelled, let self else { return }
            suggestions.rootView.searches = found
            suggest(suggestions.rootView.found)
        }
    }

    /// The servers that were connected since typing began.
    private var connected: Set<String> = []

    /// While an address is typed, as in Chrome: the search engine, if it may be asked for suggestions, and the website that the text most likely
    /// means have their connections ready when the page is opened.
    private func connect(ahead found: Found) {
        guard model.current?.isPrivate == false else { return }
        let site = found.leads ? found.pages.first.flatMap { found.tabs.contains($0.id) ? nil : $0.address } : nil
        for address in [model.asksSearchEngine && model.extensions.wishes.asksSearchEngine ? model.search(for: "a") : nil, site].compactMap({ $0 }) {
            if let host = URL(string: address)?.host(), connected.insert(host).inserted { model.engine.connect?(to: address) }
        }
    }

    /// Pages below the text in the address field; nil ends it.
    func suggest(_ found: Found?) {
        suggestions.rootView.found = found ?? Found()
        suggestions.rootView.deletable = model.extensions.deletable
        suggestions.view.isHidden = found == nil || (isWide && found?.pages.isEmpty != false && suggestions.rootView.searches.isEmpty)
        suggestions.view.layer.cornerRadius = isWide ? 22 : 0
        suggestions.view.clipsToBounds = true
        view.setNeedsLayout()
        UIView.animate(withDuration: 0.2) { self.view.layoutIfNeeded() }
    }

    private func delete(_ page: Page) {
        model.extensions.delete(page)
        suggestions.rootView.found.pages.removeAll { $0.id == page.id }
        suggest(suggestions.rootView.found)
    }

    /// A tab that was found while typing. The one where the typing began goes if it was only opened for that.
    private func show(_ id: UUID) {
        let old = model.current
        address.endEditing()
        guard let tab = model.tabs.first(where: { $0.id == id }) else { return }
        model.select(tab)
        if let old, old !== tab, old.address.isEmpty, old.partner == nil { model.close(old) }
    }

    /// What was pasted into the address.
    func take(_ text: String, in tab: Tab?) {
        if let tab, tab !== model.current { model.select(tab) }
        submit(text)
    }

    /// `turning`: the first one comes after the last one, as with the keys in Chrome. A swipe past the last one opens a new tab.
    private func step(_ by: Int, turning: Bool = false) {
        guard let current = model.current else { return }
        let tabs = model.tabs(private: current.isPrivate)
        guard let index = tabs.firstIndex(where: { $0 === current }) else { return }
        let after = Array(tabs[(index + 1)...]), before = Array(tabs[..<index])
        let next = (by > 0 ? after + (turning ? before : []) : before.reversed() + (turning ? after.reversed() : [])).first { model.group(of: $0)?.collapsed != true }
        guard next != nil || (!turning && by > 0 && !current.address.isEmpty) else { return }
        let change = { [model] in if let next { model.select(next) } else { model.open("", isPrivate: current.isPrivate) } }
        if isHalved || next === model.beside && next != nil { return change() }
        let shown = [failures[0]?.view, startPages[0].view].compactMap { $0 }.first { !$0.isHidden } ?? pageArea
        slide(shown, to: (by > 0) == view.readsFromRight ? 1 : -1, below: isWide ? header : bar, change)
    }

    /// The overview and the lists: what a link from outside closes, to be seen. A question or something half done above them stays.
    private let covers = NSHashTable<UIViewController>.weakObjects()
    func uncover() {
        let above = sequence(first: self as UIViewController, next: \.presentedViewController).dropFirst()
        if presentedViewController != nil, above.allSatisfy(covers.contains) { dismiss(animated: false) }
    }

    func showTabs() {
        // The page stays behind the overview, so that its picture can still be taken.
        for tab in [model.current, model.beside].compactMap({ $0 }) where !tab.address.isEmpty { tab.page?.snapshot(withWidth: 320) { if let image = $0 { tab.picture = image } } }
        weak var shown: UIViewController?
        let grid = UIHostingController(rootView: TabGrid(model: model, share: { [weak self] in self?.share($0.compactMap { URL(string: $0.address) }) { _ in } }, present: { [weak self] in self?.presentOnTop($0) }, close: { [weak self] in self?.dismiss(animated: true) }, darken: { dark in UIView.animate(withDuration: 0.25) { shown?.overrideUserInterfaceStyle = dark ? .dark : .unspecified } }))
        shown = grid
        covers.add(grid)
        grid.overrideUserInterfaceStyle = model.isPrivate ? .dark : .unspecified
        grid.modalPresentationStyle = .overFullScreen
        grid.modalTransitionStyle = .crossDissolve
        // Otherwise the clock keeps the colour that suits the page below.
        grid.modalPresentationCapturesStatusBarAppearance = true
        present(grid, animated: true)
    }

    func showPanel(_ panel: Panel) {
        let view = PanelView(model: model, panel: panel, open: { [weak self] address in
            self?.dismiss(animated: true)
            self?.submit(address)
        }).onDisappear { [weak self] in
            if panel == .downloads { self?.downloadsSeen() }
            if panel == .notifications { self?.model.readNotices() }
        }
        let list = UIHostingController(rootView: view)
        covers.add(list)
        presentOnTop(list)
    }

    /// The button for the downloads goes back into the menu once they were looked at.
    fileprivate func downloadsSeen() { downloaded = model.transfers.contains { $0.state == "running" } }

    func showSite(_ tab: Tab) { presentOnTop(UIHostingController(rootView: SiteSettings(model: model, tab: tab))) }

    func savePage(_ tab: Tab) {
        guard !tab.printing else { return }
        Task { [weak self] in
            let file = await tab.saved(with: self?.model.extensions.debuggers[tab.number]?.debugger)
            if file != nil { self?.downloaded = true }
            self?.showNote(file.map { L("Downloaded") + ": " + $0.lastPathComponent } ?? L("The page could not be saved."))
        }
    }

    func printPage(_ tab: Tab) {
        guard !tab.printing, tab.canPrint, let page = tab.page else { return }
        tab.printing = true
        showNote(L("Preparing the page…"))
        let paper = Locale.current.measurementSystem == .us ? CGSize(width: 612, height: 792) : CGSize(width: 595, height: 842)
        page.print?(onPaper: paper, margin: 28) { [weak self, weak tab] data in
            tab?.printing = false
            guard let self, let tab else { return }
            guard let data else { return showNote(L("The page could not be printed.")) }
            let sheet = UIPrintInteractionController.shared, info = UIPrintInfo.printInfo()
            info.jobName = tab.name
            sheet.printInfo = info
            sheet.printingItem = data
            let done: UIPrintInteractionController.CompletionHandler = { _, _, _ in tab.lastPrint = .now }
            if isWide { sheet.present(from: menuButton.bounds, in: menuButton, animated: true, completionHandler: done) } else { sheet.present(animated: true, completionHandler: done) }
        }
    }

    /// The page called window.print().
    func pageWantsToPrint(_ tab: Tab) {
        // A page that asks again and again must leave time to close it.
        guard tab === model.current, presentedViewController == nil, Date.now.timeIntervalSince(tab.lastPrint) > 3 else { return }
        printPage(tab)
    }

    func share(_ address: String? = nil) {
        guard let url = URL(string: address ?? model.current?.address ?? "") else { return }
        share([url]) { _ in }
    }

    func share(_ items: [Any], _ done: @escaping (Bool) -> Void) {
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        var answered = false
        sheet.completionWithItemsHandler = { _, shared, _, _ in if !answered { answered = true; done(shared) } }
        // Over another screen, such as the overview, there is no button to point at.
        let below = top, anchor: UIView = below === self ? menuButton : below.view
        sheet.popoverPresentationController?.sourceView = anchor
        if below !== self {
            sheet.popoverPresentationController?.sourceRect = CGRect(x: anchor.bounds.midX, y: anchor.bounds.midY, width: 0, height: 0)
            sheet.popoverPresentationController?.permittedArrowDirections = []
        }
        presentOnTop(sheet)
    }

    /// `action`: what a tap on the note does, and its name.
    func showNote(_ text: String, action: (name: String, run: () -> Void)? = nil) {
        let label = UILabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.numberOfLines = 2
        label.textAlignment = .center
        let glass = Glass(touchable: action != nil)
        let button = action.map { action in
            UIButton(configuration: .plain(), primaryAction: UIAction(title: action.name) { [weak glass] _ in glass?.removeFromSuperview(); action.run() })
        }
        let more = button?.sizeThatFits(CGSize(width: 200, height: 44)).width ?? 0
        let size = label.sizeThatFits(CGSize(width: view.bounds.width - 88 - more, height: view.bounds.height / 3)), height = max(size.height + 20, button == nil ? 0 : 48), width = size.width + 40 + more
        glass.frame = CGRect(x: view.bounds.midX - width / 2, y: isWide ? topEdge + 12 : lowEdge - height - 12, width: width, height: height)
        label.frame = CGRect(x: 20, y: (height - size.height) / 2, width: size.width, height: size.height)
        glass.contentView.addSubview(label)
        if let button {
            button.frame = CGRect(x: label.frame.maxX + 8, y: 0, width: more, height: height)
            glass.contentView.addSubview(button)
            glass.contentView.mirror(label, button)
        }
        view.addSubview(glass)
        UIAccessibility.post(notification: .announcement, argument: text)
        // Not as a delay of the animation, during which the button would get no touches.
        DispatchQueue.main.asyncAfter(deadline: .now() + (action == nil ? 3 : 4)) {
            UIView.animate(withDuration: 0.4) { glass.alpha = 0 } completion: { _ in glass.removeFromSuperview() }
        }
    }

    /// To the reading list or the bookmarks, where nothing else shows that it worked.
    func added(_ name: String, action: (name: String, run: () -> Void)? = nil) {
        showNote(String(format: L("“%@” was added"), name.count > 40 ? name.prefix(40).trimmingCharacters(in: .whitespaces) + "…" : name), action: action)
    }

    /// What is in front of everything else.
    var top: UIViewController {
        var top: UIViewController = self
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }

    /// iOS drops what is presented while another sheet, such as the file picker, is still leaving.
    func presentOnTop(_ next: UIViewController, then: (() -> Void)? = nil) {
        guard top.presentedViewController == nil else { return DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.presentOnTop(next, then: then) } }
        next.staysSheet()
        top.present(next, animated: true) { next.closesBeside(); then?() }
        next.closesBeside()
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
    /// A page of an extension that closed below a question goes after the answer.
    weak var pageBelowQuestion: UIViewController?
    func questionIsAbove(_ page: UIViewController) -> Bool { onScreen.map { $0.alert.presentingViewController === (page.navigationController ?? page) } ?? false }
    /// The devices that are asked for a passkey, by the number of the request.
    var passkeyPhones: [String: PhonePasskey] = [:]

    /// One question at a time. A question of a `page` waits until its tab is shown, and `withdrawn` is called instead of
    /// `done` when the page goes away before there is an answer.
    /// With `choices`, `done` gets the number of the chosen one.
    func ask(_ title: String, _ message: String, accept: String = "", choices: [String] = [], refuse: String? = nil, fields: Bool = false, hasChoice: Bool = true, of page: (any SolenTab)? = nil,
             withdrawn: @escaping () -> Void = {}, done: @escaping (Bool, [String]) -> Void) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        if fields {
            alert.addTextField { $0.placeholder = L("User Name"); $0.textContentType = .username; $0.autocapitalizationType = .none }
            alert.addTextField { $0.placeholder = L("Password"); $0.textContentType = .password; $0.isSecureTextEntry = true }
        }
        let finish = { [weak self, weak alert] (accepted: Bool, choice: Int?) in
            done(accepted, choice.map { ["\($0)"] } ?? alert?.textFields?.map { $0.text ?? "" } ?? [])
            self?.questionLeft()
        }
        if hasChoice { alert.addAction(UIAlertAction(title: refuse ?? (fields ? L("Cancel") : L("Don't Allow")), style: .cancel) { _ in finish(false, nil) }) }
        for (index, choice) in choices.enumerated() { alert.addAction(UIAlertAction(title: choice, style: .default) { _ in finish(true, index) }) }
        if choices.isEmpty { alert.addAction(UIAlertAction(title: accept, style: .default) { _ in finish(true, nil) }) }
        questions.append(Asked(page: page, host: page.flatMap { URL(string: $0.address)?.host() }, alert: alert, withdraw: withdrawn))
        askNext()
    }

    /// Something the user has to know, but cannot decide.
    func tell(_ title: String, _ message: String) { ask(title, message, accept: L("OK"), hasChoice: false) { _, _ in } }

    private func questionLeft() {
        onScreen = nil
        guard let below = pageBelowQuestion?.presentingViewController else { return askNext() }
        pageBelowQuestion = nil
        below.dismiss(animated: true) { [weak self] in self?.askNext() }
    }

    func askNext() {
        guard onScreen == nil, let next = questions.firstIndex(where: { $0.isFrom(model.current?.page) }) else { return }
        let one = questions.remove(at: next)
        onScreen = one
        presentOnTop(one.alert)
    }

    /// The page went to another website or its tab was closed.
    func withdrawQuestions(of page: any SolenTab, closed: Bool = false) {
        let host = URL(string: page.address)?.host()
        withdraw { $0.page != nil && $0.isFrom(page) && (closed || $0.host != host) }
    }

    private func withdraw(_ gone: (Asked) -> Bool) {
        let old = questions.filter(gone)
        questions.removeAll(where: gone)
        old.forEach { $0.withdraw() }
        guard let one = onScreen, gone(one) else { return }
        one.withdraw()
        let next = { [weak self] in self?.questionLeft() ?? () }
        if let below = one.alert.presentingViewController { below.dismiss(animated: true, completion: next) } else { next() }
    }

    /// What a long press on a link or a picture of a page offers.
    func menu(link: String?, image: String?, of tab: Tab?, isPrivate: Bool) -> [UIMenuElement] {
        func item(_ name: String, _ symbol: String, _ action: @escaping () -> Void) -> UIAction {
            UIAction(title: L(name), image: UIImage(systemName: symbol)) { _ in action() }
        }
        var groups: [[UIMenuElement]] = []
        if let link {
            var open = [
                item("Open in New Tab", "plus.square.on.square") { [model] in model.open(link, isPrivate: isPrivate, always: true) },
                item("Open in Background", "square.stack") { [model] in model.openInBackground(link, isPrivate: isPrivate) },
            ]
            if fitsTwo { open.append(item("Open Beside", "rectangle.split.2x1") { [model] in model.showBeside(model.add(link, isPrivate: isPrivate, shown: false)) }) }
            if !isPrivate { open.append(item("Open in Private Tab", "hand.raised") { [model] in model.open(link, isPrivate: true, always: true) }) }
            groups += [open, [
                item("Copy Link", "link") { UIPasteboard.general.url = URL(string: link) },
                item("Share Link", "square.and.arrow.up") { [weak self] in self?.share(link) },
            ] + (isPrivate ? [] : [item("Add to Reading List", "eyeglasses") { [weak self, model] in model.addReading(URL(string: link)?.host() ?? link, link); self?.added(URL(string: link)?.host() ?? link) }])]
        }
        if let image {
            let pictures = Pictures(tab?.page) { [weak self] in self?.showNote($0) }
            groups.append([
                item("Save to Photos", sign("photo.badge.arrow.down", or: "square.and.arrow.down")) { pictures.toPhotos(image) },
                item("Save to Files", "folder") { [weak self] in pictures.file(image) { file in self?.presentOnTop(UIDocumentPickerViewController(forExporting: [file], asCopy: true)) } },
                item("Copy Image", "doc.on.doc") { pictures.copy(image) },
                item("Share Image", "square.and.arrow.up") { [weak self] in pictures.file(image) { self?.share([$0]) { _ in } } },
                item("Open Image in New Tab", "photo") { [model] in model.open(image, isPrivate: isPrivate, always: true) },
            ])
        }
        return groups.count < 2 ? groups.first ?? [] : groups.map { UIMenu(options: .displayInline, children: $0) }
    }

    /// What the menu of selected text offers after Copy and Select All.
    func menu(text: String, isEditable: Bool, of tab: Tab?, isPrivate: Bool) -> [UIMenuElement] {
        func item(_ name: String, _ action: @escaping () -> Void) -> UIAction { UIAction(title: L(name)) { _ in action() } }
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let own = words.isEmpty ? [] : [
            item("Search") { [model] in model.open(model.search(for: words), isPrivate: isPrivate, always: true) },
            item("Look Up") { [weak self] in self?.presentOnTop(UIReferenceLibraryViewController(term: words)) },
        ] + translation(of: words) + [
            item("Share") { [weak self] in self?.share([text]) { _ in } },
        ]
        return own + (tab.map { extensionMenu(text: text, isEditable: isEditable, tab: $0) } ?? [])
    }

    /// iOS lets apps open its translation since 17.4; before, it has an entry of its own in the menu.
    private func translation(of words: String) -> [UIAction] {
        if #available(iOS 17.4, *) { [UIAction(title: L("Translate")) { [weak self] _ in self?.translate(words) }] } else { [] }
    }

    /// It lies in a sheet that only SwiftUI can open.
    @available(iOS 17.4, *) private func translate(_ text: String) {
        let host = UIHostingController(rootView: TranslationSheet(text: text) { [weak self] in self?.dismiss(animated: false) })
        host.view.backgroundColor = .clear
        host.modalPresentationStyle = .overFullScreen
        presentOnTop(host)
    }

    // MARK: Find on page

    func beginFind() {
        guard findBar == nil else { return }
        leaveFullscreen()
        let find = FindBar { [weak self] text, forward, next in self?.model.current?.page?.find(text, forward: forward, next: next) }
        find.onDone = { [weak self] in self?.endFind() }
        findBar = find
        address.isUserInteractionEnabled = false
        address.alpha = 0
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
        for field in [addressBar] + halfBars.map(\.address) {
            field.isUserInteractionEnabled = true
            field.alpha = 1
        }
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
            key("d", .command, "Add Bookmark", #selector(keyBookmark)),
            key("y", .command, "History", #selector(keyHistory)),
            key(",", .command, "Settings", #selector(keySettings)),
            key(".", .command, "Stop", #selector(keyStop)),
            key("\\", [.command, .shift], "Tabs", #selector(keyTabs)),
            key("\t", .control, "Next Tab", #selector(keyNext)),
            key("\t", [.control, .shift], "Previous Tab", #selector(keyPrevious)),
        ] + quiet([("]", [.command, .shift], #selector(keyNext)), ("[", [.command, .shift], #selector(keyPrevious)), ("g", .command, #selector(keyFindNext)), ("g", [.command, .shift], #selector(keyFindPrevious))]
            + (1...9).map { (String($0), .command, #selector(keyNumber)) }) + (fullscreen ? [key(UIKeyCommand.inputEscape, [], "Leave Full Screen", #selector(escapeFullscreen))] : []) + extensionKeys(#selector(keyExtension))
    }

    /// Second ways to something, and those that would make the list of all shortcuts long: without a name they are not in it.
    private func quiet(_ keys: [(String, UIKeyModifierFlags, Selector)]) -> [UIKeyCommand] {
        keys.map { input, flags, action in
            let command = UIKeyCommand(input: input, modifierFlags: flags, action: action)
            command.wantsPriorityOverSystemBehavior = true
            return command
        }
    }

    @objc private func keyExtension(_ command: UIKeyCommand) {
        guard let words = command.propertyList as? [String], words.count == 2, let one = model.extensions.find(words[0]) else { return }
        model.extensions.run(words[1], of: one)
    }

    @objc private func keyNewTab() { address.endEditing(); model.open("", isPrivate: model.isPrivate); address.beginEditing() }
    @objc private func keyNewPrivateTab() { address.endEditing(); model.open("", isPrivate: true); address.beginEditing() }
    @objc private func keyClose() { if let tab = model.current { model.close(tab) } }
    @objc private func keyAddress() { leaveFullscreen(); if app == nil { address.beginEditing() } }
    @objc private func keyReload() { model.current?.page?.reload() }
    @objc private func keyTools() { toggleTools() }
    @objc private func keyFind() { if app == nil, model.current?.address.isEmpty == false { beginFind() } }
    @objc private func keyReopen() { model.reopen() }
    @objc private func keySave() { if let tab = model.current, tab.canBeInspected, !tab.address.isEmpty { savePage(tab) } }
    @objc private func keyPrint() { if let tab = model.current, tab.canPrint, !tab.address.isEmpty { printPage(tab) } }
    @objc private func keyLarger() { model.current?.changeZoom(by: 1) }
    @objc private func keySmaller() { model.current?.changeZoom(by: -1) }
    @objc private func keyActualSize() { model.current?.setZoom(1) }
    @objc private func keyBack() { model.current?.page?.goBack() }
    @objc private func keyForward() { model.current?.page?.goForward() }
    @objc private func keyBookmark() { if let tab = model.current, !tab.address.isEmpty { if model.isBookmarked(tab.address) { model.removeBookmark(tab.address) } else { addBookmark(tab) } } }
    @objc private func keyHistory() { showPanel(.history) }
    @objc private func keySettings() { showPanel(.settings) }
    @objc private func keyStop() { model.current?.page?.stop() }
    @objc private func keyTabs() { if presentedViewController == nil { showTabs() } }
    @objc private func keyFindNext() { findBar?.again(forward: true) }
    @objc private func keyFindPrevious() { findBar?.again(forward: false) }
    /// 9 is the last one, as in Chrome.
    @objc private func keyNumber(_ command: UIKeyCommand) {
        let tabs = model.tabs(private: model.isPrivate)
        guard let number = command.input.flatMap(Int.init), let tab = number == 9 ? tabs.last : tabs.indices.contains(number - 1) ? tabs[number - 1] : nil else { return }
        model.select(tab)
    }
    @objc private func keyNext() { step(1, turning: true) }
    @objc private func keyPrevious() { step(-1, turning: true) }
}

private extension UIView {
    var holdsKeys: Bool { isFirstResponder || subviews.contains(where: \.holdsKeys) }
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
        let glass = Glass()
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
    func again(forward: Bool) { run(forward: forward, next: true) }
    func show(_ match: Int, of count: Int) {
        matches.text = field.text?.isEmpty != false ? nil : match > 0 ? "\(match)/\(count)" : "\(count)"
        matches.textColor = count == 0 ? .systemRed : .secondaryLabel
    }
    override var canBecomeFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { field.becomeFirstResponder() }
    func textFieldShouldReturn(_ textField: UITextField) -> Bool { run(forward: true, next: true); return false }
}

extension BrowserController: QLPreviewControllerDataSource, QLPreviewControllerDelegate, UIGestureRecognizerDelegate, UIScrollViewDelegate {
    func scrollViewShouldScrollToTop(_ view: UIScrollView) -> Bool { clockTapped(); return false }
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { gesture !== barPull }
    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool { gesture !== barPull || canPullBar }
    func previewControllerDidDismiss(_ controller: QLPreviewController) { downloadsSeen() }
    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { document == nil ? 0 : 1 }
    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem { (document ?? URL.documentsDirectory) as NSURL }
}
