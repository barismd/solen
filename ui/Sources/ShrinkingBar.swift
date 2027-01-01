import UIKit

/// iPhone: what is left of the bar while a page is read, the website's icon and name. A tap brings the bar back.
final class SmallBar: UIControl {
    static let height = 40.0
    private let icon = IconView(), label = UILabel(), glass = UIVisualEffectView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        // Any page can lie below it, so the glass gets a ground of its own.
        let look = UIGlassEffect(style: .regular)
        look.tintColor = UIColor.systemBackground.withAlphaComponent(0.7)
        glass.effect = look
        glass.cornerConfiguration = .capsule()
        glass.isUserInteractionEnabled = false
        glass.frame = bounds
        glass.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(glass)
        label.font = .systemFont(ofSize: 15, weight: .medium)
        glass.contentView.addSubview(icon)
        glass.contentView.addSubview(label)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityHint = L("Shows the address bar")
        addInteraction(UIPointerInteraction())
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ tab: Tab) {
        icon.show(tab.icon, name: tab.iconName)
        guard label.text != tab.host else { return }
        label.text = tab.host
        accessibilityLabel = tab.host
        superview?.setNeedsLayout()
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize { CGSize(width: min(size.width, 14 + 22 + 9 + label.intrinsicContentSize.width.rounded(.up) + 18), height: Self.height) }

    override func layoutSubviews() {
        super.layoutSubviews()
        icon.frame = CGRect(x: 14, y: bounds.midY - 11, width: 22, height: 22)
        label.frame = CGRect(x: 45, y: 0, width: max(0, bounds.width - 45 - 18), height: bounds.height)
    }

    override func accessibilityActivate() -> Bool { sendActions(for: .touchUpInside); return true }

    override var isHighlighted: Bool { didSet { UIView.animate(withDuration: 0.15) { self.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.95, y: 0.95) : .identity } } }
}

/// iPad: what is left of tabs and address while a page is read. As high as the line with the clock, over the whole width, so that
/// nothing of the page lies under it. What shows through its glass is the upper edge of the page. A tap brings the bars back.
final class SlimBar: UIControl {
    private let glass = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial)), icon = IconView(), lock = UIImageView(), label = UILabel(), line = UIView()
    /// A live copy of the page, upside down like in a mirror. The system draws it without the app.
    private let mirror: UIView? = (NSClassFromString("_UIPortalView") as? UIView.Type)?.init()
    private weak var page: UIView?

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        backgroundColor = .systemBackground
        if let mirror {
            mirror.isUserInteractionEnabled = false
            addSubview(mirror)
        }
        glass.isUserInteractionEnabled = false
        addSubview(glass)
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        lock.preferredSymbolConfiguration = .init(pointSize: 10, weight: .semibold)
        lock.tintColor = .secondaryLabel
        lock.contentMode = .center
        line.backgroundColor = .separator
        for view in [icon, label, lock, line] { glass.contentView.addSubview(view) }
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityHint = L("Shows the address bar")
        addInteraction(UIPointerInteraction())
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ tab: Tab) {
        icon.show(tab.icon, name: tab.iconName)
        label.text = tab.host
        lock.image = UIImage(systemName: tab.isPrivate ? "hand.raised.fill" : tab.secure ? "lock.fill" : "exclamationmark.triangle.fill")
        accessibilityLabel = tab.host
        setNeedsLayout()
    }

    /// Shows through what `view` has at its upper edge.
    func reflect(_ view: UIView?) {
        guard let mirror, view !== page else { return }
        page = view
        for (key, value) in [("sourceView", view as Any?), ("matchesAlpha", false), ("matchesPosition", false), ("matchesTransform", false), ("hidesSourceView", false)] where mirror.responds(to: NSSelectorFromString("set" + key.prefix(1).uppercased() + key.dropFirst() + ":")) {
            mirror.setValue(value, forKey: key)
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        glass.frame = bounds
        if let mirror, let page {
            mirror.transform = .identity
            mirror.bounds = CGRect(origin: .zero, size: page.bounds.size)
            mirror.center = CGPoint(x: bounds.midX, y: bounds.height - page.bounds.height / 2)
            mirror.transform = CGAffineTransform(scaleX: 1, y: -1)
        }
        line.frame = CGRect(x: 0, y: bounds.height - 0.5, width: bounds.width, height: 0.5)
        let width = min(label.intrinsicContentSize.width.rounded(.up), bounds.width * 0.4), whole = 16 + 6 + width + 4 + 14
        let left = bounds.midX - whole / 2, middle = bounds.midY
        icon.frame = CGRect(x: left, y: middle - 8, width: 16, height: 16)
        label.frame = CGRect(x: left + 22, y: 0, width: width, height: bounds.height)
        lock.frame = CGRect(x: label.frame.maxX + 4, y: 0, width: 14, height: bounds.height)
    }

    override func accessibilityActivate() -> Bool { sendActions(for: .touchUpInside); return true }
    override var isHighlighted: Bool { didSet { UIView.animate(withDuration: 0.15) { self.label.alpha = self.isHighlighted ? 0.5 : 1 } } }
}
