import UIKit

/// Back and forward by a swipe from the edge of the page. An arrow comes with the finger; it is filled as soon as letting go counts.
final class EdgeSwipe: NSObject, UIGestureRecognizerDelegate {
    /// What a swipe from the edge at this place does now; nil if there is nowhere to go. Back begins on the left, in Arabic on the right.
    var action: (_ back: Bool, _ place: CGPoint) -> (() -> Void)? = { _, _ in nil }

    /// Where the page is in the view. Beside it may be room that belongs to iOS: the camera of an iPhone that lies on its side, or the clock
    /// of an iPhone Duo. A finger can begin there or at the page.
    var page: () -> CGRect = { .zero }

    private static let size = SwipeSign.size
    private let arrow = SwipeSign()

    func add(to view: UIView) {
        let pan = EdgePan(target: self, action: #selector(moved))
        pan.page = { [weak self] in self?.page() ?? .zero }
        pan.delegate = self
        view.addGestureRecognizer(pan)
        view.addSubview(arrow)
    }

    @objc private func moved(_ pan: EdgePan) {
        guard let view = pan.view else { return }
        let page = self.page(), left = pan.isLeft, back = left != view.readsFromRight, way = max(0, left ? pan.translation(in: view).x : -pan.translation(in: view).x)
        switch pan.state {
        case .began, .changed:
            if pan.state == .began {
                arrow.show(back ? "chevron.backward" : "chevron.forward")
                view.bringSubviewToFront(arrow)
                arrow.center.y = min(max(pan.location(in: view).y, Self.size), view.bounds.height - Self.size)
            }
            let inside = arrow.move(way)
            arrow.center.x = left ? page.minX + inside - Self.size / 2 : page.maxX - inside + Self.size / 2
        default:
            if pan.state == .ended, arrow.counts { action(back, pan.location(in: view))?() }
            UIView.animate(withDuration: 0.2) { [arrow] in arrow.center.x = left ? -Self.size : view.bounds.width + Self.size } completion: { [arrow] done in if done { arrow.isHidden = true } }
        }
    }

    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard let pan = gesture as? EdgePan, let view = pan.view else { return true }
        let speed = pan.velocity(in: pan.view)
        return abs(speed.x) > abs(speed.y) && (speed.x > 0) == pan.isLeft && action(pan.isLeft != view.readsFromRight, pan.location(in: view)) != nil
    }
    /// The page must not scroll at the same time.
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { other is UIPanGestureRecognizer }
}

extension UIView {
    /// Whether what comes next stands on the left, as in Arabic.
    var readsFromRight: Bool { effectiveUserInterfaceLayoutDirection == .rightToLeft }

    /// For places that were counted from the left.
    func mirror(_ views: UIView...) {
        if readsFromRight { for view in views { view.frame.origin.x = bounds.width - view.frame.maxX } }
    }
}

/// Pulling down the beginning of a page loads it again.
final class PullToReload {
    private let arrow = SwipeSign()

    /// `top`: where the page begins to be seen in `view`.
    func move(_ distance: CGFloat, released: Bool, middle: CGFloat, top: CGFloat, in view: UIView, below bar: UIView, reload: () -> Void) {
        if arrow.isHidden {
            guard distance > 0, !released else { return }
            arrow.show("arrow.clockwise")
            view.insertSubview(arrow, belowSubview: bar)
        }
        if !released, distance > 0 {
            let inside = arrow.move(distance)
            arrow.center = CGPoint(x: middle, y: top + inside - SwipeSign.size / 2)
            return arrow.turn(min(distance / SwipeSign.far, 1))
        }
        if released, arrow.counts { reload() }
        UIView.animate(withDuration: 0.2) { [arrow] in arrow.alpha = 0 } completion: { [arrow] _ in if arrow.alpha == 0 { arrow.isHidden = true } }
    }
}

/// The round sign that comes with a finger. It is filled as soon as letting go counts.
private final class SwipeSign: Glass {
    static let size = 48.0, far = 88.0
    private(set) var counts = false
    private let sign = UIImageView(), feedback = UIImpactFeedbackGenerator(style: .medium)

    init() {
        super.init()
        frame.size = CGSize(width: Self.size, height: Self.size)
        isUserInteractionEnabled = false
        isHidden = true
        sign.frame = bounds
        sign.contentMode = .center
        sign.preferredSymbolConfiguration = .init(pointSize: 18, weight: .semibold)
        contentView.addSubview(sign)
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ symbol: String) {
        counts = false
        look()
        sign.image = UIImage(systemName: symbol)
        sign.transform = .identity
        sign.tintColor = .label
        alpha = 1
        isHidden = false
        feedback.prepare()
    }

    /// How far it is in after this way: slower and slower, so it stays near the edge.
    func move(_ way: CGFloat) -> CGFloat {
        if counts != (way > Self.far) {
            counts.toggle()
            if counts { feedback.impactOccurred() }
            look(tint: counts ? .solen : nil)
        }
        sign.tintColor = counts ? .white : .label
        return (Self.size + 20) * (1 - exp(-way / Self.far * 1.6))
    }

    func turn(_ part: CGFloat) { sign.transform = CGAffineTransform(rotationAngle: (part - 1) * .pi * 1.5) }
}

/// Takes only a finger that comes down at the left or right edge of its view. UIScreenEdgePanGestureRecognizer asks for the edge of the screen,
/// which a window on an iPad need not touch, and does not notice anything in an app that runs inside another one.
private final class EdgePan: UIPanGestureRecognizer {
    private(set) var isLeft = true
    var page: () -> CGRect = { .zero }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        guard let view, let x = touches.first?.location(in: view).x, numberOfTouches == 1, x < page().minX + 20 || x > page().maxX - 20 else { return state = .failed }
        isLeft = x < page().minX + 20
    }
}
