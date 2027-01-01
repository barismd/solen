import UIKit

/// iPhone held upright: one box of glass with the address, a thin line, and the buttons below it. The page goes on behind it.
/// All buttons have the same width, so each is as easy to hit as there is room.
final class LowRow: UIVisualEffectView {
    static let addressHeight = 48.0
    let content = UIStackView()
    private let line = UIView()

    /// Stands above the buttons, in the same box.
    var address: UIView? {
        didSet {
            guard address !== oldValue else { return }
            if oldValue?.superview === contentView { oldValue?.removeFromSuperview() }
            if let address {
                address.translatesAutoresizingMaskIntoConstraints = true
                contentView.addSubview(address)
            }
            setNeedsLayout()
        }
    }
    /// While something is typed the box is as high as the address.
    var onlyAddress = false { didSet { if onlyAddress != oldValue { setNeedsLayout() } } }

    /// A stack among them counts as many times as it has buttons.
    var items: [UIView] = [] {
        didSet {
            for item in oldValue where item.superview === content { item.removeFromSuperview() }
            items.forEach(content.addArrangedSubview)
            shares = []
            setNeedsLayout()
        }
    }

    /// How many buttons each one that is shown stands for, and what gives each button the same width.
    /// Constraints and not frames: a button that is resized while it is hidden draws its picture in the corner afterwards.
    private var shares: [Int] = [], widths: [NSLayoutConstraint] = []

    private func share() {
        let shown = items.filter { !$0.isHidden }, counts = items.map { $0.isHidden ? 0 : ($0 as? UIStackView)?.arrangedSubviews.count ?? 1 }
        guard counts != shares, let first = shown.first(where: { !($0 is UIStackView) }) else { return }
        shares = counts
        NSLayoutConstraint.deactivate(widths)
        widths = zip(items, counts).filter { $0.1 > 0 && $0.0 !== first }.map { $0.0.widthAnchor.constraint(equalTo: first.widthAnchor, multiplier: CGFloat($0.1)) }
        NSLayoutConstraint.activate(widths)
    }

    init() {
        let look = UIGlassEffect(style: .regular)
        look.isInteractive = true
        super.init(effect: look)
        cornerConfiguration = .capsule(maximumRadius: 30)
        line.backgroundColor = .separator
        contentView.addSubview(content)
        contentView.addSubview(line)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let top = Self.addressHeight, thin = 1 / max(traitCollection.displayScale, 1)
        address?.frame = CGRect(x: 0, y: 0, width: bounds.width, height: top)
        content.isHidden = onlyAddress
        line.isHidden = onlyAddress
        line.frame = CGRect(x: 18, y: top - thin, width: max(0, bounds.width - 36), height: thin)
        content.frame = CGRect(x: 8, y: top, width: max(0, bounds.width - 16), height: max(0, bounds.height - top))
        share()
    }
}

/// A picture of the page that follows the finger which pulls the bar up.
final class Lift {
    /// Letting go counts from here on.
    static let far = 90.0
    private var counts = false
    private let ground = UIView(), picture: UIView, start: CGPoint
    private let feedback = UIImpactFeedbackGenerator(style: .medium)

    init?(of page: UIView, in view: UIView, below bar: UIView) {
        guard let picture = page.snapshotView(afterScreenUpdates: false) else { return nil }
        self.picture = picture
        ground.frame = view.bounds
        ground.backgroundColor = .secondarySystemBackground
        view.insertSubview(ground, belowSubview: bar)
        picture.frame = page.convert(page.bounds, to: view)
        picture.clipsToBounds = true
        picture.layer.cornerCurve = .continuous
        ground.addSubview(picture)
        start = picture.center
        feedback.prepare()
    }

    func move(_ way: CGPoint) {
        let up = max(0, -way.y), part = 1 - exp(-up / 260)
        picture.layer.cornerRadius = min(up, 40)
        picture.transform = CGAffineTransform(scaleX: 1 - 0.5 * part, y: 1 - 0.5 * part)
        picture.center = CGPoint(x: start.x + way.x * 0.6, y: start.y - up * 0.35)
        if counts != (up > Self.far) {
            counts.toggle()
            if counts { feedback.impactOccurred() }
        }
    }

    /// The overview comes over it.
    func leave() {
        UIView.animate(withDuration: 0.3) { [picture] in
            picture.transform = picture.transform.scaledBy(x: 0.8, y: 0.8)
            picture.alpha = 0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [ground] in ground.removeFromSuperview() }
    }

    func fall() {
        UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0) { [picture, start] in
            picture.transform = .identity
            picture.center = start
            picture.layer.cornerRadius = 0
        } completion: { [ground] _ in ground.removeFromSuperview() }
    }
}
