import UIKit

/// The upper edge of the screen on an iPhone, where the clock is. iOS itself lets the lists of its apps fade out there; a page is
/// no such list, so an empty one lies above it, whose edge iOS draws over what is below. iOS does that only where something lies on the
/// edge. The clock does not count, so an invisible text stands for it. Before iOS 26 the edge is a blurred ground, as in Safari there.
final class EdgeFade: UIView {
    private let faded = UIView(), list = UIScrollView(), line = UIView(), mark = UILabel(), shade = UIView(), end = CAGradientLayer()
    private let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        clipsToBounds = false
        for one in [faded, shade] { addSubview(one) }
        guard #available(iOS 26, *) else { faded.addSubview(blur); return }
        list.contentInsetAdjustmentBehavior = .never
        list.showsVerticalScrollIndicator = false
        list.topEdgeEffect.style = .soft
        mark.text = "0"
        mark.textColor = .clear
        mark.isAccessibilityElement = false
        line.addSubview(mark)
        for one in [list, line] { faded.addSubview(one) }
        let edge = UIScrollEdgeElementContainerInteraction()
        edge.scrollView = list
        edge.edge = .top
        line.addInteraction(edge)
        let steps = (0...16).map { Double($0) / 16 }
        end.colors = steps.map { place in
            let rest = 1 - place
            return UIColor(white: 0, alpha: min(1, 2 * rest * rest * (3 - 2 * rest))).cgColor
        }
        end.locations = steps.map { NSNumber(value: $0) }
        faded.layer.mask = end
    }

    required init?(coder: NSCoder) { fatalError() }

    /// `even`: the whole of it has this colour, otherwise the page fades out below the clock.
    func paint(_ color: UIColor, even: Bool, dark: Bool) {
        shade.backgroundColor = color
        shade.isHidden = !even
        faded.isHidden = even
        overrideUserInterfaceStyle = dark ? .dark : .light
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        for one in [shade, blur] { one.frame = bounds }
        line.frame = bounds
        mark.frame = CGRect(x: 0, y: bounds.midY - 10, width: bounds.width, height: 20)
        list.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 3 * bounds.height)
        list.contentSize = CGSize(width: bounds.width, height: 9 * bounds.height)
        list.contentOffset = CGPoint(x: 0, y: 3 * bounds.height)
        faded.frame = list.frame
        // iOS never ends the fade less than 25 points below the clock. Softened like this, nothing of it is seen from 2 points below on.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        end.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height + 14)
        CATransaction.commit()
    }
}

/// Many websites name a colour for the browser (`theme-color`), mostly that of their header, which then goes on behind the clock. That is
/// right only while the header is there: after it has been scrolled away the page itself fades out behind the clock. Some headers also have
/// another colour than the one that is named. So this watches what is at the upper edge of the page.
@MainActor final class HeaderWatcher {
    private weak var tab: Tab?
    private var address = "", colors = ""
    private var watching: Task<Void, Never>?
    /// The colour of the header; nil if there is none at the upper edge.
    private(set) var header: UIColor?
    var onChange: () -> Void = {}

    /// `named` is the colour that the page names, nil if nobody needs to know; `ground` is the one of its background.
    func look(at tab: Tab?, named: UIColor?, ground: UIColor) {
        func parts(_ color: UIColor) -> String {
            var (red, green, blue, alpha) = (CGFloat(0), CGFloat(0), CGFloat(0), CGFloat(0))
            color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            return "[" + [red, green, blue].map { String(Int(($0 * 255).rounded())) }.joined(separator: ",") + "]"
        }
        let colors = named.map { "\(parts($0)), \(parts(ground))" } ?? ""
        if tab === self.tab, tab?.address == address, colors == self.colors, watching != nil || colors.isEmpty { return }
        watching?.cancel()
        watching = nil
        if tab !== self.tab || colors != self.colors { header = named }
        (self.tab, address, self.colors) = (tab, tab?.address ?? "", colors)
        guard let tab, !colors.isEmpty, tab.canRunScripts else { return }
        watching = Task { [weak self] in
            var known = "null"
            while !Task.isCancelled {
                // The page answers when it is no longer so. Until then nothing runs.
                let seen = await tab.run("(\(Self.change))(\(colors), \(known))") as? [Int]
                guard let self, !Task.isCancelled else { return }
                // The document is gone; the next one calls look(at:named:ground:).
                guard let seen else { return watching = nil }
                known = "\(seen)"
                header = seen.count == 3 ? UIColor(red: CGFloat(seen[0]) / 255, green: CGFloat(seen[1]) / 255, blue: CGFloat(seen[2]) / 255, alpha: 1) : nil
                onChange()
            }
        }
    }

    /// The first thing at the upper edge that has a colour is the header if that is nearer to the named colour than to the background.
    /// Answers its colour, or an empty list, as soon as that is not `known`.
    private static let change = """
    (named, ground, known) => new Promise(done => {
      globalThis.solenHeaderEnd?.();
      const brush = new OffscreenCanvas(1, 1).getContext('2d', { willReadFrequently: true }), read = new Map();
      const parts = text => {
        if (!read.has(text)) { brush.clearRect(0, 0, 1, 1); brush.fillStyle = text; brush.fillRect(0, 0, 1, 1); read.set(text, [...brush.getImageData(0, 0, 1, 1).data]); }
        return read.get(text);
      };
      const far = (one, other) => one.reduce((sum, part, i) => sum + Math.abs(part - other[i]), 0);
      const header = () => {
        for (const one of document.elementsFromPoint(innerWidth / 2, 1)) {
          const color = parts(getComputedStyle(one).backgroundColor);
          if (color[3] > 127) return far(named, color) < far(ground, color) ? color.slice(0, 3) : [];
        }
        return [];
      };
      let asked = 0;
      const look = () => { asked = 0; const now = header(); if (String(now) !== String(known) || !known) { end(); done(now); } };
      const soon = () => { asked ||= requestAnimationFrame(look); };
      const end = globalThis.solenHeaderEnd = () => { cancelAnimationFrame(asked); removeEventListener('scroll', soon, true); removeEventListener('load', soon); };
      addEventListener('scroll', soon, { capture: true, passive: true });
      addEventListener('load', soon);
      soon();
    })
    """
}
