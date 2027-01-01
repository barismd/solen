import SwiftUI
import UIKit

/// Behind the puzzle button: all extensions that are on. A tap uses one; the dots beside it or a long press offer the rest.
struct ExtensionMenu: View {
    @ObservedObject var extensions: Extensions
    let isPrivate: Bool
    /// How many buttons fit beside the address, whichever way the device is held.
    let limit: Int
    let run: (@escaping () -> Void) -> Void
    let menu: (Extension) -> [UIMenuElement]
    let show: (Extension) -> Void
    let manage: () -> Void
    /// Gets the height of the content, whenever it changes.
    let resized: (CGFloat) -> Void

    static let row = 52.0
    /// The same numbers as in the view below.
    static func height(_ count: Int) -> CGFloat { 32 + (count == 0 ? 0 : CGFloat(count) * row + 14) + 2 * 46 }

    private var shown: [Extension] { extensions.observers(private: isPrivate) }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if !shown.isEmpty { card { ForEach(Array(shown.enumerated()), id: \.element.id) { index, one in line(one, first: index == 0) } } }
                card {
                    Button { run(manage) } label: { plain("Manage Extensions", "puzzlepiece.extension", first: true) }
                    Button { run(extensions.openStore) } label: { plain("Open the Chrome Web Store", "bag", first: false) }
                }
                .buttonStyle(.plain)
            }
            .padding(16)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { resized($0) }
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func line(_ one: Extension, first: Bool) -> some View {
        let look = extensions.look(of: one), usable = one.actionKey != nil && look.enabled, pinned = extensions.isPinned(one)
        return HStack(spacing: 12) {
            Image(uiImage: extensions.picture(look, size: 30)).frame(width: 30)
            Text(one.name).lineLimit(1)
            Spacer(minLength: 0)
            if pinned { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.tertiary) }
            Image(systemName: "ellipsis").foregroundStyle(.secondary).frame(width: 40)
        }
        .padding(.leading, 14).padding(.trailing, 4)
        .frame(height: Self.row)
        .overlay(alignment: .top) { if !first { Divider().padding(.leading, 56) } }
        .overlay {
            HStack(spacing: 0) {
                // One without a button of its own, or not for this page: its settings are what a tap can show.
                MenuButton(items: { menu(one) }) { run { if usable { extensions.click(one) } else { show(one) } } }
                    .accessibilityLabel(look.title.isEmpty ? one.name : look.title).accessibilityValue(look.badge)
                MenuButton(items: { menu(one) }, tap: nil).frame(width: 48).accessibilityLabel(L("More") + ", " + one.name)
            }
        }
        .opacity(usable ? 1 : 0.6)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0, content: content).background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 18)).clipShape(.rect(cornerRadius: 18))
    }

    private func plain(_ name: String, _ symbol: String, first: Bool) -> some View {
        HStack(spacing: 12) { Image(systemName: symbol).frame(width: 30); Text(L(name)); Spacer(minLength: 0) }
            .padding(.horizontal, 14).frame(height: 46).contentShape(.rect)
            .overlay(alignment: .top) { if !first { Divider().padding(.leading, 56) } }
            .hoverEffect()
    }
}

/// An invisible button with a UIKit menu, as extensions describe theirs with submenus and states. Without `tap` the menu opens at once.
private struct MenuButton: UIViewRepresentable {
    let items: () -> [UIMenuElement]
    let tap: (() -> Void)?

    final class Coordinator { var content: MenuButton; init(_ content: MenuButton) { self.content = content } }
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIButton {
        let button = HighlightButton(type: .custom), coordinator = context.coordinator
        button.menu = UIMenu(children: [UIDeferredMenuElement.uncached { done in done(coordinator.content.items()) }])
        button.showsMenuAsPrimaryAction = tap == nil
        button.addAction(UIAction { _ in coordinator.content.tap?() }, for: .touchUpInside)
        return button
    }
    func updateUIView(_ button: UIButton, context: Context) { context.coordinator.content = self }

    private final class HighlightButton: UIButton {
        override var isHighlighted: Bool { didSet { backgroundColor = isHighlighted ? .tertiarySystemFill : .clear } }
    }
}

extension BrowserController {
    /// How many pinned extensions have a button. The short side of the screen decides, so that turning the device changes nothing.
    var pinLimit: Int {
        guard traitCollection.userInterfaceIdiom == .pad else { return 1 }
        // A narrow window beside another app is not the whole screen.
        if view.bounds.width < 600 { return 1 }
        let screen = view.window?.windowScene?.screen.bounds.size ?? view.bounds.size, side = min(screen.width, screen.height)
        return side >= 1000 ? 6 : side >= 800 ? 5 : 4
    }

    func showExtensionMenu() {
        guard presentedViewController == nil, let tab = model.current else { return }
        let extensions = model.extensions, run: (@escaping () -> Void) -> Void = { [weak self] action in self?.dismiss(animated: true, completion: action) }
        let count = extensions.observers(private: tab.isPrivate).count
        showMenu(width: 340, height: ExtensionMenu.height(count), from: extensionBar.arrangedSubviews.last ?? menuButton) { resized in
            ExtensionMenu(extensions: extensions, isPrivate: tab.isPrivate, limit: pinLimit, run: run, menu: { [weak self] in self?.wholeMenu($0.id, run: run) ?? [] }, show: { [weak self] in self?.showExtension($0.id) }, manage: { [weak self] in self?.showPanel(.extensions) }, resized: resized)
        }
    }
}
