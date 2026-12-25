import SwiftUI

extension UIColor {
    private convenience init(hex: Int) { self.init(red: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1) }
    private static func pair(_ light: Int, _ dark: Int) -> UIColor { UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) } }
    /// The colours of the mark (brand/make.py): fjord on white by day, cream on fjord by night.
    static let solenLine = pair(0x33505f, 0xf0e3cb)
    static let solenGround = pair(0xffffff, 0x33505f)
    /// For buttons and marked things; white text stays readable on it.
    static let solen = pair(0x33505f, 0x5f8ba1)
}

/// Solen's mark, a double spiral in one line. At `bend` 0 it is the straight address bar, as wide as the frame.
struct Mark: Shape {
    var bend = 1.0
    var animatableData: Double { get { bend } set { bend = newValue } }

    private struct Piece { let angle, length: Double }
    /// The direction of every piece of the line, without jumps by whole turns.
    private static let pieces: [Piece] = {
        let upper = (0...240).map { i -> CGPoint in
            let k = Double(i) / 240, angle = .pi / 2 + (1 - k) * 1.3 * 2 * .pi, r = 11.5 + 23.5 * pow(k, 1.15)
            return CGPoint(x: r * cos(angle), y: r * sin(angle) - 35)
        }
        let line = upper + upper.dropLast().reversed().map { CGPoint(x: -$0.x, y: -$0.y) }
        var last = 0.0
        return zip(line, line.dropFirst()).enumerated().map { index, ends in
            let x = ends.1.x - ends.0.x, y = ends.1.y - ends.0.y
            var angle = atan2(y, x) - 0.3
            while index > 0, angle - last > .pi { angle -= 2 * .pi }
            while index > 0, angle - last < -.pi { angle += 2 * .pi }
            last = angle
            return Piece(angle: angle, length: hypot(x, y))
        }
    }()
    private static let length = pieces.reduce(0) { $0 + $1.length }
    private static let flat = (pieces.reduce(0) { $0 + $1.angle * $1.length } / length / .pi).rounded() * .pi

    func path(in rect: CGRect) -> Path {
        let unit = rect.height / 184, thick = 32 + (11 - 32) * bend, bar = max(rect.width / unit - 32, 1)
        let stretch = bar / Self.length + (1 - bar / Self.length) * pow(max(bend, 0), 0.6)
        var point = CGPoint.zero, path = Path()
        path.move(to: point)
        for piece in Self.pieces {
            let angle = Self.flat + (piece.angle - Self.flat) * bend
            point.x += piece.length * stretch * cos(angle)
            point.y += piece.length * stretch * sin(angle)
            path.addLine(to: point)
        }
        let box = path.boundingRect
        return path.applying(CGAffineTransform(translationX: -box.midX, y: -box.midY).concatenating(CGAffineTransform(scaleX: unit, y: unit)).concatenating(CGAffineTransform(translationX: rect.midX, y: rect.midY)))
            .strokedPath(StrokeStyle(lineWidth: thick * unit, lineCap: .round, lineJoin: .round))
    }
}

/// The first start: the address bar bends into the mark, then Solen offers its fast mode.
struct Welcome: View {
    let done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var bend = 0.0
    @State private var named = false
    @State private var asking = false

    var body: some View {
        ZStack {
            Color(.solenGround).ignoresSafeArea()
            if asking {
                FastModeSetup(first: true, done: done).transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                VStack(spacing: 8) {
                    Mark(bend: bend).fill(Color(.solenLine)).frame(height: 230).accessibilityHidden(true)
                    Text(verbatim: "Solen").font(.system(size: 44, weight: .semibold, design: .rounded)).opacity(named ? 1 : 0)
                    Text(L("The real Chromium, on your device.")).foregroundStyle(.secondary).multilineTextAlignment(.center).opacity(named ? 1 : 0)
                }
                .frame(maxWidth: 420).padding(24)
                .safeAreaInset(edge: .bottom) {
                    Button { if FastMode.state != nil, FastMode.choice == nil { withAnimation(.snappy) { asking = true } } else { done() } } label: { Text(L("Start")).frame(maxWidth: .infinity) }
                        .buttonStyle(.glassProminent).controlSize(.extraLarge).buttonBorderShape(.capsule).padding(20).frame(maxWidth: 480).opacity(named ? 1 : 0)
                }
            }
        }
        .tint(Color(.solen))
        .onAppear {
            withAnimation(still ? nil : .easeInOut(duration: 1.7).delay(0.5)) { bend = 1 }
            withAnimation(still ? nil : .easeOut(duration: 0.6).delay(1.9)) { named = true }
        }
    }
}
