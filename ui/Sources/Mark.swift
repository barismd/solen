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

/// The first start: the address bar bends into the mark, then the user chooses a search engine, and Solen offers its fast mode.
struct Welcome: View {
    let model: Model
    let done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var bend = 0.0
    @State private var named = false
    /// What the bar says before it bends.
    @State private var written = true
    private enum Step { case hello, search, fast }
    @State private var step = Step.hello

    private func next() { if FastMode.state != nil, FastMode.choice == nil { withAnimation(.snappy) { step = .fast } } else { done() } }

    var body: some View {
        ZStack {
            Color(.solenGround).ignoresSafeArea()
            if step == .fast {
                FastModeSetup(first: true, done: done).transition(.move(edge: .trailing).combined(with: .opacity))
            } else if step == .search {
                SearchEngineChoice(model: model, done: next).transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)).combined(with: .opacity))
            } else {
                VStack(spacing: 8) {
                    Mark(bend: bend).fill(Color(.solenLine)).frame(minHeight: 60, maxHeight: 230)
                        .overlay {
                            HStack(spacing: 9) { Image(systemName: "magnifyingglass"); Text(verbatim: "Solen"); Spacer(minLength: 0) }
                                .font(.system(size: 19, weight: .semibold, design: .rounded)).foregroundStyle(Color(.solenGround)).padding(.horizontal, 14).opacity(written && !still ? 1 : 0)
                        }
                        .accessibilityHidden(true)
                    Text(verbatim: "Solen").font(.system(size: 44, weight: .semibold, design: .rounded)).opacity(named ? 1 : 0)
                    Text(L("The real Chromium, on your device.")).foregroundStyle(.secondary).multilineTextAlignment(.center).opacity(named ? 1 : 0)
                }
                .padding(24).frame(maxWidth: 480, maxHeight: .infinity)
                // Who does not want to wait for the end of it taps.
                .contentShape(.rect)
                .onTapGesture { withAnimation(.snappy) { (written, bend, named) = (false, 1, true) } }
                .safeAreaInset(edge: .bottom) {
                    Button { withAnimation(.snappy) { step = .search } } label: { Text(L("Start")).frame(maxWidth: .infinity) }
                        .buttonStyle(.glassProminent).controlSize(.extraLarge).buttonBorderShape(.capsule).padding(20).frame(maxWidth: 480).opacity(named ? 1 : 0)
                }
            }
        }
        .tint(Color(.solen))
        .onAppear {
            withAnimation(still ? nil : .easeIn(duration: 0.3).delay(1.1)) { written = false }
            withAnimation(still ? nil : .easeInOut(duration: 1.7).delay(1.2)) { bend = 1 }
            withAnimation(still ? nil : .easeOut(duration: 0.6).delay(2.6)) { named = true }
        }
    }
}

/// Asked once; the settings have the same list, and room for own ones.
private struct SearchEngineChoice: View {
    @ObservedObject var model: Model
    let done: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Image(systemName: "magnifyingglass").font(.system(size: 48, weight: .semibold)).foregroundStyle(.tint).frame(height: 72).accessibilityHidden(true)
                Text(L("Choose Your Search Engine")).font(.largeTitle.bold()).multilineTextAlignment(.center)
                VStack(spacing: 0) {
                    ForEach(SearchEngine.known) { one in
                        if one.id != SearchEngine.known.first?.id { Divider().padding(.leading, 56) }
                        SearchEngineRow(model: model, one: one).padding(.horizontal, 16).frame(height: 54)
                    }
                }
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 22))
                Text(L("You can change it at any time in the settings.")).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(28).frame(maxWidth: 480).frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            Button(action: done) { Text(L("Continue")).frame(maxWidth: .infinity) }
                .buttonStyle(.glassProminent).controlSize(.extraLarge).buttonBorderShape(.capsule).padding(20).frame(maxWidth: 480)
        }
    }
}
