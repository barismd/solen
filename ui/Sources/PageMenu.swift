import SwiftUI
import UIKit

/// Everything the menu can offer. The user decides which of them are buttons, which are in the list and which stay under “More Tools”.
enum Command: String, CaseIterable, Identifiable, Codable {
    case downloads, history, settings
    case share, bookmark, bookmarks, addReading, reading, notifications, find, translate, reader, split, zoom, desktop, site, print
    case homeScreen, apps, openInApp, extensions, savePage, tools, safari, clear, passwords
    var id: String { rawValue }

    static let buttons: [Command] = [.downloads, .history, .settings]
    static let list: [Command] = [.share, .bookmark, .bookmarks, .reading, .notifications, .find, .translate, .reader, .split, .zoom, .desktop, .site, .print]
    /// Its row in the list has a control, which has no room on a button.
    var canBeButton: Bool { self != .zoom && self != .split }
}

/// Where the user wants the commands. New ones of later versions appear under “More Tools”.
struct MenuPlan: Codable, Equatable {
    var buttons = Command.buttons, list = Command.list
    var more: [Command] { Command.allCases.filter { !buttons.contains($0) && !list.contains($0) } }

    init() {}
    /// Commands that this version does not know any more are left out; the rest stays as the user arranged it.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        buttons = try values.decode([String].self, forKey: .buttons).compactMap(Command.init)
        list = try values.decode([String].self, forKey: .list).compactMap(Command.init)
    }

    static var saved: MenuPlan {
        get { UserDefaults.standard.data(forKey: "menu").flatMap { try? JSONDecoder().decode(MenuPlan.self, from: $0) } ?? MenuPlan() }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "menu") }
    }
}

/// A command as it stands in the menu of the shown page.
struct Choice {
    var title: String
    var symbol: String
    var on = false
    var possible = true
    var action: () -> Void
    /// Tabs to choose from instead of an action.
    var tabs: [Tab] = []
}

struct PageMenu: View {
    @ObservedObject var model: Model
    /// Nil for a command that this page or engine does not know.
    let choice: (Command) -> Choice?
    /// What is only there at times, such as the end of a recording.
    let special: [Choice]
    let showBeside: (Tab) -> Void
    let enterFullscreen: () -> Void
    /// Closes the menu, then runs the action.
    let run: (@escaping () -> Void) -> Void
    /// Gets the height of the content, whenever it changes.
    let resized: (CGFloat) -> Void
    @State private var plan = MenuPlan.saved
    @State private var showsMore = false
    @State private var editing = false
    @State private var zoom = 1.0

    var body: some View {
        ScrollViewReader { place in ScrollView {
            VStack(spacing: 14) {
                let buttons = plan.buttons.compactMap { command in choice(command).map { (command, $0) } }
                if !buttons.isEmpty {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                        ForEach(buttons, id: \.0) { _, choice in button(choice) }
                    }
                }
                if !special.isEmpty { card { ForEach(Array(special.enumerated()), id: \.offset) { index, choice in row(choice, first: index == 0) } } }
                rows(plan.list)
                card {
                    if plan.more.contains(where: { choice($0) != nil }) {
                        line(first: true) {
                            withAnimation(.snappy) { showsMore.toggle() }
                            // What appeared is below the edge on most screens.
                            if showsMore { Task { try? await Task.sleep(for: .milliseconds(60)); withAnimation(.snappy) { place.scrollTo("end", anchor: .bottom) } } }
                        } label: {
                            Label(L("More Tools"), systemImage: "ellipsis.circle")
                            Spacer()
                            Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).rotationEffect(.degrees(showsMore ? 180 : 0))
                        }
                        if showsMore { content(plan.more, first: false) }
                    }
                    line(first: false) { editing = true } label: { Label(L("Edit Menu"), systemImage: "square.and.pencil"); Spacer() }
                }
            }
            .padding(16)
            .id("end")
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { resized($0) }
        }
        .bouncesOnlyIfNeeded() }
        .onAppear { zoom = model.current?.zoom ?? 1 }
        .sheet(isPresented: $editing) { MenuEditor(plan: $plan, splits: model.fitsTwo, name: { choice($0)?.title ?? Self.name($0) }) }
    }

    private func button(_ choice: Choice) -> some View {
        Button { run(choice.action) } label: {
            // One line everywhere: then symbols and texts of all buttons are at the same height, in the middle.
            VStack(spacing: 6) {
                Image(systemName: choice.symbol).font(.title3).frame(width: 30, height: 26)
                Text(choice.title).font(.caption).lineLimit(1).minimumScaleFactor(0.75).allowsTightening(true)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity).frame(height: 74)
            .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 18))
            .contentShape(.rect(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .disabled(!choice.possible)
        .opacity(choice.possible ? 1 : 0.35)
        .hoverEffect()
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0, content: content).background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 18)).clipShape(.rect(cornerRadius: 18))
    }

    private func line<Label: View>(first: Bool, _ action: @escaping () -> Void, @ViewBuilder label: () -> Label) -> some View {
        Button(action: action) { HStack(spacing: 10, content: label).labelStyle(Aligned()).padding(.horizontal, 16).frame(minHeight: 42).contentShape(.rect) }
            .buttonStyle(.plain)
            .overlay(alignment: .top) { if !first { Divider().padding(.leading, 52) } }
            .hoverEffect()
    }

    private func row(_ choice: Choice, first: Bool) -> some View {
        line(first: first) { run(choice.action) } label: {
            Label(choice.title, systemImage: choice.symbol).lineLimit(1)
            Spacer(minLength: 0)
            if choice.on { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint) }
        }
        .labelStyle(Aligned())
        .disabled(!choice.possible)
        .opacity(choice.possible ? 1 : 0.35)
    }

    @ViewBuilder private func rows(_ commands: [Command]) -> some View {
        if commands.contains(where: { choice($0) != nil }) { card { content(commands, first: true) } }
    }

    @ViewBuilder private func content(_ commands: [Command], first: Bool) -> some View {
        let there = commands.filter { choice($0) != nil }
        ForEach(there) { command in
            let isFirst = first && command == there.first
            if let choice = choice(command) {
                if command == .zoom { zoomRow(first: isFirst) } else if !choice.tabs.isEmpty || command == .split && !choice.on { splitRow(choice, first: isFirst) } else { row(choice, first: isFirst) }
            }
        }
    }

    private func splitRow(_ choice: Choice, first: Bool) -> some View {
        Menu {
            Button(L("New Tab"), systemImage: "plus") { run(choice.action) }
            ForEach(choice.tabs) { tab in Button { run { showBeside(tab) } } label: { Label { Text(tab.name) } icon: { if let icon = tab.icon { Image(uiImage: icon) } } } }
        } label: {
            HStack(spacing: 10) {
                Label(choice.title, systemImage: choice.symbol)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.footnote).foregroundStyle(.secondary)
            }
            .labelStyle(Aligned())
            .padding(.horizontal, 16).frame(minHeight: 42).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { if !first { Divider().padding(.leading, 52) } }
    }

    private func zoomRow(first: Bool) -> some View {
        HStack(spacing: 10) {
            Label(L("Page Zoom"), systemImage: "textformat.size").lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                size("minus", L("Smaller")) { $0.changeZoom(by: -1) }
                Button { change { $0.setZoom(1) } } label: { Text(zoom, format: .percent.precision(.fractionLength(0))).font(.subheadline).monospacedDigit().frame(width: 48, height: 34) }.accessibilityHint(L("Actual Size"))
                size("plus", L("Larger")) { $0.changeZoom(by: 1) }
            }
            .buttonStyle(.plain)
            .background(Color(.tertiarySystemFill), in: .capsule)
            Button { run(enterFullscreen) } label: { Image(systemName: "arrow.up.left.and.arrow.down.right").font(.subheadline).frame(width: 40, height: 34).background(Color(.tertiarySystemFill), in: .capsule).contentShape(.capsule) }
                .buttonStyle(.plain).accessibilityLabel(L("Full Screen"))
        }
        .labelStyle(Aligned())
        .padding(.leading, 16).padding(.trailing, 10).frame(minHeight: 42)
        .overlay(alignment: .top) { if !first { Divider().padding(.leading, 52) } }
    }

    private func size(_ symbol: String, _ name: String, _ action: @escaping (Tab) -> Void) -> some View {
        Button { change(action) } label: { Image(systemName: symbol).frame(width: 36, height: 34).contentShape(.rect) }.accessibilityLabel(name)
    }

    private func change(_ action: (Tab) -> Void) {
        guard let tab = model.current else { return }
        action(tab)
        zoom = tab.zoom ?? 1
    }

    /// Such an address goes to Safari itself, whatever the default browser is.
    static func inSafari(_ address: String) -> URL? { address.hasPrefix("http://") || address.hasPrefix("https://") ? URL(string: "x-safari-" + address) : nil }

    /// For the editor: names of commands that the shown page does not have.
    static func name(_ command: Command) -> String {
        switch command {
        case .share: L("Share")
        case .bookmarks: L("Bookmarks")
        case .reading: L("Reading List")
        case .history: L("History")
        case .downloads: L("Downloads")
        case .notifications: L("Notifications")
        case .extensions: L("Extensions")
        case .apps: L("Apps")
        case .openInApp: L("Open in App")
        case .settings: L("Settings")
        case .bookmark: L("Add Bookmark")
        case .addReading: L("Add to Reading List")
        case .homeScreen: L("Add to Home Screen")
        case .find: L("Find on Page")
        case .reader: L("Reader")
        case .translate: L("Translate Page")
        case .split: L("Split View")
        case .zoom: L("Page Zoom")
        case .desktop: L("Desktop Site")
        case .site: L("Website Settings")
        case .print: L("Print or Save as PDF")
        case .savePage: L("Save Page")
        case .tools: L("Developer Tools")
        case .safari: L("Open in Safari")
        case .clear: L("Clear Data")
        case .passwords: L("Passwords")
        }
    }

    static func symbol(_ command: Command) -> String {
        switch command {
        case .share: "square.and.arrow.up"
        case .bookmarks: "book"
        case .reading: "list.bullet.rectangle"
        case .history: "clock"
        case .downloads: "arrow.down.circle"
        case .notifications: "bell"
        case .extensions: "puzzlepiece.extension"
        case .apps: "square.grid.2x2"
        case .openInApp: "arrow.up.forward.app"
        case .settings: "gearshape"
        case .bookmark: "bookmark"
        case .addReading: "eyeglasses"
        case .homeScreen: "plus.app"
        case .find: "magnifyingglass"
        case .reader: "doc.plaintext"
        case .translate: sign("translate", or: "character.bubble")
        case .split: "rectangle.split.2x1"
        case .zoom: "textformat.size"
        case .desktop: "desktopcomputer"
        case .site: "slider.horizontal.3"
        case .print: "printer"
        case .savePage: "square.and.arrow.down"
        case .tools: "hammer"
        case .safari: "safari"
        case .clear: "trash"
        case .passwords: "key"
        }
    }
}

/// Symbols of different widths, texts below each other.
struct Aligned: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { HStack(spacing: 12) { configuration.icon.frame(width: 24); configuration.title } }
}

/// One list with three parts. A row can be dragged from any part to any other, or sent there with the menu at its end.
private struct MenuEditor: View {
    @Binding var plan: MenuPlan
    /// Without room for two pages there is no such command.
    let splits: Bool
    let name: (Command) -> String
    @Environment(\.dismiss) private var dismiss

    private enum Part: String, CaseIterable { case buttons = "Buttons", list = "List", more = "More Tools" }
    private enum Row: Hashable { case head(Part), command(Command) }

    private var rows: [Row] { [.head(.buttons)] + plan.buttons.map(Row.command) + [.head(.list)] + plan.list.map(Row.command) + [.head(.more)] + plan.more.map(Row.command) }
    private var shownRows: [Row] { splits ? rows : rows.filter { $0 != .command(.split) } }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(shownRows, id: \.self) { row in
                        switch row {
                        case .head(let part): Text(L(part.rawValue)).font(.headline).padding(.top, 6).listRowSeparator(.hidden, edges: .top).moveDisabled(true)
                        case .command(let command): line(command)
                        }
                    }
                    .onMove(perform: move)
                } footer: { Text(L("Drag rows between the sections. Page Zoom and Split View have their own controls and stay in a list.")) }
                Section { Button(L("Reset")) { withAnimation { plan = MenuPlan() } }.disabled(plan == MenuPlan()) }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle(L("Edit Menu"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Done")) { dismiss() } } }
        }
        .whenChanged(plan) { MenuPlan.saved = $0 }
    }

    private func part(of command: Command) -> Part { plan.buttons.contains(command) ? .buttons : plan.list.contains(command) ? .list : .more }

    private func line(_ command: Command) -> some View {
        HStack {
            Label(name(command), systemImage: PageMenu.symbol(command)).labelStyle(Aligned())
            Spacer(minLength: 0)
            Menu {
                ForEach(Part.allCases.filter { $0 != part(of: command) && ($0 != .buttons || command.canBeButton) }, id: \.self) { part in
                    Button(L(part.rawValue)) { withAnimation { put(command, in: part) } }
                }
            } label: { Image(systemName: "arrow.up.arrow.down").foregroundStyle(.secondary).frame(width: 36, height: 30).contentShape(.rect) }
                .accessibilityLabel(L("Move to"))
        }
    }

    private func put(_ command: Command, in part: Part) {
        plan.buttons.removeAll { $0 == command }
        plan.list.removeAll { $0 == command }
        switch part {
        case .buttons: plan.buttons.append(command)
        case .list: plan.list.append(command)
        case .more: break
        }
    }

    private func move(_ from: IndexSet, _ to: Int) {
        var rows = shownRows
        // Nothing stands before the first heading.
        rows.move(fromOffsets: from, toOffset: max(to, 1))
        var new = MenuPlan(), part = Part.buttons
        (new.buttons, new.list) = ([], [])
        for row in rows {
            switch row {
            case .head(let next): part = next
            case .command(let command):
                if part == .buttons, !command.canBeButton { new.list.insert(command, at: 0) } else if part == .buttons { new.buttons.append(command) } else if part == .list { new.list.append(command) }
            }
        }
        if !splits, let place = plan.list.firstIndex(of: .split) { new.list.insert(.split, at: min(place, new.list.count)) }
        plan = new
    }
}

extension UIViewController {
    /// On a turned iPhone a sheet would become the whole screen, and there would be no way to pull it down.
    func staysSheet() {
        let small = modalPresentationStyle == .popover, sheet = small ? popoverPresentationController?.adaptiveSheetPresentationController : sheetPresentationController
        sheet?.prefersEdgeAttachedInCompactHeight = true
        sheet?.widthFollowsPreferredContentSizeWhenEdgeAttached = small
    }
}

extension UIViewController {
    /// A touch beside a popover closes it and does nothing else. iOS gives such a touch to what is below, and closes the popover only if nothing
    /// there takes the touch first. A page sometimes did: a link was followed, and the popover stayed.
    func closesBeside() {
        // An alert answers its question itself.
        guard !(self is UIAlertController), modalPresentationStyle == .popover, presentingViewController?.traitCollection.horizontalSizeClass == .regular || self is ExtensionPage,
              let room = presentationController?.containerView, let shown = room.subviews.last(where: { view.isDescendant(of: $0) }), !room.subviews.contains(where: { $0 is Beside }) else { return }
        let beside = Beside(frame: room.bounds)
        beside.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        beside.close = { [weak self] in
            guard let self, !isBeingDismissed, let below = presentingViewController else { return }
            let presentation = presentationController
            below.dismiss(animated: true) {
                // iOS tells these only when it closes something itself.
                if let presentation { presentation.delegate?.presentationControllerDidDismiss?(presentation) }
                (self as? UIActivityViewController)?.completionWithItemsHandler?(nil, false, nil, nil)
            }
        }
        room.insertSubview(beside, belowSubview: shown)
    }
}

private final class Beside: UIView {
    var close: () -> Void = {}
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { close() }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { close() }
}

/// iOS lets every sheet be pulled above its height and springs it back, with an empty strip below the content. A sheet that shows all it has
/// stays where it is: a drag that begins upwards is taken from the sheet. Content that scrolls still gets it, and downwards the sheet closes.
final class StopAtTop: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private weak var content: UIView?
    private var start: CGPoint?

    static func hold(_ shown: UIViewController) {
        guard var all = shown.view, all.window != nil else { return }
        let stop = StopAtTop()
        stop.content = all
        stop.cancelsTouchesInView = false
        stop.delaysTouchesEnded = false
        stop.delegate = stop
        // The bar to pull at is beside the content, not in it.
        while let next = all.superview, !(next is UIWindow) { all = next }
        all.addGestureRecognizer(stop)
        rest(all, beside: shown.view)
    }

    /// Since iOS 26 the glass of a sheet also gives way to the finger: all of it grows by a few points and shrinks back.
    private static func rest(_ view: UIView, beside content: UIView) {
        guard view !== content else { return }
        for one in view.interactions where NSStringFromClass(type(of: one)).contains("FlexInteraction") { view.removeInteraction(one) }
        view.subviews.forEach { rest($0, beside: content) }
    }

    private func isOfSheet(_ other: UIGestureRecognizer) -> Bool {
        guard other is UIPanGestureRecognizer, let place = other.view, let content, place !== content else { return false }
        return content.isDescendant(of: place)
    }

    override func reset() { start = nil }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if start == nil, numberOfTouches == 1 { start = location(in: nil) } else if state == .possible { state = .failed }
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .possible, let start else { return }
        let now = location(in: nil), way = CGPoint(x: now.x - start.x, y: now.y - start.y)
        // Decided before the sheet begins to move, which it does after ten points.
        guard abs(way.x) > 4 || abs(way.y) > 4 else { return }
        state = way.y < 0 && abs(way.y) > abs(way.x) ? .began : .failed
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { state = state == .possible ? .failed : .ended }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = state == .possible ? .failed : .cancelled }

    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { isOfSheet(other) }
    func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { !isOfSheet(other) }
}

// MARK: In the browser

extension BrowserController {
    /// A menu of our own: a popover at its button on iPad, a sheet on iPhone. `height` is for the start; the content tells when it grows.
    func showMenu<Content: View>(width: CGFloat, height: CGFloat, from source: UIView, _ content: (@escaping (CGFloat) -> Void) -> Content) {
        // As in Chrome: with the keyboard up, only the first entries would be in sight.
        view.endEditing(true)
        let menu = UIHostingController(rootView: AnyView(EmptyView())), room = view.bounds.height - view.safeAreaInsets.top - 44
        var height = height
        menu.rootView = AnyView(content { [weak menu] new in
            guard let menu, abs(new - height) > 1 else { return }
            height = new
            menu.preferredContentSize = CGSize(width: width, height: min(new, room))
            let sheet = menu.popoverPresentationController?.adaptiveSheetPresentationController
            sheet?.animateChanges { sheet?.invalidateDetents() }
        }.frame(maxWidth: .infinity))
        menu.sizingOptions = []
        menu.modalPresentationStyle = .popover
        // Glass alone is hard to read over a bright page.
        menu.view.backgroundColor = .overGlass
        menu.overrideUserInterfaceStyle = overrideUserInterfaceStyle
        menu.preferredContentSize = CGSize(width: width, height: min(height, room))
        menu.popoverPresentationController?.sourceView = source
        menu.popoverPresentationController?.sourceRect = source.bounds
        let sheet = menu.popoverPresentationController?.adaptiveSheetPresentationController
        sheet?.detents = [.custom { min(height + 24, $0.maximumDetentValue) }]
        sheet?.prefersGrabberVisible = true
        menu.staysSheet()
        present(menu, animated: true) { menu.closesBeside(); StopAtTop.hold(menu) }
        menu.closesBeside()
    }

    func showPageMenu() {
        guard presentedViewController == nil else { return }
        let special = specialChoices(), plan = MenuPlan.saved
        // The same numbers as in the view above.
        let rows = { (commands: [Command]) in commands.filter { self.choice($0) != nil }.count }
        let buttons = CGFloat((rows(plan.buttons) + 2) / 3), list = CGFloat(rows(plan.list))
        let height = 32 + (buttons == 0 ? 0 : buttons * 84 + 4) + (special.isEmpty ? 0 : CGFloat(special.count) * 42 + 14) + (list == 0 ? 0 : list * 42 + 14) + (rows(plan.more) == 0 ? 42 : 84)
        showMenu(width: 380, height: height, from: menuButton) { resized in
            PageMenu(model: model, choice: { [weak self] in self?.choice($0) }, special: special, showBeside: { [model] in model.showBeside($0) }, enterFullscreen: { [weak self] in self?.enterFullscreen() }, run: { [weak self] action in self?.dismiss(animated: true, completion: action) }, resized: resized)
        }
    }

    private func specialChoices() -> [Choice] {
        guard let tab = model.current else { return [] }
        var all = model.extensions.recordings.filter { $0.value.tab == tab.number }.map { id, _ in Choice(title: L("Stop Recording"), symbol: "stop.circle") { [model] in model.extensions.stopRecording(id) } }
        if tab.playing { all.append(Choice(title: L("Picture in Picture"), symbol: "pip.enter") { tab.page?.enterPictureInPicture() }) }
        return all
    }

    /// The command for the shown page; nil if it makes no sense here.
    private func choice(_ command: Command) -> Choice? {
        guard let tab = model.current else { return nil }
        let there = !tab.address.isEmpty, isPrivate = tab.isPrivate
        func make(_ name: String? = nil, _ symbol: String? = nil, on: Bool = false, possible: Bool = true, _ action: @escaping () -> Void) -> Choice {
            Choice(title: name.map(L) ?? PageMenu.name(command), symbol: symbol ?? PageMenu.symbol(command), on: on, possible: possible, action: action)
        }
        func panel(_ panel: Panel) -> Choice { make { [weak self] in self?.showPanel(panel) } }
        switch command {
        // A button keeps its place on a page without an address, so that the others do not move.
        case .share: return make(possible: there) { [weak self] in self?.share() }
        case .bookmarks: return panel(.bookmarks)
        case .reading: return panel(.reading)
        case .history: return panel(.history)
        case .downloads: return panel(.downloads)
        case .notifications: return panel(.notifications)
        case .extensions: return model.extensions.possible ? panel(.extensions) : nil
        case .apps: return panel(.apps)
        case .settings: return panel(.settings)
        case .clear: return make { [weak self] in self?.showClearing() }
        case .passwords: return make { [weak self] in self?.showPasswords() }
        default: break
        }
        guard there else { return nil }
        switch command {
        case .bookmark:
            let marked = model.isBookmarked(tab.address)
            return marked ? make("Remove Bookmark", "bookmark.slash") { [model] in model.removeBookmark(tab.address) } : make { [weak self] in self?.addBookmark(tab) }
        case .addReading: return isPrivate ? nil : make { [weak self, model] in model.addReading(tab.name, tab.address); self?.added(tab.name) }
        case .homeScreen: return isPrivate || !tab.address.hasPrefix("http") ? nil : make { [weak self] in self?.addToHomeScreen(tab) }
        case .openInApp: return isPrivate ? nil : model.app(for: tab.address).map { app in make { [model] in model.launch(app, at: tab.address); model.close(tab) } }
        case .find: return make { [weak self] in self?.beginFind() }
        case .reader: return tab.canRunScripts ? make(tab.reader ? "Close Reader" : nil, on: tab.reader) { [weak self] in self?.toggleReader(tab) } : nil
        case .translate:
            let on = translation.isOn(tab)
            return tab.canRunScripts ? make(on ? "Show Original" : nil, on: on) { [translation] in Task { if on { await translation.stop() } else { await translation.start(tab) } } } : nil
        case .split:
            guard fitsTwo else { return nil }
            if model.beside != nil { return make("End Split View", "rectangle", on: true) { [model] in model.endSplit() } }
            var one = make { [model] in model.showBeside(model.add("", isPrivate: isPrivate, shown: false)) }
            one.tabs = model.tabs(private: isPrivate).filter { $0 !== tab && !$0.address.isEmpty }.sorted { $0.lastAccessed > $1.lastAccessed }.prefix(8).map { $0 }
            return one
        case .zoom: return tab.zoom == nil ? nil : make {}
        case .desktop: return make(on: tab.page?.desktopSite == true) { tab.page?.desktopSite.toggle() }
        case .site: return tab.page?.responds(to: #selector(getter: SolenTab.zoom)) == true ? make { [weak self] in self?.showSite(tab) } : nil
        case .print: return tab.canPrint ? make { [weak self] in self?.printPage(tab) } : nil
        case .savePage: return tab.canBeInspected ? make { [weak self] in self?.savePage(tab) } : nil
        case .tools: return tab.canBeInspected ? make(on: tools != nil) { [weak self] in self?.toggleTools() } : nil
        case .safari: return PageMenu.inSafari(tab.address).map { url in make { UIApplication.shared.open(url) } }
        default: return nil
        }
    }

    func toggleReader(_ tab: Tab) {
        Task {
            if await !tab.toggleReader() { showNote(L("There is no article on this page.")) }
            model.onChange()
        }
    }

    /// At once, in the folder of the last one. Name and folder can be changed from the note.
    func addBookmark(_ tab: Tab) {
        let page = Page(title: tab.name, address: tab.address, folder: model.bookmarkFolder)
        model.changeBookmarks { $0.append(page) }
        added(page.title, action: (L("Edit"), { [weak self] in if let self { presentOnTop(UIHostingController(rootView: BookmarkEditor(model: model, page: page, isNew: true))) } }))
    }

    func showClearing() { presentOnTop(UIHostingController(rootView: NavigationStack { ClearData(model: model, alone: true) })) }
    private func showPasswords() {
        presentOnTop(UIHostingController(rootView: NavigationStack { PasswordList(close: { [weak self] in self?.dismiss(animated: true) }) }))
    }
}
