import Combine
import UIKit

/// What stands in the strip. Two tabs that share the window are one.
enum StripEntry: Hashable {
    case badge, group(Int), tab(UUID), pair(UUID, UUID)

    /// Neighbouring tabs of one group, or without one.
    static func of(_ tabs: [Tab]) -> [StripEntry] {
        var seen = Set<UUID>()
        return tabs.compactMap { tab in
            guard seen.insert(tab.id).inserted else { return nil }
            guard let other = tab.partner else { return .tab(tab.id) }
            seen.insert(other.id)
            return tab.isRight ? .pair(other.id, tab.id) : .pair(tab.id, other.id)
        }
    }
}

/// In Arabic the tabs begin on the right.
private final class StripLayout: UICollectionViewFlowLayout {
    override var flipsHorizontallyInOppositeLayoutDirection: Bool { true }
}

/// The tabs above the address on iPad. They become narrower until they fill the strip; only then it can be scrolled. The button for
/// a new tab comes right after the last one.
final class TabStrip: UIView, UICollectionViewDelegateFlowLayout, UICollectionViewDragDelegate, UICollectionViewDropDelegate, UIDropInteractionDelegate {
    private let model: Model
    private let menus: TabMenus
    private let layout = StripLayout()
    private lazy var collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
    private let plus = UIButton(type: .system)
    private var source: UICollectionViewDiffableDataSource<Int, StripEntry>!
    private var entries: [StripEntry] = []
    private var tabs: [UUID: Tab] = [:]
    private var watching: AnyCancellable?
    private var waiting = false, dragging = false
    private weak var lastCurrent: Tab?
    private static let gap = 6.0, tabHeight = 34.0

    init(model: Model, present: @escaping (UIViewController) -> Void) {
        self.model = model
        menus = TabMenus(model: model, present: present)
        super.init(frame: .zero)
        layout.scrollDirection = .horizontal
        layout.minimumInteritemSpacing = 0
        layout.minimumLineSpacing = Self.gap
        layout.sectionInset = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 4)
        collection.backgroundColor = .clear
        collection.showsHorizontalScrollIndicator = false
        collection.scrollsToTop = false
        collection.clipsToBounds = true
        collection.delegate = self
        collection.dragDelegate = self
        collection.dropDelegate = self
        addInteraction(UIDropInteraction(delegate: self))
        collection.dragInteractionEnabled = true
        collection.reorderingCadence = .fast
        addSubview(collection)

        plus.setImage(UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .medium)), for: .normal)
        plus.tintColor = .label
        plus.accessibilityLabel = L("New Tab")
        plus.isPointerInteractionEnabled = true
        plus.addAction(UIAction { [model] _ in model.open("", isPrivate: model.isPrivate) }, for: .primaryActionTriggered)
        addSubview(plus)

        let tab = UICollectionView.CellRegistration<StripCell, StripEntry> { [weak self] cell, _, entry in self?.fill(cell, entry) }
        source = UICollectionViewDiffableDataSource(collectionView: collection) { view, path, entry in view.dequeueConfiguredReusableCell(using: tab, for: path, item: entry) }
        watching = model.objectWillChange.sink { [weak self] in self?.refreshSoon() }
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: Content

    /// The model tells before it changes, and often several times in a row.
    private func refreshSoon() {
        guard !waiting else { return }
        waiting = true
        DispatchQueue.main.async { [self] in
            waiting = false
            refresh()
        }
    }

    private func wanted() -> [StripEntry] {
        var all: [StripEntry] = model.isPrivate ? [.badge] : []
        for run in model.runs(private: model.isPrivate) {
            if let group = run.group { all.append(.group(group.id)) }
            guard run.group?.collapsed != true else { continue }
            all += StripEntry.of(run.tabs)
        }
        return all
    }

    private func refresh() {
        guard !dragging else { return }
        tabs = Dictionary(uniqueKeysWithValues: model.tabs.map { ($0.id, $0) })
        let new = wanted(), changed = new != entries, first = entries.isEmpty
        entries = new
        if changed {
            var snapshot = NSDiffableDataSourceSnapshot<Int, StripEntry>()
            snapshot.appendSections([0])
            snapshot.appendItems(new)
            source.apply(snapshot, animatingDifferences: !first && window != nil)
        }
        for path in collection.indexPathsForVisibleItems { if let cell = collection.cellForItem(at: path) as? StripCell, let entry = source.itemIdentifier(for: path) { fill(cell, entry) } }
        measure(animated: changed && !first)
        if lastCurrent !== model.current {
            lastCurrent = model.current
            showCurrent(animated: !first)
        }
    }

    private func fill(_ cell: StripCell, _ entry: StripEntry) {
        switch entry {
        case .badge: cell.showBadge(model)
        case .group(let id): if let group = model.groups.first(where: { $0.id == id }) { cell.show(group, count: model.tabs(of: group).count) }
        case .tab(let id): if let tab = tabs[id] { cell.show([tab], model) }
        case .pair(let left, let right): cell.show([left, right].compactMap { tabs[$0] }, model)
        }
    }

    private func showCurrent(animated: Bool) {
        guard let index = entries.firstIndex(where: { holds($0, model.current) }), bounds.width > 0 else { return }
        layoutIfNeeded()
        guard collection.contentSize.width > collection.bounds.width, let place = collection.layoutAttributesForItem(at: IndexPath(item: index, section: 0))?.frame else { return }
        collection.scrollRectToVisible(place.insetBy(dx: -40, dy: 0), animated: animated)
    }

    private func holds(_ entry: StripEntry, _ tab: Tab?) -> Bool {
        switch entry {
        case .tab(let id): id == tab?.id
        case .pair(let left, let right): left == tab?.id || right == tab?.id
        default: false
        }
    }

    // MARK: Sizes

    private var tabWidth = 200.0
    /// A link is held over the tabs: they make room for one more.
    private var visited = false { didSet { if visited != oldValue { measure(animated: true) } } }
    private var room: CGFloat { max(0, bounds.width - 44) }

    private func fixedWidth(_ entry: StripEntry) -> CGFloat? {
        switch entry {
        case .badge: StripCell.badgeWidth
        case .group(let id): model.groups.first { $0.id == id }.map { GroupLabel.width($0, model.tabs(of: $0).count) } ?? 40
        case .tab(let id): tabs[id]?.pinned == true ? 38 : nil
        case .pair: nil
        }
    }

    private func width(_ entry: StripEntry) -> CGFloat { fixedWidth(entry) ?? { if case .pair = entry { return tabWidth * 2 }; return tabWidth }() }

    private func measure(animated: Bool = false) {
        guard bounds.width > 0 else { return }
        let fixed = entries.reduce(CGFloat(0)) { $0 + (fixedWidth($1) ?? 0) }, gaps = CGFloat(max(0, entries.count - (visited ? 0 : 1))) * Self.gap + 16
        let units = entries.filter { fixedWidth($0) == nil }.reduce(visited ? 1 : 0) { sum, entry in if case .pair = entry { return sum + 2 }; return sum + 1 }
        tabWidth = units == 0 ? 0 : min(max((room - fixed - gaps) / CGFloat(units), 118), 210).rounded(.down)
        let content = entries.reduce(gaps + (visited ? tabWidth : 0)) { $0 + width($1) }, wide = min(content, room)
        let place = { [self] in
            layout.invalidateLayout()
            collection.frame = CGRect(x: 0, y: 0, width: wide, height: bounds.height)
            plus.frame = CGRect(x: wide, y: 0, width: 44, height: bounds.height)
            mirror(collection, plus)
            collection.layoutIfNeeded()
        }
        if animated, window != nil { UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState], animations: place) } else { place() }
    }

    private var lastSize = CGSize.zero
    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != lastSize else { return }
        lastSize = bounds.size
        measure()
        showCurrent(animated: false)
    }

    func collectionView(_ view: UICollectionView, layout: UICollectionViewLayout, sizeForItemAt path: IndexPath) -> CGSize {
        CGSize(width: source.itemIdentifier(for: path).map { self.width($0) } ?? tabWidth, height: Self.tabHeight)
    }

    // MARK: Taps and menus

    func collectionView(_ view: UICollectionView, didSelectItemAt path: IndexPath) {
        view.deselectItem(at: path, animated: false)
        guard let entry = source.itemIdentifier(for: path) else { return }
        switch entry {
        case .badge: break
        case .group(let id): if let group = model.groups.first(where: { $0.id == id }) { model.fold(group) }
        case .tab(let id): if let tab = tabs[id] { model.select(tab) }
        case .pair: if let tab = touched(entry, path) { model.select(tab) }
        }
    }

    /// Of a pair the half that the finger was on.
    private func touched(_ entry: StripEntry, _ path: IndexPath, at point: CGPoint? = nil) -> Tab? {
        switch entry {
        case .tab(let id): return tabs[id]
        case .pair(let left, let right):
            guard let cell = collection.cellForItem(at: path) as? StripCell else { return tabs[left] }
            return tabs[(point.map { $0.x > cell.frame.midX } ?? cell.lastTouchWasRight) ? right : left]
        default: return nil
        }
    }

    func collectionView(_ view: UICollectionView, contextMenuConfigurationForItemsAt paths: [IndexPath], point: CGPoint) -> UIContextMenuConfiguration? {
        guard let path = paths.first, let entry = source.itemIdentifier(for: path) else { return nil }
        if case .group(let id) = entry, let group = model.groups.first(where: { $0.id == id }) { return UIContextMenuConfiguration(identifier: path as NSIndexPath) { nil } actionProvider: { [menus] _ in menus.menu(for: group) } }
        guard let tab = touched(entry, path, at: point) else { return nil }
        return UIContextMenuConfiguration(identifier: path as NSIndexPath) { nil } actionProvider: { [menus] _ in menus.menu(for: tab) }
    }

    private func preview(_ path: IndexPath) -> UITargetedPreview? {
        guard let cell = collection.cellForItem(at: path) as? StripCell, cell.window != nil else { return nil }
        return UITargetedPreview(view: cell.contentView, parameters: cell.shape)
    }

    func collectionView(_ view: UICollectionView, contextMenuConfiguration: UIContextMenuConfiguration, highlightPreviewForItemAt path: IndexPath) -> UITargetedPreview? { preview(path) }
    func collectionView(_ view: UICollectionView, contextMenuConfiguration: UIContextMenuConfiguration, dismissalPreviewForItemAt path: IndexPath) -> UITargetedPreview? { preview(path) }

    // MARK: Moving

    func collectionView(_ view: UICollectionView, itemsForBeginning session: any UIDragSession, at path: IndexPath) -> [UIDragItem] {
        switch source.itemIdentifier(for: path) {
        case .tab(let id): return tabs[id].map { TabDrag([$0]).items } ?? []
        case .pair(let left, let right): return TabDrag([left, right].compactMap { tabs[$0] }).items
        case .group(let id): return model.groups.first { $0.id == id }.map { TabDrag(model.tabs(of: $0), group: id).items } ?? []
        default: return []
        }
    }

    func collectionView(_ view: UICollectionView, dragPreviewParametersForItemAt path: IndexPath) -> UIDragPreviewParameters? {
        guard let cell = view.cellForItem(at: path) as? StripCell else { return nil }
        let shape = UIDragPreviewParameters()
        shape.visiblePath = cell.shape.visiblePath
        return shape
    }

    func collectionView(_ view: UICollectionView, dragSessionWillBegin session: any UIDragSession) { dragging = true }
    func collectionView(_ view: UICollectionView, dragSessionDidEnd session: any UIDragSession) { dragging = false; refresh() }

    func collectionView(_ view: UICollectionView, canHandle session: any UIDropSession) -> Bool { TabDrag.of(session)?.isPrivate == model.isPrivate }

    func collectionView(_ view: UICollectionView, dropSessionDidEnter session: any UIDropSession) { visited = TabDrag.of(session)?.link != nil }
    func collectionView(_ view: UICollectionView, dropSessionDidExit session: any UIDropSession) { visited = false }
    func collectionView(_ view: UICollectionView, dropSessionDidEnd session: any UIDropSession) { visited = false }

    func collectionView(_ view: UICollectionView, dropSessionDidUpdate session: any UIDropSession, withDestinationIndexPath path: IndexPath?) -> UICollectionViewDropProposal {
        UICollectionViewDropProposal(operation: .move, intent: .insertAtDestinationIndexPath)
    }

    func collectionView(_ view: UICollectionView, performDropWith coordinator: any UICollectionViewDropCoordinator) {
        guard var drag = TabDrag.of(coordinator.session) else { return }
        // As in Chrome, a link that is dropped there is shown.
        let isNew = drag.link != nil
        if isNew { drag = TabDrag(drag.taken(by: model)) }
        defer { if isNew, let tab = drag.tabs.first { model.select(tab) } }
        let moved = Set(drag.tabs.map(\.id)), whole = drag.group.map(StripEntry.group)
        // The places that the view counts are those without the one under the finger; the tabs of a moved group are still there.
        let rest = entries.filter { entry in entry != whole && (whole != nil || !drag.tabs.contains { holds(entry, $0) }) }
        let place = min(coordinator.destinationIndexPath?.item ?? rest.count, rest.count)
        func stays(_ entry: StripEntry) -> Bool { entry != .badge && !drag.tabs.contains { holds(entry, $0) } }
        let left = rest[..<place].last(where: stays), right = rest[place...].first(where: stays)
        let before = edge(left, last: true, without: moved), after = edge(right, last: false, without: moved)
        var group = drag.group
        if whole == nil {
            let own = drag.tabs.first?.group
            // Between two tabs of a group, or right behind its name, it joins them. At their end only its own group keeps it.
            if case .group(let id) = left, model.groups.first(where: { $0.id == id })?.collapsed == false { group = id } else if let near = before?.group, near == after?.group || near == own { group = near }
        }
        dragging = false
        visited = false
        model.place(drag.tabs, in: group, after: before, before: after)
        refresh()
        if let item = coordinator.items.first, let index = entries.firstIndex(where: { $0 == whole || (whole == nil && holds($0, drag.tabs.first)) }) { coordinator.drop(item.dragItem, toItemAt: IndexPath(item: index, section: 0)) }
    }

    /// Beside the last tab, where the list of tabs ends: a link goes behind it.
    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: any UIDropSession) -> Bool { TabDrag.of(session).map { $0.link != nil && $0.isPrivate == model.isPrivate } == true }
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: any UIDropSession) -> UIDropProposal { UIDropProposal(operation: .move) }
    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: any UIDropSession) {
        if let tab = TabDrag.of(session)?.taken(by: model).first { model.select(tab) }
    }

    /// The tab at the end of an entry that lies next to the new place.
    private func edge(_ entry: StripEntry?, last: Bool, without moved: Set<UUID>) -> Tab? {
        switch entry {
        case .tab(let id): return tabs[id]
        case .pair(let one, let other):
            let both = model.tabs.filter { ($0.id == one || $0.id == other) }
            return last ? both.last : both.first
        case .group(let id):
            let all = model.tabs.filter { $0.group == id && !moved.contains($0.id) }
            // Behind the name of an open group comes its first tab, behind that of a folded one nothing of it.
            guard last, model.groups.first(where: { $0.id == id })?.collapsed == false else { return last ? all.last : all.first }
            return model.tabs.last { tab in !moved.contains(tab.id) && tab.isPrivate == model.isPrivate && model.tabs.firstIndex { $0 === tab }! < (model.tabs.firstIndex { $0.group == id } ?? 0) }
        default: return nil
        }
    }
}

/// One or two tabs, the name of a group or the sign of private mode.
final class StripCell: UICollectionViewCell {
    private let halves = [StripTab(), StripTab()]
    private let line = UIView()
    private lazy var group = GroupLabel()
    private lazy var badge: UIButton = {
        var look = UIButton.Configuration.gray()
        look.image = UIImage(systemName: "hand.raised.fill", withConfiguration: UIImage.SymbolConfiguration(textStyle: .footnote))
        look.cornerStyle = .capsule
        look.contentInsets = .zero
        look.baseForegroundColor = .label
        let button = UIButton(configuration: look)
        button.accessibilityLabel = L("Private")
        button.showsMenuAsPrimaryAction = true
        return button
    }()
    private var count = 0
    /// The circle and a gap that sets it apart from the tabs.
    static let badgeWidth = 44.0

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.layer.cornerCurve = .continuous
        contentView.clipsToBounds = true
        line.backgroundColor = .separator
        halves.forEach(contentView.addSubview)
        contentView.addSubview(line)
        isAccessibilityElement = false
    }

    required init?(coder: NSCoder) { fatalError() }

    private(set) var lastTouchWasRight = false
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        if hit != nil { lastTouchWasRight = point.x > bounds.midX }
        return hit
    }

    private func use(tabs: Int, group showsGroup: Bool = false, badge showsBadge: Bool = false) {
        count = tabs
        for (index, half) in halves.enumerated() { half.isHidden = index >= tabs }
        line.isHidden = tabs < 2
        if showsGroup || group.superview != nil { if group.superview == nil { contentView.addSubview(group) }; group.isHidden = !showsGroup }
        if showsBadge || badge.superview != nil { if badge.superview == nil { contentView.addSubview(badge) }; badge.isHidden = !showsBadge }
        if tabs == 0 { contentView.backgroundColor = .clear }
        setNeedsLayout()
    }

    func show(_ tabs: [Tab], _ model: Model) {
        use(tabs: tabs.count)
        let chosen = tabs.contains { $0 === model.current }, color = tabs.first.flatMap { model.group(of: $0) }.map { UIColor($0.tint) }
        for (half, tab) in zip(halves, tabs) { half.show(tab, chosen: chosen) { [weak tab] in if let tab { model.close(tab) } } }
        contentView.backgroundColor = chosen ? color?.withAlphaComponent(0.35) ?? .secondarySystemFill : color?.withAlphaComponent(0.12) ?? (tabs.count > 1 ? .quaternarySystemFill : .clear)
    }

    func show(_ one: TabGroup, count: Int) { use(tabs: 0, group: true); group.show(one, count: count) }

    func showBadge(_ model: Model) {
        use(tabs: 0, badge: true)
        badge.menu = UIMenu(children: [
            UIAction(title: L("Leave Private Mode"), image: UIImage(systemName: "arrow.uturn.backward")) { _ in model.enter(private: false) },
            UIAction(title: L("Close All Private Tabs"), image: UIImage(systemName: "xmark"), attributes: .destructive) { _ in model.closeAll(private: true) },
        ])
    }

    var shape: UIPreviewParameters {
        let shape = UIPreviewParameters()
        let low = !group.isHidden && group.superview != nil
        shape.visiblePath = UIBezierPath(roundedRect: low ? group.frame : contentView.bounds, cornerRadius: (low ? GroupLabel.height : bounds.height) / 2)
        shape.backgroundColor = .secondarySystemBackground
        return shape
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let box = contentView.bounds
        contentView.layer.cornerRadius = box.height / 2
        let width = count > 1 ? box.width / 2 : box.width
        for (index, half) in halves.enumerated() where index < count { half.frame = CGRect(x: CGFloat(index) * width, y: 0, width: width, height: box.height) }
        line.frame = CGRect(x: box.midX - 0.5, y: 8, width: 1, height: box.height - 16)
        if group.superview != nil { group.frame = CGRect(x: 0, y: (box.height - GroupLabel.height) / 2, width: box.width, height: GroupLabel.height) }
        if badge.superview != nil { badge.frame = CGRect(x: 0, y: 0, width: box.height, height: box.height) }
    }
}

/// Icon, name and close button of a tab.
final class StripTab: UIView {
    private let icon = IconView(), name = UILabel(), sound = UIImageView(), close = UIButton(type: .system)
    private var watching: AnyCancellable?
    private weak var tab: Tab?
    private var onClose: () -> Void = {}, chosen = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        name.adjustsFontForContentSizeCategory = true
        sound.preferredSymbolConfiguration = .init(textStyle: .caption2)
        sound.contentMode = .center
        close.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(textStyle: .caption2, scale: .medium)), for: .normal)
        close.tintColor = .secondaryLabel
        close.accessibilityLabel = L("Close Tab")
        close.isPointerInteractionEnabled = true
        close.addAction(UIAction { [weak self] _ in self?.onClose() }, for: .primaryActionTriggered)
        for view in [icon, name, sound, close] { addSubview(view) }
        isAccessibilityElement = false
        name.isAccessibilityElement = true
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ tab: Tab, chosen: Bool, close: @escaping () -> Void) {
        onClose = close
        self.chosen = chosen
        if tab !== self.tab {
            self.tab = tab
            watching = tab.objectWillChange.sink { [weak self] in self?.refreshSoon() }
        }
        refresh()
    }

    private var waiting = false
    private func refreshSoon() {
        guard !waiting else { return }
        waiting = true
        DispatchQueue.main.async { [weak self] in
            self?.waiting = false
            self?.refresh()
        }
    }

    private func refresh() {
        guard let tab else { return }
        icon.show(tab.icon, name: tab.iconName)
        if name.text != tab.name { name.text = tab.name }
        name.font = .systemFont(ofSize: UIFont.preferredFont(forTextStyle: .footnote).pointSize, weight: chosen ? .medium : .regular)
        name.textColor = chosen ? .label : .secondaryLabel
        name.accessibilityTraits = chosen ? [.button, .selected] : .button
        let symbol = tab.recorded ? "record.circle" : tab.muted ? "speaker.slash.fill" : tab.audible ? "speaker.wave.2.fill" : nil
        sound.image = symbol.flatMap { UIImage(systemName: $0) }
        sound.tintColor = tab.recorded ? .systemRed : .secondaryLabel
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let small = tab?.pinned == true
        name.isHidden = small
        close.isHidden = small
        sound.isHidden = small || sound.image == nil
        icon.frame = CGRect(x: small ? bounds.midX - 9 : 10, y: bounds.midY - 9, width: 18, height: 18)
        guard !small else { return }
        close.frame = CGRect(x: bounds.maxX - 34, y: 0, width: 32, height: bounds.height)
        let right = sound.isHidden ? close.frame.minX : close.frame.minX - 18
        sound.frame = CGRect(x: right, y: 0, width: 18, height: bounds.height)
        name.frame = CGRect(x: 36, y: 0, width: max(0, right - 38), height: bounds.height)
        mirror(icon, close, sound, name)
    }
}
