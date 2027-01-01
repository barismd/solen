import UIKit

/// The capsule that shows where the page is and takes what the user types.
final class AddressBar: UIView, UITextFieldDelegate, UIContextMenuInteractionDelegate {
    var onSubmit: (String) -> Void = { _ in }
    var onEdit: (String?) -> Void = { _ in }  // nil: editing ended
    var onReload: () -> Void = {}
    var onSite: () -> Void = {}
    var onReader: () -> Void = {}
    var onSwipe: (Int) -> Void = { _ in }
    /// What a long press offers.
    var menu: () -> UIMenu = { UIMenu() }

    private let glass = UIVisualEffectView()
    /// It has a glass of its own, unless it stands in a box that is one.
    var hasGlass = false {
        didSet {
            guard hasGlass != oldValue else { return }
            let look = UIGlassEffect(style: .regular)
            look.isInteractive = true
            glass.effect = hasGlass ? look : nil
        }
    }
    private let field = UITextField()
    private let label = UILabel()
    private let lock = UIImageView()
    private let reload = UIButton(type: .system)
    /// The settings of the shown website, across from the button that loads it again.
    private let site = UIButton(type: .system)
    private var hasSite = false
    /// There only while the reader is on; a tap ends it.
    private lazy var reader: UIButton = {
        var look = UIButton.Configuration.tinted()
        look.image = UIImage(systemName: "doc.plaintext.fill", withConfiguration: UIImage.SymbolConfiguration(textStyle: .footnote))
        look.imagePadding = 6
        look.cornerStyle = .capsule
        look.contentInsets = .init(top: 0, leading: 12, bottom: 0, trailing: 12)
        look.titleLineBreakMode = .byClipping
        let button = UIButton(configuration: look, primaryAction: UIAction { [weak self] _ in self?.onReader() })
        button.accessibilityLabel = L("Close Reader")
        button.isHidden = true
        return button
    }()
    private let progress = UIView()
    private var address = ""
    private var fraction = 0.0, readerIsOn = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        defer { hasGlass = true }  // Observers do not run in `init` otherwise.
        glass.cornerConfiguration = .capsule()
        glass.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        glass.frame = bounds
        addSubview(glass)

        field.delegate = self
        field.placeholder = L("Search or enter address")
        field.keyboardType = .webSearch
        field.returnKeyType = .go
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.clearButtonMode = .whileEditing
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.addTarget(self, action: #selector(edited), for: .editingChanged)

        label.font = .preferredFont(forTextStyle: .body)
        label.adjustsFontForContentSizeCategory = true
        label.textAlignment = .center
        label.lineBreakMode = .byTruncatingHead
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.8
        lock.preferredSymbolConfiguration = .init(textStyle: .caption1)
        lock.tintColor = .secondaryLabel
        lock.contentMode = .center
        reload.addAction(UIAction { [weak self] _ in self?.onReload() }, for: .primaryActionTriggered)
        site.setImage(UIImage(systemName: PageMenu.symbol(.site), withConfiguration: UIImage.SymbolConfiguration(scale: .small)), for: .normal)
        site.accessibilityLabel = PageMenu.name(.site)
        site.addAction(UIAction { [weak self] _ in self?.onSite() }, for: .primaryActionTriggered)
        progress.backgroundColor = .tintColor
        progress.layer.cornerRadius = 1.25
        for view in [field, label, lock, site, reload, reader, progress] { glass.contentView.addSubview(view) }

        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(beginEditing)))
        for direction in [UISwipeGestureRecognizer.Direction.left, .right] {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swiped))
            swipe.direction = direction
            addGestureRecognizer(swipe)
        }
        addInteraction(UIContextMenuInteraction(delegate: self))
        isAccessibilityElement = false
        label.isAccessibilityElement = true
        label.accessibilityTraits = .searchField
        label.accessibilityHint = L("Search or enter address")
    }

    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: 48) }

    override func layoutSubviews() {
        super.layoutSubviews()
        let box = bounds.insetBy(dx: 16, dy: 0)
        field.frame = box
        // In the middle, together with its icon, if there is room.
        let icon = lock.image == nil ? 0.0 : 20, left = (hasSite ? 46.0 : 16) + icon, end = bounds.width - (address.isEmpty ? 16 : 46)
        // With its name where that fits.
        var pill = 0.0
        if !reader.isHidden {
            let title = bounds.width < 420 ? "✕" : L("Reader") + "  ✕"
            if reader.configuration?.title != title { reader.configuration?.attributedTitle = AttributedString(title, attributes: .init([.font: UIFont.systemFont(ofSize: 13, weight: .semibold)])) }
            pill = reader.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width.rounded(.up)
            reader.frame = CGRect(x: end - pill, y: (bounds.height - 32) / 2, width: pill, height: 32)
        }
        let right = end - (pill == 0 ? 0 : pill + 8)
        let width = max(0, min(label.intrinsicContentSize.width, right - left))
        label.frame = CGRect(x: min(max(bounds.midX + (icon - width) / 2, left), right - width), y: 0, width: width, height: bounds.height)
        lock.frame = CGRect(x: label.frame.minX - 20, y: 0, width: 16, height: bounds.height)
        site.frame = CGRect(x: 2, y: 0, width: 44, height: bounds.height)
        reload.frame = CGRect(x: bounds.maxX - 46, y: 0, width: 44, height: bounds.height)
        progress.frame = CGRect(x: 20, y: bounds.height - 4, width: max(0, bounds.width - 40) * fraction, height: 2.5)
        mirror(label, lock, site, reload, reader, progress)
    }

    /// Pages of an extension show its name, because their address says nothing.
    func show(_ tab: Tab?, of one: Extension? = nil) {
        address = tab?.address ?? ""
        label.text = address.isEmpty ? L("Search or enter address") : one?.name ?? tab?.host
        label.textColor = address.isEmpty ? .secondaryLabel : .label
        let icon = tab?.isPrivate == true ? "hand.raised.fill" : one != nil ? "puzzlepiece.extension" : tab?.secure == true ? "lock.fill" : address.hasPrefix("file:") ? "doc" : "exclamationmark.triangle"
        lock.image = address.isEmpty && tab?.isPrivate != true ? nil : UIImage(systemName: icon)
        readerIsOn = tab?.reader == true
        hasSite = !address.isEmpty && tab?.zoom != nil
        let loading = tab?.loading == true
        reload.setImage(UIImage(systemName: loading ? "xmark" : "arrow.clockwise", withConfiguration: UIImage.SymbolConfiguration(scale: .small)), for: .normal)
        reload.accessibilityLabel = loading ? L("Stop") : L("Reload")
        fraction = loading ? max(0.08, tab?.progress ?? 0) : 0
        updateVisibility()
        setNeedsLayout()
        UIView.animate(withDuration: 0.25) { self.layoutIfNeeded() }
    }

    private func updateVisibility() {
        let editing = field.isEditing
        field.isHidden = !editing
        label.isHidden = editing
        lock.isHidden = editing
        progress.isHidden = editing || fraction == 0
        reload.isHidden = editing || address.isEmpty
        site.isHidden = editing || !hasSite
        reader.isHidden = editing || address.isEmpty || !readerIsOn
        reader.isAccessibilityElement = !reader.isHidden
        setNeedsLayout()
    }

    var isEditing: Bool { field.isEditing }

    @objc func beginEditing() {
        guard !field.isEditing else { return field.selectAll(nil) }
        field.text = address
        field.isHidden = false
        field.becomeFirstResponder()
    }

    /// Fills in text as if it had been typed.
    func type(_ text: String) { field.text = text; edited() }

    func endEditing() { field.resignFirstResponder() }

    @objc private func edited() { onEdit(field.text ?? "") }
    @objc private func swiped(_ gesture: UISwipeGestureRecognizer) {
        if !field.isEditing { onSwipe((gesture.direction == .left) != readsFromRight ? 1 : -1) }
    }

    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard !field.isEditing else { return nil }
        let menu = menu()
        return menu.children.isEmpty ? nil : UIContextMenuConfiguration(actionProvider: { _ in menu })
    }

    /// The text alone rises, not the bar that may be a part of a larger box.
    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration, highlightPreviewForItemWithIdentifier identifier: any NSCopying) -> UITargetedPreview? {
        let shape = UIPreviewParameters()
        shape.backgroundColor = .clear
        shape.visiblePath = UIBezierPath(roundedRect: label.frame.insetBy(dx: -26, dy: 6), cornerRadius: 18)
        return UITargetedPreview(view: self, parameters: shape)
    }

    func textFieldDidBeginEditing(_ textField: UITextField) {
        updateVisibility()
        DispatchQueue.main.async { textField.selectAll(nil) }
        onEdit("")
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        updateVisibility()
        onEdit(nil)
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        let text = textField.text ?? ""
        textField.resignFirstResponder()
        if !text.trimmingCharacters(in: .whitespaces).isEmpty { onSubmit(text) }
        return true
    }
}
