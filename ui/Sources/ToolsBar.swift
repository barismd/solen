import UIKit

/// Between the developer tools and the page: keys that the keyboard on the screen does not have, and a handle to share out the height.
final class ToolsBar: UIView, UIGestureRecognizerDelegate, UITextFieldDelegate {
    static let height = 58.0

    struct Key {
        let title: String, key: String, code: String, number: Int
        var text: String?
        var symbol: String?
        var name: String?
    }
    struct Modifiers: OptionSet {
        let rawValue: Int
        static let alt = Self(rawValue: 1), control = Self(rawValue: 2), command = Self(rawValue: 4), shift = Self(rawValue: 8)
    }

    /// The new middle of the bar, and whether the finger let go.
    var onMove: (CGFloat, Bool) -> Void = { _, _ in }
    var onKey: (Key, Modifiers) -> Void = { _, _ in }
    /// The page of the tools shall hear the keyboard again.
    var onFocus: () -> Void = {}
    var onClose: () -> Void = {}

    private var held: Modifiers = [] { didSet { for (button, one) in modifiers { button.isSelected = held.contains(one) } } }
    private var modifiers: [(UIButton, Modifiers)] = []
    /// Takes the next letter while a modifier is held: the keyboard on the screen knows no modifiers.
    private let catcher = Catcher()
    private let handle = UIView()

    private static let keys: [Key] = [
        Key(title: "esc", key: "Escape", code: "Escape", number: 27), Key(title: "tab", key: "Tab", code: "Tab", number: 9),
        Key(title: "", key: "ArrowUp", code: "ArrowUp", number: 38, symbol: "arrow.up", name: "Up"), Key(title: "", key: "ArrowDown", code: "ArrowDown", number: 40, symbol: "arrow.down", name: "Down"),
        Key(title: "", key: "ArrowLeft", code: "ArrowLeft", number: 37, symbol: "arrow.left", name: "Left"), Key(title: "", key: "ArrowRight", code: "ArrowRight", number: 39, symbol: "arrow.right", name: "Right"),
    ]
    private static let more: [Key] = "{}[]()<>;=\"'`$/\\|&".map { Key(title: String($0), key: String($0), code: "", number: 0, text: String($0)) } + [
        Key(title: "home", key: "Home", code: "Home", number: 36), Key(title: "end", key: "End", code: "End", number: 35), Key(title: "del", key: "Delete", code: "Delete", number: 46),
    ] + [2, 8, 10, 11].map { Key(title: "F\($0)", key: "F\($0)", code: "F\($0)", number: 111 + $0) }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .secondarySystemBackground
        isHidden = true
        let row = UIStackView()
        row.spacing = 6
        func button(_ title: String, _ symbol: String? = nil, _ name: String? = nil, _ action: @escaping () -> Void) -> UIButton {
            var look = UIButton.Configuration.gray()
            if let symbol { look.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(scale: .small)) } else { look.attributedTitle = AttributedString(title, attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 15, weight: .medium)])) }
            look.titleLineBreakMode = .byClipping
            look.baseForegroundColor = .label
            look.contentInsets = .init(top: 0, leading: 11, bottom: 0, trailing: 11)
            look.background.cornerRadius = 9
            let button = UIButton(configuration: look, primaryAction: UIAction { _ in action() })
            button.accessibilityLabel = name.map(L) ?? title
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
            button.heightAnchor.constraint(equalToConstant: 36).isActive = true
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 38).isActive = true
            return button
        }
        func add(_ keys: [Key]) { for key in keys { row.addArrangedSubview(button(key.title, key.symbol, key.name) { [weak self] in self?.press(key) }) } }
        add(Array(Self.keys.prefix(2)))
        for (title, one) in [("ctrl", Modifiers.control), ("shift", .shift), ("alt", .alt), ("cmd", .command)] {
            let key = button(title) { [weak self] in self?.toggle(one) }
            key.configurationUpdateHandler = { button in
                button.configuration?.baseBackgroundColor = button.isSelected ? .tintColor : nil
                button.configuration?.baseForegroundColor = button.isSelected ? .white : .label
            }
            modifiers.append((key, one))
            row.addArrangedSubview(key)
        }
        add(Array(Self.keys.dropFirst(2)))
        // The two that open everything else in the tools.
        row.addArrangedSubview(button("", "magnifyingglass", "Search") { [weak self] in self?.onKey(Self.letter("f"), .control) })
        row.addArrangedSubview(button("", "command", "Commands") { [weak self] in self?.onKey(Self.letter("p"), [.control, .shift]) })
        add(Self.more)

        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        row.translatesAutoresizingMaskIntoConstraints = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(row)
        let close = UIButton(type: .close, primaryAction: UIAction { [weak self] _ in self?.onClose() })
        close.translatesAutoresizingMaskIntoConstraints = false
        handle.backgroundColor = .tertiaryLabel
        handle.layer.cornerRadius = 2.5
        catcher.delegate = self
        catcher.autocapitalizationType = .none
        catcher.autocorrectionType = .no
        catcher.spellCheckingType = .no
        catcher.alpha = 0.02
        catcher.frame = CGRect(x: 0, y: 0, width: 2, height: 2)
        catcher.isAccessibilityElement = false
        catcher.onDelete = { [weak self] in self?.caught(Key(title: "", key: "Backspace", code: "Backspace", number: 8)) }
        for view in [catcher, scroll, close, handle] { addSubview(view) }
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor), scroll.trailingAnchor.constraint(equalTo: close.leadingAnchor, constant: -8), scroll.topAnchor.constraint(equalTo: topAnchor, constant: 6), scroll.heightAnchor.constraint(equalToConstant: 36),
            row.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 12), row.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -12), row.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor), row.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor), row.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
            close.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12), close.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
        ])
        let pan = UIPanGestureRecognizer(target: self, action: #selector(drag))
        pan.delegate = self
        addGestureRecognizer(pan)
        addInteraction(UIPointerInteraction())
        handle.isAccessibilityElement = true
        handle.accessibilityLabel = L("Divider")
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        handle.frame = CGRect(x: bounds.midX - 24, y: bounds.maxY - 10, width: 48, height: 5)
    }

    // MARK: Keys

    static func letter(_ letter: Character) -> Key {
        let text = String(letter), code = text.uppercased().unicodeScalars.first.map { Int($0.value) } ?? 0, plain = (65...90).contains(code), digit = (48...57).contains(code)
        return Key(title: text, key: text, code: plain ? "Key" + text.uppercased() : digit ? "Digit" + text : "", number: plain || digit ? code : 0, text: text)
    }

    private func press(_ key: Key) {
        onKey(key, held)
        release()
    }

    private func toggle(_ one: Modifiers) {
        held.formSymmetricDifference(one)
        // The keyboard has a shift key of its own for letters.
        if held.subtracting(.shift).isEmpty { giveBack() } else if !catcher.isFirstResponder { catcher.becomeFirstResponder() }
    }

    private func caught(_ key: Key) {
        let with = held
        release()
        // The page has to hear the keyboard before it gets a key.
        DispatchQueue.main.async { [self] in onKey(key, with) }
    }

    private func release() { held = []; giveBack() }

    private func giveBack() {
        guard catcher.isFirstResponder else { return }
        catcher.text = nil
        onFocus()
        catcher.resignFirstResponder()
    }

    func textField(_ field: UITextField, shouldChangeCharactersIn range: NSRange, replacementString text: String) -> Bool {
        if let letter = text.first { caught(Self.letter(letter)) }
        return false
    }

    func textFieldShouldReturn(_ field: UITextField) -> Bool { caught(Key(title: "", key: "Enter", code: "Enter", number: 13, text: "\r")); return false }
    func textFieldDidEndEditing(_ field: UITextField) { held = [] }

    private final class Catcher: UITextField {
        var onDelete: () -> Void = {}
        override func deleteBackward() { onDelete() }
        // The keys are not a place to write into.
        override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool { false }
    }

    // MARK: Dragging

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard let pan = gesture as? UIPanGestureRecognizer else { return true }
        let speed = pan.velocity(in: self)
        return abs(speed.y) > abs(speed.x)
    }

    @objc private func drag(_ pan: UIPanGestureRecognizer) {
        let y = pan.location(in: superview).y
        switch pan.state {
        case .changed: onMove(y, false)
        case .ended, .cancelled, .failed: onMove(y, true)
        default: break
        }
    }
}
