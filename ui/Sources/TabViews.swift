import SwiftUI
import UIKit

private struct TabSound: View {
    @ObservedObject var tab: Tab
    var body: some View {
        if tab.recorded { Image(systemName: "record.circle").font(.caption2).foregroundStyle(.red).accessibilityLabel(L("Is being recorded")) }
        if tab.muted { Image(systemName: "speaker.slash.fill").font(.caption2) } else if tab.audible { Image(systemName: "speaker.wave.2.fill").font(.caption2) }
    }
}

// MARK: Overview

struct TabGrid: View {
    @ObservedObject var model: Model
    @State private var search = ""
    /// The page of the overview: the normal tabs or the private ones.
    @State private var showsPrivate: Bool
    /// Tabs that are chosen for something; nil while a tap opens a tab.
    @State private var chosen: Set<UUID>?
    /// The question before several go at once.
    @State private var closing = false
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.colorScheme) private var scheme
    let share: ([Tab]) -> Void
    let present: (UIViewController) -> Void
    let close: () -> Void
    /// The private half is dark, whatever the system's style is.
    let darken: (Bool) -> Void

    init(model: Model, share: @escaping ([Tab]) -> Void, present: @escaping (UIViewController) -> Void, close: @escaping () -> Void, darken: @escaping (Bool) -> Void) {
        _model = ObservedObject(wrappedValue: model)
        self.share = share
        self.present = present
        self.close = close
        self.darken = darken
        _showsPrivate = State(initialValue: model.isPrivate)
    }

    private var tabs: [Tab] { model.tabs(private: showsPrivate) }
    private var chosenTabs: [Tab] { tabs.filter { chosen?.contains($0.id) == true } }

    var body: some View {
        NavigationStack {
            // Not a TabView with pages: that one puts the first row under the bar, and nothing shows through the glass.
            ZStack {
                if showsPrivate { page(private: true).transition(.move(edge: .trailing)) } else { page(private: false).transition(.move(edge: .leading)) }
            }
            .searchable(text: $search, prompt: L("Search Tabs"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if chosen == nil { plainBar } else { choosingBar }
            }
        }
        .onAppear { darken(showsPrivate); model.showsPrivateTabs = showsPrivate }
        .whenChanged(showsPrivate) { chosen = nil; darken($0); model.showsPrivateTabs = $0 }
        .onDisappear { model.showsPrivateTabs = false }
    }

    private func closeChosen() {
        let some = chosenTabs
        // The shown one last, so that the others are not shown one after another.
        some.filter { $0 !== model.current }.forEach(model.close)
        if let current = model.current, some.contains(where: { $0 === current }) { model.close(current) }
        chosen = nil
    }

    private func count(_ number: Int) -> String { String(format: L(number == 1 ? "%d Tab" : "%d Tabs"), number) }

    private func leave() {
        // The page that is looked at decides about the mode, also without choosing a tab.
        if showsPrivate != model.isPrivate, !showsPrivate || !tabs.isEmpty { model.enter(private: showsPrivate) }
        close()
    }

    /// In sight at once, with its name. In the private half it opens a private tab.
    private var newTab: some View {
        Button { model.open("", isPrivate: showsPrivate, always: true); close() } label: {
            // A Label would lose its text in a toolbar.
            HStack(spacing: 6) { Image(systemName: "plus"); Text(L("New Tab")) }.fontWeight(.semibold)
        }
            .buttonStyle(.borderedProminent)
            .tint(Color(uiColor: .solen.resolvedColor(with: UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light))))
    }

    private var offersClosed: Bool { !showsPrivate && !model.recentlyClosed.isEmpty }
    private var closedTabs: some View {
        Menu(L("Recently Closed"), systemImage: "clock.arrow.circlepath") {
            ForEach(model.recentlyClosed.prefix(15)) { page in Button(page.title) { model.reopen(page); close() } }
        }
    }

    /// Wide enough for both words, which are long in some languages.
    private var switchWidth: CGFloat {
        let font = UIFont.systemFont(ofSize: 13, weight: .semibold), words = [count(model.tabs(private: false).count), L("Private")]
        return min(max(180, 2 * ((words.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0) + 20).rounded(.up)), 210)
    }

    @ToolbarContentBuilder private var plainBar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarLeading) {
            Button(L("Select")) { chosen = [] }.disabled(tabs.isEmpty)
            if width == .regular, offersClosed { closedTabs }
        }
        ToolbarItem(placement: .principal) {
            Picker(L("Tabs"), selection: $showsPrivate.animation(.snappy)) {
                Text(count(model.tabs(private: false).count)).tag(false)
                Text(L("Private")).tag(true)
            }
            .pickerStyle(.segmented)
            .frame(width: width == .regular ? 210 : switchWidth)
        }
        if width == .regular {
            ToolbarItem(placement: .topBarTrailing) { newTab }
            Gap(placement: .topBarTrailing, fixed: true)
        } else {
            // Above there is no room for more than three things.
            if offersClosed { ToolbarItem(placement: .bottomBar) { closedTabs } }
            Gap(placement: .bottomBar)
            // Two items, because the bar at the bottom keeps the colour that an item had when it came.
            if scheme == .dark { ToolbarItem(placement: .bottomBar) { newTab } } else { ToolbarItem(placement: .bottomBar) { newTab } }
        }
        ToolbarItem(placement: .topBarTrailing) { Button(L("Done"), action: leave) }
    }

    @ToolbarContentBuilder private var choosingBar: some ToolbarContent {
        let some = chosenTabs, pages = some.filter { !$0.address.isEmpty }
        ToolbarItem(placement: .topBarLeading) {
            Button(L(some.count == tabs.count ? "Select None" : "Select All")) { chosen = some.count == tabs.count ? [] : Set(tabs.map(\.id)) }
        }
        ToolbarItem(placement: .principal) { Text(some.isEmpty ? L("Select Tabs") : String(format: L("%d Selected"), some.count)).font(.headline) }
        ToolbarItem(placement: .topBarTrailing) { Button(L("Done")) { chosen = nil } }
        ToolbarItemGroup(placement: .bottomBar) {
            Button(L("Share"), systemImage: "square.and.arrow.up") { share(pages) }.disabled(pages.isEmpty)
            Spacer()
            Button(L("Copy Links"), systemImage: "link") {
                UIPasteboard.general.string = pages.map(\.address).joined(separator: "\n")
                chosen = nil
            }
            .disabled(pages.isEmpty)
            Spacer()
            Menu(L("Add to Group"), systemImage: "rectangle.3.group") {
                Button(L("New Group"), systemImage: "plus") { TabMenus(model: model, present: present).newGroup(some); chosen = nil }
                ForEach(model.groups.filter { $0.isPrivate == showsPrivate }) { group in
                    Button { model.put(some, in: group.id); chosen = nil } label: { Label { Text(group.shownTitle) } icon: { Image(uiImage: TabGroup.dot(group.tint)) } }
                }
                if some.contains(where: { $0.group != nil }) { Button(L("Remove from Group"), systemImage: "rectangle.badge.minus") { model.put(some, in: nil); chosen = nil } }
            }
            .disabled(some.isEmpty)
            Spacer()
            Menu(L("More"), systemImage: "ellipsis") {
                if model.fitsTwo, some.count == 2 { Button(L("Show Side by Side"), systemImage: "rectangle.split.2x1") { model.pair(some[0], some[1], select: some[0]); close() } }
                Button(L("Add Bookmarks"), systemImage: "bookmark") {
                    let new = pages.filter { !model.isBookmarked($0.address) }.map { Page(title: $0.name, address: $0.address) }
                    chosen = nil
                    if !new.isEmpty { present(UIHostingController(rootView: BookmarksAdder(model: model, pages: new))) }
                }
                if !showsPrivate {
                    Button(L("Add to Reading List"), systemImage: "eyeglasses") { pages.forEach { model.addReading($0.name, $0.address) }; chosen = nil }
                    let pinned = some.allSatisfy(\.pinned)
                    Button(L(pinned ? "Unpin" : "Pin"), systemImage: pinned ? "pin.slash" : "pin") { some.forEach { model.pin($0, !pinned) }; chosen = nil }
                }
                if some.contains(where: \.canMute) { Button(L("Mute"), systemImage: "speaker.slash") { some.forEach { $0.setMuted(true) }; chosen = nil } }
            }
            .disabled(some.isEmpty)
            Spacer()
            Button(L("Close Tabs"), systemImage: "trash", role: .destructive) { if some.count > 1 { closing = true } else { closeChosen() } }
                .disabled(some.isEmpty)
                .confirmationDialog(count(some.count), isPresented: $closing, titleVisibility: .visible) { Button(L("Close Tabs"), role: .destructive, action: closeChosen) }
        }
    }

    @ViewBuilder private func page(private isPrivate: Bool) -> some View {
        TabCollection(model: model, isPrivate: isPrivate, search: search, chosen: chosen, menus: TabMenus(model: model, present: present)) { tab in
            if chosen == nil { model.select(tab); close() } else if chosen?.remove(tab.id) == nil { chosen?.insert(tab.id) }
        } change: { other in if showsPrivate != other { withAnimation(.snappy) { showsPrivate = other } } }
            .ignoresSafeArea()
            .overlay {
                if model.tabs(private: isPrivate).isEmpty, isPrivate || model.appTabs.isEmpty {
                    Nothing(L(isPrivate ? "No Private Tabs" : "No Tabs"), isPrivate ? "hand.raised" : "square.on.square", isPrivate ? L("Tabs you open here do not keep history or cookies.") : nil).allowsHitTesting(false)
                }
            }
    }
}

/// The cards of one half of the overview. A held card can be put to any other place, also into another group.
private struct TabCollection: UIViewControllerRepresentable {
    // Observed by the view around it, which then updates this one.
    let model: Model
    let isPrivate: Bool
    let search: String
    let chosen: Set<UUID>?
    let menus: TabMenus
    let tap: (Tab) -> Void
    /// To the other half: true is the private one.
    let change: (Bool) -> Void

    func makeUIViewController(context: Context) -> TabCards { TabCards(self) }
    func updateUIViewController(_ cards: TabCards, context: Context) { cards.show(self) }
}

/// Rows of cards from the left. Two tabs that share the window take the room of two cards.
private final class CardLayout: UICollectionViewLayout {
    static let gap = 16.0, header = 40.0
    /// For a section: whether it has a name, and for each of its cards whether it is a pair.
    var section: (Int) -> (named: Bool, pairs: [Bool]) = { _ in (false, []) }
    private var cards: [[UICollectionViewLayoutAttributes]] = [], headers: [Int: UICollectionViewLayoutAttributes] = [:]
    private var tops: [CGFloat] = [], height = 0.0

    /// Cards have the shape of the pages, but on a phone they would be too tall.
    private func measure(_ view: UICollectionView) -> (width: CGFloat, height: CGFloat, columns: Int) {
        let room = width(view), shape = max(0.8, view.bounds.width / max(1, view.bounds.height)), least = view.bounds.width >= 600 ? 220.0 : 150
        let columns = max(1, ((room + Self.gap) / (least + Self.gap)).rounded(.down)), width = max(1, ((room + Self.gap) / columns - Self.gap).rounded(.down))
        return (width, TabCard.head + (width / shape).rounded(), Int(columns))
    }
    private func width(_ view: UICollectionView) -> CGFloat { view.bounds.width - view.safeAreaInsets.left - view.safeAreaInsets.right - 2 * Self.gap }

    override func prepare() {
        super.prepare()
        guard let view = collectionView else { return }
        let card = measure(view), left = Self.gap
        var y = 0.0
        cards = []
        headers = [:]
        tops = []
        for index in 0..<view.numberOfSections {
            let (named, pairs) = section(index)
            tops.append(y)
            if named {
                let head = UICollectionViewLayoutAttributes(forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, with: IndexPath(item: 0, section: index))
                head.frame = CGRect(x: 0, y: y, width: width(view) + 2 * left, height: Self.header)
                headers[index] = head
            }
            y += named ? Self.header + 6 : Self.gap
            var column = 0, row: [UICollectionViewLayoutAttributes] = []
            for item in 0..<view.numberOfItems(inSection: index) {
                let span = pairs.indices.contains(item) && pairs[item] ? min(2, card.columns) : 1
                if column + span > card.columns { column = 0; y += card.height + Self.gap }
                let place = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: item, section: index))
                place.frame = CGRect(x: left + CGFloat(column) * (card.width + Self.gap), y: y, width: CGFloat(span) * (card.width + Self.gap) - Self.gap, height: card.height)
                row.append(place)
                column += span
            }
            if !row.isEmpty { y += card.height }
            y += 10
            cards.append(row)
        }
        height = y
        // In Arabic the first card stands on the right.
        if view.readsFromRight { for place in cards.flatMap({ $0 }) { place.frame.origin.x = collectionViewContentSize.width - place.frame.maxX } }
    }

    override var collectionViewContentSize: CGSize { CGSize(width: collectionView.map { width($0) + 2 * Self.gap } ?? 0, height: height) }
    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? { (cards.flatMap { $0 } + headers.values).filter { $0.frame.intersects(rect) } }
    override func layoutAttributesForItem(at path: IndexPath) -> UICollectionViewLayoutAttributes? { cards.indices.contains(path.section) && cards[path.section].indices.contains(path.item) ? cards[path.section][path.item] : nil }
    override func layoutAttributesForSupplementaryView(ofKind kind: String, at path: IndexPath) -> UICollectionViewLayoutAttributes? { headers[path.section] }
    override func shouldInvalidateLayout(forBoundsChange bounds: CGRect) -> Bool { bounds.size != collectionView?.bounds.size }

    /// Where a card held at `point` belongs: the section and the number of cards before it.
    func place(at point: CGPoint) -> IndexPath? {
        guard !cards.isEmpty else { return nil }
        let section = tops.lastIndex { $0 <= point.y } ?? 0, row = cards[section]
        guard let last = row.last else { return IndexPath(item: 0, section: section) }
        if let head = headers[section], head.frame.contains(point) { return IndexPath(item: 0, section: section) }
        if point.y > last.frame.maxY + Self.gap { return IndexPath(item: row.count, section: section) }
        func away(_ frame: CGRect) -> CGFloat { hypot(max(frame.minX - point.x, 0, point.x - frame.maxX), 4 * max(frame.minY - point.y, 0, point.y - frame.maxY)) }
        guard let near = row.min(by: { away($0.frame) < away($1.frame) }) else { return nil }
        return IndexPath(item: near.indexPath.item + ((point.x > near.frame.midX) != (collectionView?.readsFromRight == true) ? 1 : 0), section: section)
    }
}

private final class TabCards: UICollectionViewController, UIGestureRecognizerDelegate, UICollectionViewDragDelegate, UICollectionViewDropDelegate {
    private var content: TabCollection
    private let layout = CardLayout()
    private var source: UICollectionViewDiffableDataSource<Int, StripEntry>!
    private var tabs: [UUID: Tab] = [:]
    /// The number of the section for tabs without a group; groups have their own.
    private static let loose = 0, apps = TabGroup(id: TabGroup.apps, title: L("Apps"), color: "grey")

    init(_ content: TabCollection) {
        self.content = content
        super.init(collectionViewLayout: layout)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        collectionView.backgroundColor = .systemBackground
        collectionView.alwaysBounceVertical = true
        // The gesture below is quicker. Once the menu is open, the finger belongs to the system, which goes on with a drag.
        collectionView.dragInteractionEnabled = true
        collectionView.dragDelegate = self
        collectionView.dropDelegate = self
        installsStandardGestureForInteractiveMovement = false
        collectionView.keyboardDismissMode = .onDrag
        for direction in [UISwipeGestureRecognizer.Direction.left, .right] {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swiped))
            swipe.direction = direction
            collectionView.addGestureRecognizer(swipe)
        }
        hold.minimumPressDuration = 0.18
        // A slow tap is still a tap.
        hold.cancelsTouchesInView = false
        hold.delegate = self
        hold.addTarget(self, action: #selector(pressed))
        collectionView.addGestureRecognizer(hold)
        layout.section = { [weak self] index in
            guard let self else { return (false, []) }
            let now = source.snapshot()
            guard now.sectionIdentifiers.indices.contains(index) else { return (false, []) }
            let section = now.sectionIdentifiers[index]
            return (section != Self.loose, now.itemIdentifiers(inSection: section).map { if case .pair = $0 { return true }; return false })
        }
        let card = UICollectionView.CellRegistration<CardCell, StripEntry> { [weak self] cell, _, entry in self?.fill(cell, entry) }
        source = UICollectionViewDiffableDataSource(collectionView: collectionView) { view, path, entry in view.dequeueConfiguredReusableCell(using: card, for: path, item: entry) }
        let name = UICollectionView.SupplementaryRegistration<GroupHeader>(elementKind: UICollectionView.elementKindSectionHeader) { [weak self] view, _, path in
            guard let self, let group = group(of: path.section) else { return }
            view.show(group, content.model, content.menus)
        }
        source.supplementaryViewProvider = { view, _, path in view.dequeueConfiguredReusableSupplementary(using: name, for: path) }
        show(content)
        // The shown tab is in sight from the start.
        DispatchQueue.main.async { [weak self] in
            guard let self, let current = content.model.current, let entry = source.snapshot().itemIdentifiers.first(where: { self.members($0).contains { $0 === current } }), let path = source.indexPath(for: entry) else { return }
            collectionView.layoutIfNeeded()
            collectionView.scrollToItem(at: path, at: .centeredVertically, animated: false)
        }
    }

    @objc private func swiped(_ swipe: UISwipeGestureRecognizer) { if held == nil { content.change((swipe.direction == .left) != collectionView.readsFromRight) } }

    private func group(of section: Int) -> TabGroup? {
        let sections = source.snapshot().sectionIdentifiers
        guard sections.indices.contains(section), sections[section] != Self.loose else { return nil }
        if sections[section] == TabGroup.apps { return Self.apps }
        return content.model.groups.first { $0.id == sections[section] }
    }

    private func members(_ entry: StripEntry) -> [Tab] {
        switch entry {
        case .tab(let id): [tabs[id]].compactMap { $0 }
        case .pair(let left, let right): [tabs[left], tabs[right]].compactMap { $0 }
        default: []
        }
    }

    func show(_ new: TabCollection) {
        content = new
        guard source != nil, held == nil else { return }
        let model = new.model
        tabs = Dictionary(uniqueKeysWithValues: model.tabs.map { ($0.id, $0) })
        var next = NSDiffableDataSourceSnapshot<Int, StripEntry>()
        if new.search.isEmpty {
            for run in model.sections(private: new.isPrivate) {
                let section = run.group?.id ?? Self.loose
                if next.indexOfSection(section) == nil { next.appendSections([section]) }
                if run.group?.collapsed != true { next.appendItems(StripEntry.of(run.tabs), toSection: section) }
            }
            if !new.isPrivate, new.chosen == nil, !model.appTabs.isEmpty {
                next.appendSections([TabGroup.apps])
                next.appendItems(model.appTabs.map { .tab($0.id) })
            }
        } else {
            next.appendSections([Self.loose])
            next.appendItems(model.tabs(private: new.isPrivate).filter { $0.name.localizedCaseInsensitiveContains(new.search) || $0.address.localizedCaseInsensitiveContains(new.search) }.map { .tab($0.id) })
        }
        let old = source.snapshot()
        if old.itemIdentifiers != next.itemIdentifiers || old.sectionIdentifiers != next.sectionIdentifiers || old.sectionIdentifiers.contains(where: { old.numberOfItems(inSection: $0) != next.numberOfItems(inSection: $0) }) {
            source.apply(next, animatingDifferences: old.numberOfSections > 0 && view.window != nil)
        }
        for path in collectionView.indexPathsForVisibleItems { if let cell = collectionView.cellForItem(at: path) as? CardCell, let entry = source.itemIdentifier(for: path) { fill(cell, entry) } }
        for path in collectionView.indexPathsForVisibleSupplementaryElements(ofKind: UICollectionView.elementKindSectionHeader) {
            if let view = collectionView.supplementaryView(forElementKind: UICollectionView.elementKindSectionHeader, at: path) as? GroupHeader, let group = group(of: path.section) { view.show(group, model, new.menus) }
        }
    }

    private func fill(_ cell: CardCell, _ entry: StripEntry) {
        let content = content, members = members(entry)
        cell.contentConfiguration = UIHostingConfiguration { TabCard(model: content.model, tabs: members, chosen: content.chosen) }.margins(.all, 0)
        cell.isHidden = entry == held?.entry
    }

    private var lastWidth = 0.0
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if view.bounds.width != lastWidth { lastWidth = view.bounds.width; layout.invalidateLayout() }
    }

    override func viewSafeAreaInsetsDidChange() { super.viewSafeAreaInsetsDidChange(); layout.invalidateLayout() }

    // MARK: Taps and menus

    /// Of a pair the half that the finger is on.
    private func tab(at path: IndexPath, _ point: CGPoint? = nil) -> Tab? {
        guard let entry = source.itemIdentifier(for: path) else { return nil }
        let members = members(entry)
        guard members.count == 2, let cell = collectionView.cellForItem(at: path) as? CardCell else { return members.first }
        return members[(point.map { $0.x > cell.frame.midX } ?? cell.lastTouchWasRight) ? 1 : 0]
    }

    override func collectionView(_ view: UICollectionView, didSelectItemAt path: IndexPath) {
        view.deselectItem(at: path, animated: false)
        if held == nil, let tab = tab(at: path) { content.tap(tab) }
    }

    override func collectionView(_ view: UICollectionView, contextMenuConfigurationForItemsAt paths: [IndexPath], point: CGPoint) -> UIContextMenuConfiguration? {
        guard content.chosen == nil, held == nil, let tab = paths.first.flatMap({ self.tab(at: $0, point) }), tab.app == nil else { return nil }
        return UIContextMenuConfiguration(identifier: nil) { nil } actionProvider: { [content] _ in content.menus.menu(for: tab) }
    }

    private func preview(_ path: IndexPath) -> UITargetedPreview? {
        guard let cell = collectionView.cellForItem(at: path), cell.window != nil else { return nil }
        let shape = UIPreviewParameters()
        shape.backgroundColor = .clear
        shape.visiblePath = UIBezierPath(roundedRect: cell.contentView.bounds, cornerRadius: TabCard.corner)
        return UITargetedPreview(view: cell.contentView, parameters: shape)
    }

    override func collectionView(_ view: UICollectionView, contextMenuConfiguration: UIContextMenuConfiguration, highlightPreviewForItemAt path: IndexPath) -> UITargetedPreview? { preview(path) }
    override func collectionView(_ view: UICollectionView, contextMenuConfiguration: UIContextMenuConfiguration, dismissalPreviewForItemAt path: IndexPath) -> UITargetedPreview? { preview(path) }

    // MARK: Moving

    /// A card under the finger: a picture of it follows, and the others make room as they will stand later.
    private struct Held {
        let entry: StripEntry, picture: UIView
        /// From the finger to the middle of the card.
        let offset: CGPoint
        var lastPlace: CGPoint
    }
    private var held: Held?
    /// The card is on its way from the finger to its place.
    private var landing = false
    private let hold = UILongPressGestureRecognizer()
    private var began = CGPoint.zero
    private var scrolling: CADisplayLink?
    /// The system moves the card, after the menu was open.
    private var dragging = false, dragged: StripEntry?

    // The menu waits for a finger that stays where it is; scrolling and swiping need one that moves at once.
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { gesture === hold && other !== collectionView.panGestureRecognizer && !(other is UISwipeGestureRecognizer) }
    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool { gesture !== hold || (content.chosen == nil && content.search.isEmpty && collectionView.indexPathForItem(at: gesture.location(in: collectionView)) != nil) }

    @objc private func pressed(_ press: UILongPressGestureRecognizer) {
        let point = press.location(in: collectionView)
        switch press.state {
        case .began: began = point
        case _ where landing || dragging: break
        case .changed:
            if held == nil, hypot(point.x - began.x, point.y - began.y) > 8 { lift() }
            follow(point)
        case .ended: letGo(keep: true)
        default: letGo(keep: false)
        }
    }

    private func lift() {
        guard let path = collectionView.indexPathForItem(at: began), let entry = source.itemIdentifier(for: path), members(entry).first?.app == nil, let cell = collectionView.cellForItem(at: path), let picture = cell.snapshotView(afterScreenUpdates: false) else { return }
        picture.center = cell.center
        picture.layer.zPosition = 100
        picture.layer.shadowOpacity = 0.3
        picture.layer.shadowRadius = 14
        picture.layer.shadowOffset = CGSize(width: 0, height: 6)
        picture.layer.shadowPath = UIBezierPath(roundedRect: picture.bounds, cornerRadius: TabCard.corner).cgPath
        collectionView.addSubview(picture)
        held = Held(entry: entry, picture: picture, offset: CGPoint(x: cell.center.x - began.x, y: cell.center.y - began.y), lastPlace: began)
        cell.isHidden = true
        makeWayOut()
        UIView.animate(withDuration: 0.15) { picture.transform = CGAffineTransform(scaleX: 1.04, y: 1.04) }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        scrolling = CADisplayLink(target: self, selector: #selector(scroll))
        scrolling?.add(to: .main, forMode: .common)
    }

    /// Above the groups there is always a way out of them.
    private func makeWayOut() {
        var now = source.snapshot()
        guard let first = now.sectionIdentifiers.first, !now.sectionIdentifiers.contains(Self.loose) else { return }
        now.insertSections([Self.loose], beforeSection: first)
        source.apply(now, animatingDifferences: true)
    }

    private func follow(_ point: CGPoint) {
        guard let held else { return }
        held.picture.center = CGPoint(x: point.x + held.offset.x, y: point.y + held.offset.y)
        guard hypot(point.x - held.lastPlace.x, point.y - held.lastPlace.y) > 6 else { return }
        self.held?.lastPlace = point
        var now = source.snapshot()
        guard let path = layout.place(at: point), let old = source.indexPath(for: held.entry), now.sectionIdentifiers.indices.contains(path.section), group(of: path.section)?.collapsed != true, now.sectionIdentifiers[path.section] != TabGroup.apps else { return }
        let section = now.sectionIdentifiers[path.section], row = now.itemIdentifiers(inSection: section)
        guard path.section != old.section || (path.item != old.item && path.item != old.item + 1) else { return }
        now.deleteItems([held.entry])
        if path.item < row.count { now.insertItems([held.entry], beforeItem: row[path.item]) } else { now.appendItems([held.entry], toSection: section) }
        source.apply(now, animatingDifferences: true)
    }

    /// Near the upper or the lower edge the cards move along, faster the nearer the finger is.
    @objc private func scroll(_ link: CADisplayLink) {
        guard held != nil else { return }
        let view: UICollectionView = collectionView, y = hold.location(in: view).y - view.bounds.minY, edge = 90.0
        let top = view.adjustedContentInset.top, low = view.bounds.height - view.adjustedContentInset.bottom
        let part = y < top + edge ? max(-1, (y - top - edge) / edge) : y > low - edge ? min(1, (y - low + edge) / edge) : 0
        let least = -top, most = max(least, view.contentSize.height - low)
        let next = min(max(view.contentOffset.y + part * 900 * (link.targetTimestamp - link.timestamp), least), most)
        guard part != 0, next != view.contentOffset.y else { return }
        view.contentOffset.y = next
        follow(hold.location(in: view))
    }

    func collectionView(_ view: UICollectionView, itemsForBeginning session: any UIDragSession, at path: IndexPath) -> [UIDragItem] {
        guard content.chosen == nil, content.search.isEmpty, held == nil, let entry = source.itemIdentifier(for: path), members(entry).first?.app == nil else { return [] }
        let items = TabDrag(members(entry)).items
        dragged = entry
        return items
    }

    func collectionView(_ view: UICollectionView, dragPreviewParametersForItemAt path: IndexPath) -> UIDragPreviewParameters? {
        guard let cell = view.cellForItem(at: path) else { return nil }
        let shape = UIDragPreviewParameters()
        shape.visiblePath = UIBezierPath(roundedRect: cell.contentView.bounds, cornerRadius: TabCard.corner)
        return shape
    }

    func collectionView(_ view: UICollectionView, dragSessionWillBegin session: any UIDragSession) {
        guard let entry = dragged, held == nil, let path = source.indexPath(for: entry) else { return }
        dragging = true
        // The system shows the picture; the place of the card stays free.
        held = Held(entry: entry, picture: UIView(), offset: .zero, lastPlace: session.location(in: view))
        view.cellForItem(at: path)?.isHidden = true
        makeWayOut()
    }

    func collectionView(_ view: UICollectionView, dragSessionDidEnd session: any UIDragSession) {
        letGo(keep: false)
        dragging = false
    }

    func collectionView(_ view: UICollectionView, canHandle session: any UIDropSession) -> Bool { dragging && TabDrag.of(session) != nil }

    func collectionView(_ view: UICollectionView, dropSessionDidUpdate session: any UIDropSession, withDestinationIndexPath path: IndexPath?) -> UICollectionViewDropProposal {
        follow(session.location(in: view))
        return UICollectionViewDropProposal(operation: .move)
    }

    func collectionView(_ view: UICollectionView, performDropWith coordinator: any UICollectionViewDropCoordinator) {
        if let held, let path = source.indexPath(for: held.entry), let item = coordinator.items.first { coordinator.drop(item.dragItem, toItemAt: path) }
        letGo(keep: true)
    }

    /// A move that was interrupted changes nothing.
    private func letGo(keep: Bool) {
        guard let held, !landing else { return }
        landing = true
        scrolling?.invalidate()
        scrolling = nil
        let entry = held.entry, end = source.indexPath(for: entry).flatMap { layout.layoutAttributesForItem(at: $0) }?.center ?? held.picture.center
        let now = source.snapshot(), moved = members(entry), model = content.model
        if keep, let section = now.sectionIdentifier(containingItem: entry), let index = now.itemIdentifiers(inSection: section).firstIndex(of: entry), !moved.isEmpty {
            let row = now.itemIdentifiers(inSection: section)
            model.place(moved, in: section == Self.loose ? nil : section, after: index > 0 ? members(row[index - 1]).last : nil, before: index + 1 < row.count ? members(row[index + 1]).first : nil)
        }
        UIView.animate(withDuration: 0.22, delay: 0, options: .curveEaseOut) {
            held.picture.transform = .identity
            held.picture.center = end
            held.picture.layer.shadowOpacity = 0
        } completion: { [self] _ in
            self.held = nil
            landing = false
            show(content)
            // Everything stands in the order of the model from here on, whatever happened meanwhile.
            for cell in collectionView.visibleCells { cell.isHidden = false }
            held.picture.removeFromSuperview()
        }
    }
}

/// Knows which half of a pair was touched.
private final class CardCell: UICollectionViewCell {
    private(set) var lastTouchWasRight = false
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        if hit != nil { lastTouchWasRight = point.x > bounds.midX }
        return hit
    }
    override func prepareForReuse() { super.prepareForReuse(); isHidden = false }
}

private final class GroupHeader: UICollectionReusableView, UIContextMenuInteractionDelegate {
    private let label = GroupLabel()
    private var group: TabGroup?, menus: TabMenus?, model: Model?

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(label)
        label.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        label.addInteraction(UIContextMenuInteraction(delegate: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ group: TabGroup, _ model: Model, _ menus: TabMenus) {
        self.group = group
        self.model = model
        self.menus = menus
        label.show(group, count: model.tabs(of: group).count)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let group, let model else { return }
        label.frame = CGRect(x: 16 + safeAreaInsets.left, y: 8, width: GroupLabel.width(group, model.tabs(of: group).count), height: GroupLabel.height)
        mirror(label)
    }

    @objc private func tapped() { if let group { model?.fold(group) } }

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard let group, let menus, group.id != TabGroup.apps else { return nil }
        return UIContextMenuConfiguration(identifier: nil) { nil } actionProvider: { _ in menus.menu(for: group) }
    }
}

/// One tab, or two that share the window: these are one card with a line in the middle.
private struct TabCard: View {
    static let head = 38.0, corner = 18.0
    let model: Model
    let tabs: [Tab]
    /// Nil while tabs are not being chosen.
    let chosen: Set<UUID>?
    var body: some View {
        let color = tabs.first.flatMap(model.group)?.tint, shape = RoundedRectangle(cornerRadius: Self.corner, style: .continuous), selected = tabs.contains { $0 === model.current }
        HStack(spacing: 1) { ForEach(tabs) { TabFace(model: model, tab: $0, chosen: chosen.map { [id = $0.id] in $0.contains(id) }) } }
            .background(Color(.separator))
            .clipShape(shape)
            .overlay { shape.strokeBorder(selected ? AnyShapeStyle(color ?? .accentColor) : color.map { AnyShapeStyle($0.opacity(0.5)) } ?? AnyShapeStyle(Color(.separator)), lineWidth: selected ? 3 : color == nil ? 0.5 : 2) }
            .contentShape(shape)
    }
}

/// Name and picture of a tab.
private struct TabFace: View {
    let model: Model
    @ObservedObject var tab: Tab
    let chosen: Bool?
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Icon(image: tab.icon, name: tab.iconName, size: 20)
                Text(tab.name).font(.footnote.weight(.medium)).lineLimit(1)
                Spacer(minLength: 0)
                TabSound(tab: tab)
                if let chosen {
                    Image(systemName: chosen ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(chosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)).frame(width: 36, height: 32)
                } else if tab.pinned { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.secondary).frame(width: 32, height: 32) } else {
                    Button(L("Close Tab"), systemImage: "xmark") { model.close(tab) }
                        .labelStyle(.iconOnly).font(.footnote.weight(.medium)).foregroundStyle(.secondary).frame(width: 44, height: TabCard.head).contentShape(.rect).buttonStyle(.plain)
                }
            }
            .padding(.leading, 10)
            .frame(height: TabCard.head)
            Color(.secondarySystemBackground)
                .overlay(alignment: .top) { if let picture = tab.picture { Image(uiImage: picture).resizable().scaledToFill() } }
                .clipped()
                // In the middle of the whole card, which has one colour then.
                .overlay { if tab.picture == nil { Icon(image: tab.icon, name: tab.iconName, size: 44).offset(y: -TabCard.head / 2) } }
                .opacity(chosen == false ? 0.6 : 1)
        }
        .background(Color(tab.picture == nil ? .secondarySystemBackground : .tertiarySystemBackground))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tab.name)
        .accessibilityAddTraits(tab === model.current || chosen == true ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(named: L("Close Tab")) { model.close(tab) }
        .accessibilityAction(named: L(tab.pinned ? "Unpin" : "Pin")) { model.pin(tab, !tab.pinned) }
    }
}
