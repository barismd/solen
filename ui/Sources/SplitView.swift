import UIKit

/// The divider between two tabs in the one window. Several windows would need several engines' worth of memory, and LiveContainer
/// gives an app only one that it can rely on. The half that was touched last is the current tab.
final class SplitView: UIView {
    static let gap = 14.0
    /// The part of the width for the left half.
    private(set) var share = 0.5
    /// Dragged to an edge: whether the left half stays.
    var onEnd: (Bool) -> Void = { _ in }
    var onChange: () -> Void = {}
    private let handle = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .systemBackground
        handle.backgroundColor = .tertiaryLabel
        handle.layer.cornerRadius = 2.5
        addSubview(handle)
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(drag)))
        addInteraction(UIPointerInteraction())
        isAccessibilityElement = true
        accessibilityLabel = L("Divider")
        accessibilityTraits = .adjustable
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        handle.frame = CGRect(x: bounds.midX - 2.5, y: bounds.midY - 22, width: 5, height: 44)
    }

    override func accessibilityIncrement() { move(to: share + 0.1) }
    override func accessibilityDecrement() { move(to: share - 0.1) }

    private func move(to new: Double) { share = min(max(new, 0.3), 0.7); onChange() }

    /// The pages follow when the finger lets go: laying out two websites for every step would only stutter.
    @objc private func drag(_ pan: UIPanGestureRecognizer) {
        guard let area = superview, area.bounds.width > 0 else { return }
        let place = pan.location(in: area).x / area.bounds.width
        switch pan.state {
        case .changed: center.x = min(max(place, 0), 1) * area.bounds.width
        case .ended: if place < 0.15 { onEnd(false) } else if place > 0.85 { onEnd(true) } else { move(to: place) }
        case .cancelled, .failed: onChange()
        default: break
        }
    }

    /// The frames of the halves; the divider lies between them.
    func halves(of area: CGRect) -> (left: CGRect, right: CGRect) {
        let width = ((area.width - Self.gap) * share).rounded()
        return (CGRect(x: area.minX, y: area.minY, width: width, height: area.height),
                CGRect(x: area.minX + width + Self.gap, y: area.minY, width: area.width - width - Self.gap, height: area.height))
    }
}

/// Each half of a split window has a way back and an address of its own. Nothing here changes its size.
final class HalfBar: UIView {
    let address = AddressBar()
    private let back = UIButton(configuration: .glass())
    private(set) weak var tab: Tab?

    init() {
        super.init(frame: .zero)
        back.configuration?.image = UIImage(systemName: "chevron.backward")
        back.configuration?.cornerStyle = .capsule
        back.configuration?.contentInsets = .zero
        back.configuration?.baseForegroundColor = .label
        back.accessibilityLabel = L("Back")
        addSubview(back)
        back.addAction(UIAction { [weak self] _ in self?.tab?.page?.goBack() }, for: .primaryActionTriggered)
        addSubview(address)
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ tab: Tab, of one: Extension?) {
        self.tab = tab
        address.show(tab, of: one)
        back.isEnabled = tab.canGoBack
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let height = bounds.height
        back.frame = CGRect(x: 0, y: 0, width: 48, height: height)
        address.frame = CGRect(x: 56, y: 0, width: max(0, bounds.width - 56), height: height)
    }
}

/// Where a tab from the strip can be let go over the page: it opens beside the shown one.
final class SplitTarget: NSObject, UIDropInteractionDelegate {
    private let hint = UIView()
    var canTake: (TabDrag) -> Bool = { _ in false }
    /// `true` for the right half.
    var onDrop: (TabDrag, Bool) -> Void = { _, _ in }

    func add(to view: UIView) {
        view.addInteraction(UIDropInteraction(delegate: self))
        hint.backgroundColor = .tintColor.withAlphaComponent(0.25)
        hint.layer.cornerRadius = 20
        hint.layer.borderWidth = 2
        hint.layer.borderColor = UIColor.solen.withAlphaComponent(0.7).cgColor
        hint.isUserInteractionEnabled = false
        hint.alpha = 0
        view.addSubview(hint)
    }

    func owns(_ view: UIView) -> Bool { view === hint }

    private func isRight(_ session: any UIDropSession, _ interaction: UIDropInteraction) -> Bool {
        guard let view = interaction.view else { return true }
        return session.location(in: view).x > view.bounds.midX
    }

    private func hide() { UIView.animate(withDuration: 0.2) { self.hint.alpha = 0 } }

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: any UIDropSession) -> Bool { TabDrag.of(session).map(canTake) == true }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: any UIDropSession) -> UIDropProposal {
        guard let view = interaction.view else { return UIDropProposal(operation: .cancel) }
        let right = isRight(session, interaction), half = CGRect(x: right ? view.bounds.midX : 0, y: 0, width: view.bounds.width / 2, height: view.bounds.height).insetBy(dx: 10, dy: 10)
        view.bringSubviewToFront(hint)
        if hint.alpha == 0 { hint.frame = half }
        UIView.animate(withDuration: 0.25, delay: 0, options: .beginFromCurrentState) { self.hint.alpha = 1; self.hint.frame = half }
        return UIDropProposal(operation: .move)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: any UIDropSession) { hide() }
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: any UIDropSession) { hide() }
    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: any UIDropSession) {
        hide()
        if let drag = TabDrag.of(session) { onDrop(drag, isRight(session, interaction)) }
    }
}

/// Tells where a finger goes down and leaves everything else to the page.
final class TouchNotice: UIGestureRecognizer {
    var onTouch: (CGPoint) -> Void = { _ in }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let place = touches.first?.location(in: view) { onTouch(place) }
        state = .failed
    }
}
