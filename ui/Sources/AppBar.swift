import UIKit

/// Over a page that an app opened but that is not its own: whose page it is, the way back, and the way into a tab. An app that asks for
/// it ("minimal-ui") has this bar always, with Back and Reload.
final class AppBar: UIView {
    static let height = 52.0
    private let closeButton = UIButton(configuration: .bar()), backButton = UIButton(configuration: .bar()), reloadButton = UIButton(configuration: .bar()), tabButton = UIButton(configuration: .bar())
    private let label = UILabel(), lock = UIImageView()
    private let row = UIStackView()

    init(close: @escaping () -> Void, back: @escaping () -> Void, reload: @escaping () -> Void, openInTab: @escaping () -> Void) {
        super.init(frame: .zero)
        for (button, symbol, name, action) in [(closeButton, "xmark", "Close", close), (backButton, "chevron.backward", "Back", back), (reloadButton, "arrow.clockwise", "Reload", reload), (tabButton, "plus.square.on.square", "Open in Tab", openInTab)] {
            button.configuration?.image = UIImage(systemName: symbol)
            button.configuration?.baseForegroundColor = .label
            button.configuration?.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)
            button.configuration?.contentInsets = .zero
            button.accessibilityLabel = L(name)
            button.addAction(UIAction { _ in action() }, for: .primaryActionTriggered)
            button.widthAnchor.constraint(equalToConstant: 40).isActive = true
            button.heightAnchor.constraint(equalToConstant: 40).isActive = true
        }
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.textAlignment = .center
        label.lineBreakMode = .byTruncatingHead
        lock.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .footnote)
        lock.tintColor = .secondaryLabel
        lock.setContentHuggingPriority(.required, for: .horizontal)
        lock.setContentCompressionResistancePriority(.required, for: .horizontal)
        let middle = UIStackView(arrangedSubviews: [lock, label])
        middle.spacing = 5
        middle.alignment = .center
        let centre = UIView()
        centre.addSubview(middle)
        middle.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            middle.centerXAnchor.constraint(equalTo: centre.centerXAnchor), middle.centerYAnchor.constraint(equalTo: centre.centerYAnchor),
            middle.leadingAnchor.constraint(greaterThanOrEqualTo: centre.leadingAnchor), middle.trailingAnchor.constraint(lessThanOrEqualTo: centre.trailingAnchor),
        ])
        for view in [closeButton, backButton, centre, reloadButton, tabButton] { row.addArrangedSubview(view) }
        row.spacing = 8
        row.alignment = .fill
        addSubview(row)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        row.frame = bounds.insetBy(dx: 12, dy: 6)
    }

    /// `own`: the page is part of the app.
    func show(_ tab: Tab, own: Bool) {
        closeButton.isHidden = own
        backButton.isHidden = !own
        reloadButton.isHidden = !own
        tabButton.isHidden = own
        backButton.isEnabled = tab.canGoBack
        label.text = own ? tab.name : tab.host
        lock.isHidden = own
        lock.image = UIImage(systemName: tab.secure ? "lock.fill" : "exclamationmark.triangle.fill")
    }
}

/// While an app starts: its icon on its colour, until its page has drawn something.
final class AppSplash: UIView {
    private let picture = UIImageView(), label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        picture.layer.cornerRadius = 22
        picture.layer.cornerCurve = .continuous
        picture.clipsToBounds = true
        label.font = .preferredFont(forTextStyle: .headline)
        label.textAlignment = .center
        for view in [picture, label] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ app: WebApp, _ image: UIImage?) {
        let ground = UIColor(web: app.ground) ?? .systemBackground
        backgroundColor = ground
        picture.image = image
        label.text = app.name
        label.textColor = app.ground == nil ? .label : ground.isLight ? .black : .white
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        picture.frame = CGRect(x: (bounds.width - 96) / 2, y: bounds.midY - 72, width: 96, height: 96)
        label.frame = CGRect(x: 24, y: picture.frame.maxY + 16, width: bounds.width - 48, height: 28)
    }
}

extension UIColor {
    /// How bright it looks, from 0 to 1.
    var light: CGFloat {
        var (red, green, blue, alpha) = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0))
        getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return 0.299 * red + 0.587 * green + 0.114 * blue
    }
    var isLight: Bool { light >= 0.55 }
}
