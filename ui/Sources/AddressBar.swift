import UIKit

/// The capsule that shows where the page is and takes what the user types.
final class AddressBar: UIView, UITextFieldDelegate {
    var onSubmit: (String) -> Void = { _ in }
    var onEdit: (String?) -> Void = { _ in }  // nil: editing ended
    var onReload: () -> Void = {}
    var onSwipe: (Int) -> Void = { _ in }

    private let field = UITextField()
    private let label = UILabel()
    private let lock = UIImageView()
    private let reload = UIButton(type: .system)
    private let progress = UIView()
    private var address = ""
    private var fraction = 0.0
    /// Buttons at the left end of the capsule.
    var leading: UIView? {
        didSet {
            guard leading !== oldValue else { return }
            if oldValue?.superview === self { oldValue?.removeFromSuperview() }
            if let leading { addSubview(leading) }
            setNeedsLayout()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        let glass = UIGlassEffect(style: .regular)
        glass.isInteractive = true
        let back = UIVisualEffectView(effect: glass)
        back.cornerConfiguration = .capsule()
        back.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        back.frame = bounds
        addSubview(back)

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
        progress.backgroundColor = .tintColor
        progress.layer.cornerRadius = 1.25
        for view in [field, label, lock, reload, progress] { back.contentView.addSubview(view) }

        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(beginEditing)))
        for direction in [UISwipeGestureRecognizer.Direction.left, .right] {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swiped))
            swipe.direction = direction
            addGestureRecognizer(swipe)
        }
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
        let buttons = leading.map { $0.isHidden || field.isEditing ? 0 : $0.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width } ?? 0
        leading?.frame = CGRect(x: 6, y: 0, width: buttons, height: bounds.height)
        leading?.alpha = field.isEditing ? 0 : 1
        // In the middle if there is room, otherwise between the buttons.
        let left = max(16, buttons + 8) + (lock.image == nil ? 0 : 20), right = bounds.width - (address.isEmpty ? 16 : 46)
        let width = max(0, min(label.intrinsicContentSize.width, right - left))
        label.frame = CGRect(x: min(max(bounds.midX - width / 2, left), right - width), y: 0, width: width, height: bounds.height)
        lock.frame = CGRect(x: label.frame.minX - 20, y: 0, width: 16, height: bounds.height)
        reload.frame = CGRect(x: bounds.maxX - 46, y: 0, width: 44, height: bounds.height)
        progress.frame = CGRect(x: 20, y: bounds.height - 4, width: max(0, bounds.width - 40) * fraction, height: 2.5)
    }

    /// Pages of an extension show its name, because their address says nothing.
    func show(_ tab: Tab?, of one: Extension? = nil) {
        address = tab?.address ?? ""
        label.text = address.isEmpty ? L("Search or enter address") : one?.name ?? tab?.host
        label.textColor = address.isEmpty ? .placeholderText : .label
        let icon = tab?.isPrivate == true ? "hand.raised.fill" : one != nil ? "puzzlepiece.extension" : tab?.secure == true ? "lock.fill" : address.hasPrefix("file:") ? "doc" : "exclamationmark.triangle"
        lock.image = address.isEmpty && tab?.isPrivate != true ? nil : UIImage(systemName: icon)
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
        setNeedsLayout()
    }

    @objc func beginEditing() {
        guard !field.isEditing else { return }
        field.text = address
        field.isHidden = false
        field.becomeFirstResponder()
    }

    /// Fills in text as if it had been typed.
    func type(_ text: String) { field.text = text; edited() }

    func endEditing() { field.resignFirstResponder() }

    @objc private func edited() { onEdit(field.text ?? "") }
    @objc private func swiped(_ gesture: UISwipeGestureRecognizer) {
        if !field.isEditing { onSwipe(gesture.direction == .left ? 1 : -1) }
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
