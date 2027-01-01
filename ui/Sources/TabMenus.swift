import UIKit

/// What a long press on a tab or on the name of a group offers, in the strip and in the overview.
struct TabMenus {
    let model: Model
    /// Shows the question for the name of a group.
    let present: (UIViewController) -> Void

    private func item(_ name: String, _ symbol: String, danger: Bool = false, _ action: @escaping () -> Void) -> UIAction {
        UIAction(title: L(name), image: UIImage(systemName: symbol), attributes: danger ? .destructive : []) { _ in action() }
    }

    private func section(_ items: [UIMenuElement]) -> UIMenu { UIMenu(options: .displayInline, children: items) }

    func menu(for tab: Tab) -> UIMenu {
        var first = [item("Duplicate", "plus.square.on.square") { model.duplicate(tab) }]
        if tab.partner != nil {
            first.append(item("Swap Sides", "rectangle.2.swap") { model.select(tab); model.swapHalves() })
            first.append(item("End Split View", "rectangle") { model.endSplit(keeping: tab) })
        } else if model.fitsTwo, let current = model.current, tab !== current {
            first.append(item("Show Beside", "rectangle.split.2x1") { model.showBeside(tab) })
        }
        if !tab.isPrivate { first.append(item(tab.pinned ? "Unpin" : "Pin", tab.pinned ? "pin.slash" : "pin") { model.pin(tab, !tab.pinned) }) }
        if tab.canMute { first.append(item(tab.muted ? "Unmute" : "Mute", tab.muted ? "speaker.wave.2" : "speaker.slash") { tab.setMuted(!tab.muted) }) }
        if !tab.isPrivate, !tab.address.isEmpty { first.append(item("Add to Reading List", "eyeglasses") { model.addReading(tab.name, tab.address) }) }
        if !tab.address.isEmpty { first.append(item("Copy Link", "link") { UIPasteboard.general.url = URL(string: tab.address) }) }

        let groups = model.groups.filter { $0.id != tab.group && $0.isPrivate == tab.isPrivate }.map { group in
            UIAction(title: group.shownTitle, image: TabGroup.dot(group.tint)) { _ in model.put([tab], in: group.id) }
        }
        var second: [UIMenuElement] = [UIMenu(title: L("Add to Group"), image: UIImage(systemName: "rectangle.3.group"), children: [item("New Group", "plus") { newGroup([tab]) }] + groups)]
        if tab.group != nil { second.append(item("Remove from Group", "rectangle.badge.minus") { model.put([tab], in: nil) }) }
        return UIMenu(children: [
            section(first), section(second),
            section([item("Close Other Tabs", "xmark.square", danger: true) { model.closeOthers(than: tab) }, item("Close Tab", "xmark", danger: true) { model.close(tab) }]),
        ])
    }

    func menu(for group: TabGroup) -> UIMenu {
        let colors = TabGroup.colors.map { color, tint in
            UIAction(title: L(color.capitalized), image: TabGroup.dot(tint, chosen: color == group.color)) { _ in model.change(group) { $0.color = color } }
        }
        return UIMenu(children: [
            item("Rename", "pencil") { rename(group) },
            UIMenu(title: L("Color"), image: UIImage(systemName: "paintpalette"), children: colors),
            item("New Tab in Group", "plus") { model.openTab(in: group) },
            item("Ungroup", "rectangle.3.group") { model.put(model.tabs(of: group), in: nil) },
            section([item("Close Group", "xmark", danger: true) { model.tabs(of: group).forEach(model.close) }]),
        ])
    }

    /// Asks for its name right away; without one it keeps only its colour.
    func newGroup(_ tabs: [Tab]) {
        let id = model.makeGroup(isPrivate: tabs.first?.isPrivate == true)
        model.put(tabs, in: id)
        if let group = model.groups.first(where: { $0.id == id }) { rename(group) }
    }

    private func rename(_ group: TabGroup) {
        let question = UIAlertController(title: L("Group Name"), message: nil, preferredStyle: .alert)
        question.addTextField { $0.text = group.title; $0.placeholder = L("Name"); $0.clearButtonMode = .always }
        question.addAction(UIAlertAction(title: L("Cancel"), style: .cancel))
        question.addAction(UIAlertAction(title: L("Save"), style: .default) { [weak question] _ in model.change(group) { $0.title = question?.textFields?.first?.text ?? "" } })
        present(question)
    }
}

/// Tabs under the finger, on their way to another place, to the page or to another app.
final class TabDrag {
    let tabs: [Tab]
    /// The name of a group was taken, and all of its tabs with it.
    let group: Int?
    /// A link of a page: it becomes a tab when it is dropped.
    let link: URL?
    let isPrivate: Bool
    init(_ tabs: [Tab], group: Int? = nil) { self.tabs = tabs; self.group = group; link = nil; isPrivate = tabs.first?.isPrivate == true }
    init(link: URL, isPrivate: Bool) { tabs = []; group = nil; self.link = link; self.isPrivate = isPrivate }

    /// The tabs to put where they were dropped.
    func taken(by model: Model) -> [Tab] { link.map { [model.add($0.absoluteString, isPrivate: isPrivate, shown: false)] } ?? tabs }

    /// Other apps get the link; only this one sees the tabs.
    var items: [UIDragItem] {
        let provider = (link ?? tabs.first.flatMap { URL(string: $0.address) }).map { NSItemProvider(object: $0 as NSURL) } ?? NSItemProvider(object: "" as NSString)
        let item = UIDragItem(itemProvider: provider)
        item.localObject = self
        return [item]
    }

    static func of(_ session: (any UIDropSession)?) -> TabDrag? { session?.localDragSession?.items.first?.localObject as? TabDrag }
}

/// The icon of a website, or the first letter of its name, for places that are redrawn often.
final class IconView: UIView {
    private let picture = UIImageView(), letter = UILabel()
    private weak var shown: UIImage?
    /// In the colour of the light or the dark side.
    private static let mark = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).image { context in
        context.cgContext.addPath(Mark().path(in: CGRect(x: 2, y: 2, width: 36, height: 36)).cgPath)
        context.cgContext.fillPath()
    }.withRenderingMode(.alwaysTemplate)

    override init(frame: CGRect) {
        super.init(frame: frame)
        picture.contentMode = .scaleAspectFit
        letter.textAlignment = .center
        clipsToBounds = true
        isUserInteractionEnabled = false
        addSubview(picture)
        addSubview(letter)
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ image: UIImage?, name: String) {
        let first = name.first.map { String($0).uppercased() } ?? "•", image = name == Icons.own ? Self.mark : image
        if let image, image === Self.mark {
            shown = nil
            picture.image = image
            picture.tintColor = .solenLine
            letter.isHidden = true
            backgroundColor = .clear
        } else if let image, !Icons.look(of: image).faint {
            guard shown !== image else { return }
            let look = Icons.look(of: image)
            shown = image
            picture.image = image
            letter.isHidden = true
            backgroundColor = look.fills ? .clear : look.light < 0.3 ? .white : look.light > 0.9 ? UIColor(white: 0.35, alpha: 1) : .clear
        } else {
            shown = nil
            picture.image = nil
            letter.isHidden = false
            letter.text = first
            backgroundColor = .tintColor.withAlphaComponent(0.18)
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let dark = shown.map { let look = Icons.look(of: $0); return !look.fills && look.light < 0.3 } ?? false
        picture.frame = dark ? bounds.insetBy(dx: bounds.width * 0.1, dy: bounds.height * 0.1) : bounds
        letter.frame = bounds
        letter.font = .systemFont(ofSize: bounds.height * 0.55, weight: .semibold)
        layer.cornerRadius = bounds.height / 4
        layer.cornerCurve = .continuous
    }
}

/// The coloured name in front of the tabs of a group. A tap folds them.
final class GroupLabel: UIView {
    private let dot = UIView(), label = UILabel()
    static let height = 28.0

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.font = Self.font
        label.adjustsFontForContentSizeCategory = true
        dot.layer.cornerRadius = 5
        layer.cornerRadius = Self.height / 2
        layer.cornerCurve = .continuous
        addSubview(dot)
        addSubview(label)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    required init?(coder: NSCoder) { fatalError() }
    private static var font: UIFont { .systemFont(ofSize: UIFont.preferredFont(forTextStyle: .footnote).pointSize, weight: .semibold) }
    private static func text(_ group: TabGroup, _ count: Int) -> String { [group.title, group.collapsed ? "\(count)" : ""].filter { !$0.isEmpty }.joined(separator: "  ") }
    static func width(_ group: TabGroup, _ count: Int) -> CGFloat {
        let text = text(group, count) as NSString
        return 20 + (group.title.isEmpty ? 10 : 0) + (text.length == 0 ? 0 : (group.title.isEmpty ? 6 : 0) + min(text.size(withAttributes: [.font: font]).width.rounded(.up), 200))
    }

    func show(_ group: TabGroup, count: Int) {
        let tint = UIColor(group.tint), front = group.collapsed ? .white : tint
        backgroundColor = tint.withAlphaComponent(group.collapsed ? 0.85 : 0.2)
        label.text = Self.text(group, count)
        label.textColor = front
        dot.backgroundColor = front
        dot.isHidden = !group.title.isEmpty
        accessibilityLabel = L("Group") + " " + group.title
        accessibilityValue = "\(count)"
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        dot.frame = CGRect(x: 10, y: bounds.midY - 5, width: 10, height: 10)
        let left = dot.isHidden ? 10.0 : 26
        label.frame = CGRect(x: left, y: 0, width: max(0, bounds.width - left - 10), height: bounds.height)
    }
}
