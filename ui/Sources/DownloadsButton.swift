import UIKit

/// The arrow of the downloads. While something is downloaded, a ring around it fills and the percentage takes the place of the arrow.
final class DownloadsButton: UIButton {
    static let symbol = "arrow.down"
    private let track = CAShapeLayer(), ring = CAShapeLayer()
    private var wasRunning = false

    func show(_ transfers: [Transfer]) {
        let running = transfers.filter { $0.state == "running" }, known = running.filter { $0.total > 0 }
        if track.superlayer == nil {
            for line in [track, ring] {
                line.fillColor = nil
                line.lineWidth = 2.5
                line.lineCap = .round
                layer.addSublayer(line)
            }
            ring.strokeEnd = 0
        }
        track.isHidden = running.isEmpty
        ring.isHidden = running.isEmpty
        track.strokeColor = UIColor.tertiarySystemFill.resolvedColor(with: traitCollection).cgColor
        ring.strokeColor = UIColor.solen.resolvedColor(with: traitCollection).cgColor
        guard !running.isEmpty else {
            if wasRunning { configuration?.image = UIImage(systemName: Self.symbol); configuration?.attributedTitle = nil; if #available(iOS 17, *) { imageView?.addSymbolEffect(.bounce) } }
            wasRunning = false
            accessibilityValue = nil
            return
        }
        wasRunning = true
        // Without a size there is nothing to fill: a part of the ring turns around the arrow.
        guard !known.isEmpty else {
            ring.strokeEnd = 0.25
            if ring.animation(forKey: "turn") == nil {
                let turn = CABasicAnimation(keyPath: "transform.rotation.z")
                (turn.toValue, turn.duration, turn.repeatCount, turn.isRemovedOnCompletion) = (2 * Double.pi, 1, .infinity, false)
                ring.add(turn, forKey: "turn")
            }
            return
        }
        ring.removeAnimation(forKey: "turn")
        let part = Double(known.reduce(0) { $0 + $1.received }) / Double(known.reduce(0) { $0 + $1.total })
        ring.strokeEnd = min(max(part, 0.02), 1)
        let text = min(part, 1).formatted(.percent.precision(.fractionLength(0)).rounded(rule: .down))
        accessibilityValue = text
        configuration?.image = nil
        configuration?.contentInsets = .zero
        configuration?.attributedTitle = AttributedString(text, attributes: .init([.font: UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)]))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = min(bounds.width, bounds.height, 48) - 10, box = CGRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side), path = UIBezierPath(arcCenter: CGPoint(x: box.width / 2, y: box.height / 2), radius: box.width / 2, startAngle: -.pi / 2, endAngle: 1.5 * .pi, clockwise: true)
        for line in [track, ring] {
            line.bounds = CGRect(origin: .zero, size: box.size)
            line.position = CGPoint(x: box.midX, y: box.midY)
            line.path = path.cgPath
        }
    }
}
