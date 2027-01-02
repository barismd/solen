import SwiftUI
import UIKit

// What differs between versions of iOS, in one place. Everything else is written for the newest one; `LOW` in ui/build.sh is the
// oldest, and the compiler names whatever is missing there.

/// A round piece of the bars: Liquid Glass, before iOS 26 the blurred ground that bars had there.
class Glass: UIVisualEffectView {
    private let most: CGFloat

    init(touchable: Bool = false, tint: UIColor? = nil, most: CGFloat = .infinity) {
        self.most = most
        super.init(effect: nil)
        look(touchable: touchable, tint: tint)
        if #available(iOS 26, *) { cornerConfiguration = most.isFinite ? .capsule(maximumRadius: most) : .capsule() } else { clipsToBounds = true }
    }

    required init?(coder: NSCoder) { fatalError() }

    func look(touchable: Bool = false, tint: UIColor? = nil) {
        if #available(iOS 26, *) {
            let glass = UIGlassEffect(style: .regular)
            (glass.isInteractive, glass.tintColor) = (touchable, tint)
            effect = glass
        } else {
            effect = UIBlurEffect(style: .systemMaterial)
            contentView.backgroundColor = tint
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if #unavailable(iOS 26) { layer.cornerRadius = min(bounds.height / 2, most) }
    }
}

extension UIButton.Configuration {
    static func bar() -> Self {
        if #available(iOS 26, *) { return .glass() }
        var look = plain()
        look.background.visualEffect = UIBlurEffect(style: .systemMaterial)
        look.cornerStyle = .capsule
        return look
    }
}

extension UIColor {
    /// For something that shines through on glass. Without glass nothing blurs the page behind it.
    static var overGlass: UIColor { if #available(iOS 26, *) { .secondarySystemBackground.withAlphaComponent(0.72) } else { .secondarySystemBackground } }
}

extension UIHostingController {
    /// Which parts of the edge its view stays out of.
    func keepsTo(_ regions: SafeAreaRegions) { if #available(iOS 16.4, *) { safeAreaRegions = regions } else if regions.isEmpty { _disableSafeArea = true } }
}

/// Before iOS 17 only views learn that iOS turned dark. This one lies in the window, which a private tab does not darken.
final class StyleWatcher: UIView {
    private let onChange: () -> Void
    init(_ onChange: @escaping () -> Void) { self.onChange = onChange; super.init(frame: .zero); isHidden = true }
    required init?(coder: NSCoder) { fatalError() }
    override func traitCollectionDidChange(_ before: UITraitCollection?) {
        super.traitCollectionDidChange(before)
        if before?.userInterfaceStyle != traitCollection.userInterfaceStyle { onChange() }
    }
}

/// A symbol, or the one that stood for it on versions of iOS without it.
func sign(_ symbol: String, or old: String) -> String { UIImage(systemName: symbol) == nil ? old : symbol }

/// Room between two things in a bar. Before iOS 26 those at the top have no common ground that it would divide.
struct Gap: ToolbarContent {
    let placement: ToolbarItemPlacement
    var fixed = false
    var body: some ToolbarContent {
        if #available(iOS 26, *) { ToolbarSpacer(fixed ? .fixed : .flexible, placement: placement) } else { ToolbarItem(placement: placement) { if !fixed { Spacer() } } }
    }
}

/// Instead of an empty list.
struct Nothing: View {
    let title: String, symbol: String
    var text: String?
    init(_ title: String, _ symbol: String, _ text: String? = nil) { (self.title, self.symbol, self.text) = (title, symbol, text) }

    var body: some View {
        if #available(iOS 17, *) { ContentUnavailableView(title, systemImage: symbol, description: text.map { Text($0) }) } else {
            VStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 48)).foregroundStyle(.secondary).padding(.bottom, 6)
                Text(title).font(.title2.bold())
                if let text { Text(text).font(.subheadline).foregroundStyle(.secondary) }
            }
            .multilineTextAlignment(.center).padding(32).frame(maxWidth: .infinity, maxHeight: .infinity).accessibilityElement(children: .combine).allowsHitTesting(false)
        }
    }
}

extension View {
    /// Before iOS 26 a button over a page needs a ground of its own.
    @ViewBuilder func floats() -> some View { if #available(iOS 26, *) { self } else { buttonBorderShape(.capsule).background(.regularMaterial, in: .capsule) } }
    @ViewBuilder func barButton(prominent: Bool = false) -> some View {
        if #available(iOS 26, *) { if prominent { buttonStyle(.glassProminent) } else { buttonStyle(.glass) } } else if prominent { buttonStyle(.borderedProminent) } else { buttonStyle(.bordered) }
    }
    @ViewBuilder func largest() -> some View { if #available(iOS 17, *) { controlSize(.extraLarge) } else { controlSize(.large) } }
    @ViewBuilder func bouncesOnlyIfNeeded() -> some View { if #available(iOS 16.4, *) { scrollBounceBehavior(.basedOnSize) } else { self } }
    @ViewBuilder func changesSymbol() -> some View { if #available(iOS 17, *) { contentTransition(.symbolEffect(.replace)) } else { self } }
    @ViewBuilder func pulses(_ on: Bool) -> some View { if #available(iOS 17, *) { symbolEffect(.pulse, isActive: on) } else { self } }
    /// `action` gets the new value. It must use that one: before iOS 17 everything else it sees is from before the change.
    @ViewBuilder func whenChanged<Value: Equatable>(_ value: Value, _ action: @escaping (Value) -> Void) -> some View {
        if #available(iOS 17, *) { onChange(of: value) { _, new in action(new) } } else { onChange(of: value, perform: action) }
    }
}
