import SwiftUI
import UIKit

struct Page: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var address: String
    var date = Date()
    // Of a bookmark: the folder it is in. An entry without an address is a folder itself.
    var folder: UUID?
    var isFolder: Bool { address.isEmpty }
    // Of the reading list.
    var read: Bool?
    // Of an open tab.
    var group: Int?
    var pinned: Bool?
    // Two open tabs that share the window have 2n and 2n + 1, the right one the odd number.
    var pair: Int?
    /// Of an open tab: the installed website that runs in it.
    var app: String?
}

extension Sequence<Page> {
    /// The first pages with different keys.
    func distinct(_ count: Int, by key: (Page) -> String) -> [Page] {
        var seen = Set<String>(), result: [Page] = []
        for page in self where result.count < count && seen.insert(key(page)).inserted { result.append(page) }
        return result
    }
}

/// One tab of the interface. A restored tab gets its engine page only when it is first shown.
final class Tab: ObservableObject, Identifiable {
    let id: UUID
    let isPrivate: Bool
    fileprivate(set) var page: (any SolenTab)? { didSet { number = Self.number(of: page) ?? number } }
    /// What chrome.tabs calls this tab: the engine's number of its page. A tab without one keeps its last number.
    private(set) var number: Int
    private static var lastNumber = 1_000_000_000
    @Published fileprivate(set) var title: String
    @Published fileprivate(set) var address: String
    @Published fileprivate(set) var icon: UIImage?
    @Published fileprivate(set) var loading = false
    /// The page shows its article only. `readerLookedAt`: the address for which that is known.
    var reader = false, usedReader = false, readerLookedAt: String?
    @Published fileprivate(set) var progress = 0.0
    @Published fileprivate(set) var canGoBack = false
    @Published fileprivate(set) var canGoForward = false
    @Published fileprivate(set) var secure = false
    @Published fileprivate(set) var playing = false
    @Published fileprivate(set) var audible = false
    @Published fileprivate(set) var crashed = false
    /// For which page and website the size was set.
    var zoomed: (page: ObjectIdentifier, host: String)?
    var printing = false
    /// How much of the bar this page has left, from 0 to 1.
    var barPart = 1.0
    /// When the last sheet for printing was closed.
    var lastPrint = Date.distantPast
    /// A page or an extension records it, see chrome.tabCapture.
    @Published var recorded = false
    /// Why there is no page, as one of Chromium's network errors, or zero.
    @Published fileprivate(set) var failure = 0
    @Published fileprivate(set) var canAcceptCertificate = false
    @Published var picture: UIImage?
    @Published var group: Int?
    @Published var pinned = false
    /// The tab that shares the window with this one, and whether this is the right half.
    fileprivate(set) weak var partner: Tab?
    fileprivate(set) var isRight = false
    fileprivate var lastShown = Date.distantPast
    /// The installed website that runs here, see WebApps. Such a tab is not among the others.
    @Published fileprivate(set) var app: String?
    /// Of a tab that an app opened: where closing it leads.
    fileprivate(set) weak var opener: Tab?
    /// The page drew something since it was made.
    fileprivate(set) var drawn = false
    /// A service worker opened it: its first address says whether it belongs to an app.
    fileprivate var fromWorker = false
    /// What was typed for the page that is loading, if Solen put "https://" in front of it.
    fileprivate var guessed: String?
    /// Its page in the history.
    fileprivate var visit: Page?
    /// Where Back and Forward lead, as the engine wrote it down. Only for a private tab that sleeps and for a tab that is about to open; see Pasts.
    fileprivate var past: Data?

    init(id: UUID = UUID(), title: String = "", address: String = "", isPrivate: Bool = false, page: (any SolenTab)? = nil, past: Data? = nil) {
        self.id = id
        self.past = past
        self.title = title
        self.address = address
        self.isPrivate = isPrivate
        self.page = page
        Self.lastNumber += 1
        number = Self.number(of: page) ?? Self.lastNumber
    }

    private static func number(of page: (any SolenTab)?) -> Int? {
        // An engine from before the extensions has no such property.
        guard let page, page.responds(to: #selector(getter: SolenTab.tabId)), page.tabId > 0 else { return nil }
        return page.tabId
    }

    struct State {
        let address, title: String
        let loading, audible: Bool
        let icon: UIImage?
    }
    var state: State { State(address: address, title: title, loading: loading, audible: audible, icon: icon) }

    /// The icon as an address, small, for extensions.
    var iconAddress: String? {
        guard let icon else { return nil }
        if let known = iconText, known.icon === icon { return known.text }
        let size = CGSize(width: 32, height: 32), format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let data = UIGraphicsImageRenderer(size: size, format: format).pngData { _ in icon.draw(in: CGRect(origin: .zero, size: size)) }
        iconText = (icon, "data:image/png;base64," + data.base64EncodedString())
        return iconText?.text
    }
    private var iconText: (icon: UIImage, text: String)?
    var lastAccessed: Double { lastShown == .distantPast ? 0 : (lastShown.timeIntervalSince1970 * 1000).rounded() }

    /// Kept here, because the page may be freed and made again.
    @Published private(set) var muted = false
    var canMute: Bool { page?.muted != nil }
    func setMuted(_ muted: Bool) {
        guard canMute else { return }
        self.muted = muted
        // Swift cannot set an optional property of a protocol.
        (page as? NSObject)?.setValue(muted, forKey: "muted")
    }

    var name: String { !title.isEmpty ? title : address.isEmpty ? L("New Tab") : host }
    /// What stands for the tab while it has no icon: the first letter of its name, or Solen's own sign for the start page.
    var iconName: String { address.isEmpty ? Icons.own : name }
    var host: String {
        let url = URL(string: address)
        if let url, url.isFileURL { return url.lastPathComponent }
        guard let host = url?.host() else { return address }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    fileprivate func update() {
        guard let page else { return }
        func set<T: Equatable>(_ path: ReferenceWritableKeyPath<Tab, T>, _ value: T) {
            if self[keyPath: path] != value { self[keyPath: path] = value }
        }
        set(\.title, page.address.isEmpty ? "" : page.title)
        set(\.address, page.address)
        set(\.icon, page.icon)
        set(\.loading, page.loading)
        set(\.progress, page.progress)
        set(\.canGoBack, page.canGoBack)
        set(\.canGoForward, page.canGoForward)
        set(\.secure, page.secure)
        set(\.playing, page.playing)
        set(\.audible, page.audible ?? page.playing)
        set(\.crashed, page.crashed)
        set(\.failure, page.failure ?? 0)
        if page.hasPainted ?? true { drawn = true }
        set(\.canAcceptCertificate, page.canAcceptCertificate ?? false)
    }
}

final class Model: ObservableObject {
    let engine: any SolenEngine
    weak var ui: (any SolenUI)?
    @Published private(set) var tabs: [Tab] = []
    @Published private(set) var current: Tab? { didSet { isPrivate = current?.isPrivate ?? isPrivate } }
    /// Private tabs are a world of their own: while one of them is shown, the strip, the swipes and new tabs know only private ones.
    @Published private(set) var isPrivate = false
    /// The overview can show the private tabs while the mode is another.
    var showsPrivateTabs = false
    /// The other half of a split window. The two stay a pair while another tab is shown.
    var beside: Tab? { current?.partner }
    /// The tab shown last that is not private: the only kind that extensions know.
    var active: Tab? { tabs.first { $0 === lastActive } ?? tabs.last { !$0.isPrivate } }
    private weak var lastActive: Tab?
    private(set) weak var lastPrivate: Tab?
    /// Newest first. They stay when Solen is started again.
    private(set) var recentlyClosed: [Page]
    private var closedPasts: [UUID: Data] = [:]
    @Published private(set) var bookmarks: [Page] { didSet { extensions.bookmarksChanged(from: oldValue) } }
    @Published private(set) var history: [Page]
    /// Newest first.
    @Published private(set) var reading: [Page] { didSet { extensions.readingChanged(from: oldValue) } }
    /// Installed websites in the order of their installation. `knownPictures`: their icons.
    @Published var apps: [WebApp] { didSet { save() } }
    var knownPictures: [UUID: UIImage] = [:]
    @Published private(set) var groups: [TabGroup] { didSet { extensions.groupsChanged(from: oldValue) } }
    /// Newest first.
    @Published var notices: [Notice] { didSet { save(); onNotices() } }
    var onNotices: () -> Void = {}
    /// The current tab or its state changed.
    var onChange: () -> Void = {}
    var showPanel: (Panel) -> Void = { _ in }
    var addIcon: (WebApp) -> Void = { _ in }
    private(set) lazy var extensions = Extensions(model: self)

    let folder = URL.applicationSupportDirectory.appending(path: "SolenUI")
    private let historyFile: HistoryFile
    /// What the other files contain, so that only those that changed are written.
    private let written = Written()
    private final class Written {
        let queue = DispatchQueue(label: "files", qos: .utility)
        var data: [String: Data] = [:]
    }
    private let pasts: Pasts
    private var saving = false
    private var makingRoom = false
    /// What iOS says about the memory of the whole device, until it takes it back.
    private let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)
    private var isCritical = false
    private let memoryAtStart = os_proc_available_memory()

    init(engine: any SolenEngine) {
        self.engine = engine
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        bookmarks = Self.read(folder.appending(path: "bookmarks.json"))
        pasts = Pasts(folder.appending(path: "tabs"))
        let visits = HistoryFile(folder.appending(path: "history.txt"))
        historyFile = visits
        var pages = visits.read()
        // Until December 2026 all visits were in one list.
        let old = folder.appending(path: "history.json")
        if pages.isEmpty, FileManager.default.fileExists(atPath: old.path) {
            pages = Self.read(old)
            visits.replace(with: pages)
        } else { try? FileManager.default.removeItem(at: old) }
        history = pages
        reading = Self.read(folder.appending(path: "reading.json"))
        groups = Self.read(folder.appending(path: "groups.json"))
        apps = Self.read(folder.appending(path: "apps.json"))
        notices = Self.read(folder.appending(path: "notifications.json"))
        recentlyClosed = Self.read(folder.appending(path: "closed.json"))
        watchMemory()
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.keepPasts()
            self?.pasts.finish()
        }
        work.soundPlays = { [weak self] in self?.tabs.contains(where: \.playing) == true }
        work.extensionWorks = { [weak self] in self?.extensions.working == true }
    }

    private static func read<Item: Decodable>(_ url: URL) -> [Item] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Item].self, from: data)) ?? []
    }

    /// Several changes in a row are written once.
    private func save() {
        guard !saving else { return }
        saving = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in
            saving = false
            // What an app opened goes with it.
            let open = tabs.filter { !$0.isPrivate && !$0.address.isEmpty && !$0.address.hasPrefix("solen:") && $0.opener == nil }
            var pairs: [UUID: Int] = [:]
            let session = open.map { tab in
                if let partner = tab.partner, pairs[tab.id] == nil { (pairs[tab.id], pairs[partner.id]) = (pairs.count + (tab.isRight ? 1 : 0), pairs.count + (tab.isRight ? 0 : 1)) }
                return Page(id: tab.id, title: tab.title, address: tab.address, date: tab.lastShown, group: tab.group, pinned: tab.pinned ? true : nil, pair: pairs[tab.id], app: tab.app)
            }
            UserDefaults.standard.set(open.firstIndex { $0 === active } ?? 0, forKey: "currentTab")
            let groups = groups.filter { group in open.contains { $0.group == group.id } }
            let files: [(String, any Encodable)] = [("bookmarks", bookmarks), ("reading", reading), ("session", session), ("groups", groups), ("notifications", notices), ("closed", recentlyClosed), ("apps", apps)]
            written.queue.async { [folder, written] in
                let encoder = JSONEncoder()
                encoder.outputFormatting = .sortedKeys
                for (name, items) in files {
                    guard let data = try? encoder.encode(items), data != written.data[name] else { continue }
                    if (try? data.write(to: folder.appending(path: name + ".json"), options: .atomic)) != nil { written.data[name] = data }
                }
            }
        }
    }

    // MARK: Tabs

    /// `link`: what Solen was opened for; the tab that was shown last then has no need to load.
    func restore(opening link: String? = nil) {
        let pages: [Page] = Self.read(folder.appending(path: "session.json")).filter { page in page.app == nil || apps.contains { $0.id == page.app } }
        tabs = pages.map { page in
            let tab = Tab(id: page.id, title: page.title, address: page.address)
            tab.lastShown = page.date
            tab.pinned = page.pinned == true
            tab.app = page.app
            tab.icon = Icons.image(for: page.address)
            tab.group = page.group.flatMap { id in groups.contains { $0.id == id } ? id : nil }
            return tab
        }
        for (index, page) in pages.enumerated() {
            guard let number = page.pair, number % 2 == 0, let other = pages.firstIndex(where: { $0.pair == number + 1 }) else { continue }
            join(tabs[index], tabs[other])
        }
        tidy()
        pasts.keepOnly(tabs.map(\.id))
        tidyPictures()
        Icons.keepOnly((bookmarks + reading + history + pages).map(\.address) + notices.map(\.origin) + (SearchEngine.known + ownSearchEngines).map { $0.address.replacingOccurrences(of: "%s", with: "") })
        let index = UserDefaults.standard.integer(forKey: "currentTab")
        if let link { openLink(link) } else if EarlyEnds.pageIsSuspect { open("", always: true) } else if !tabs.isEmpty { select(tabs[min(max(index, 0), tabs.count - 1)]) }
    }

    /// Without the apps, which are like windows of their own.
    func tabs(private isPrivate: Bool) -> [Tab] { tabs.filter { $0.isPrivate == isPrivate && $0.app == nil } }

    /// Goes to the tab that was shown last in the other mode; the tabs of this one stay as they are.
    func enter(private wanted: Bool) {
        guard wanted != isPrivate || current == nil else { return }
        if let tab = wanted ? tabs.first(where: { $0 === lastPrivate }) ?? tabs.last(where: \.isPrivate) : active { select(tab) } else { open("", isPrivate: wanted, always: true) }
    }

    /// A link opened behind the current page. It loads when it is shown.
    func openInBackground(_ address: String, isPrivate: Bool) {
        let index = tabs.firstIndex { $0 === current }.map { $0 + 1 } ?? tabs.count
        let tab = Tab(address: address, isPrivate: isPrivate)
        insert(tab, at: index, after: current)
        extensions.created(tab)
        save()
    }

    /// From another app or an icon on the home screen, which should not fill the tab bar when it is tapped again.
    func openLink(_ address: String) {
        if let app = app(for: address) { launch(app, at: address) } else if let known = tabs.last(where: { !$0.isPrivate && $0.app == nil && $0.address == address }) { select(known) } else { open(address) }
    }

    func open(_ address: String, isPrivate: Bool = false, always: Bool = false) {
        // An unused tab is taken before a new one is made.
        if !always, let current, current.address.isEmpty, current.isPrivate == isPrivate, !address.isEmpty {
            load(address, in: current)
            return
        }
        add(address, isPrivate: isPrivate)
    }

    /// A new tab that loads at once, also when it is not shown.
    @discardableResult func add(_ address: String, isPrivate: Bool = false, at index: Int? = nil, shown: Bool = true, past: Data? = nil, app: String? = nil) -> Tab {
        let tab = Tab(address: address, isPrivate: isPrivate, past: past)
        tab.app = app
        tab.page = makePage(tab)
        tab.lastShown = .now
        insert(tab, at: index ?? tabs.count)
        extensions.created(tab, shown: shown)
        if shown { select(tab) } else { tab.page?.setShown(false); save() }
        return tab
    }

    /// A tab opened from one of a group, or between two of them, belongs to the group.
    private func insert(_ tab: Tab, at index: Int, after opener: Tab? = nil) {
        let index = min(max(index, 0), tabs.count)
        let near = opener?.group ?? (index > 0 && index < tabs.count && tabs[index - 1].group == tabs[index].group ? tabs[index].group : nil)
        if let near, tabs.contains(where: { $0.group == near && $0.isPrivate == tab.isPrivate }) { tab.group = near }
        tabs.insert(tab, at: index)
        tidy()
    }

    /// Pinned tabs come first, the tabs of a group stay together, and a group without tabs is gone.
    private func tidy() {
        let loose = tabs.filter { !$0.pinned }
        var seen = Set<Int>()
        let sorted = tabs.filter(\.pinned) + loose.flatMap { tab -> [Tab] in
            guard let group = tab.group else { return [tab] }
            return seen.insert(group).inserted ? loose.filter { $0.group == group } : []
        }
        if sorted.map(\.id) != tabs.map(\.id) { tabs = sorted }
        if !groups.allSatisfy({ seen.contains($0.id) }) { groups.removeAll { !seen.contains($0.id) } }
    }

    /// Every change of the order, the groups or the pins by hand or by an extension.
    func reorder(_ change: (inout [Tab]) -> Void) {
        let old = extensions.arrangement
        objectWillChange.send()
        change(&tabs)
        tidy()
        extensions.arranged(from: old)
        if let current, let group = group(of: current), group.collapsed { self.change(group) { $0.collapsed = false } }
        save()
    }

    func changeGroups(_ change: (inout [TabGroup]) -> Void) { change(&groups); save() }

    func move(_ tab: Tab, to index: Int) {
        reorder { tabs in
            guard let old = tabs.firstIndex(where: { $0 === tab }) else { return }
            tabs.remove(at: old)
            let index = min(max(index, 0), tabs.count)
            // Between two tabs of a group it joins them, away from its own group it leaves it.
            let near = [index - 1, index].map { tabs.indices.contains($0) ? tabs[$0].group : nil }
            if near[0] != nil, near[0] == near[1] { tab.group = near[0] } else if let own = tab.group, !near.contains(own), tabs.contains(where: { $0.group == own }) { tab.group = nil }
            tabs.insert(tab, at: index)
        }
    }

    func adopt(_ page: any SolenTab, after opener: any SolenTab) {
        let tab = Tab(isPrivate: page.isPrivate, page: page)
        // The engine names the page itself if no other one opened it.
        tab.fromWorker = page === opener && !page.isPrivate
        let index = tabs.firstIndex { $0.page === opener }
        // As on Android, where a page that an app opens lies over the app. Another one of its own is a part of it.
        if let index, tabs[index].app != nil { (tab.app, tab.opener) = (tabs[index].app, tabs[index]) }
        insert(tab, at: index.map { $0 + 1 } ?? tabs.count, after: index.map { tabs[$0] })
        tab.update()
        extensions.created(tab, shown: true)
        select(tab)
    }

    func select(_ tab: Tab) {
        let isNew = tab !== current
        [current, beside].compactMap { $0 }.filter { $0 !== tab && $0 !== tab.partner }.forEach(leave)
        wake(tab)
        current = tab
        if let group = group(of: tab), group.collapsed { change(group) { $0.collapsed = false } }
        if tab.isPrivate { lastPrivate = tab } else { lastActive = tab }
        for one in [tab, tab.partner].compactMap({ $0 }) {
            wake(one)
            one.lastShown = .now
            one.page?.setShown(true)
        }
        makeRoom()
        onChange()
        save()
        if isNew { extensions.activated(tab) }
    }

    /// Whether the window is wide enough for that.
    var fitsTwo: Bool { extensions.screen?.fitsTwo == true }

    /// Shows a tab beside the current one, in place of the other half if there is one. It becomes the current tab.
    func showBeside(_ tab: Tab) {
        guard let current else { return }
        if current.isRight, current.partner != nil { pair(tab, current, select: tab) } else { pair(current, tab, select: tab) }
    }

    /// Two tabs share the window from now on. Tabs that were a half until now stay open on their own.
    func pair(_ left: Tab, _ right: Tab, select wanted: Tab? = nil) {
        guard left !== right, left.isPrivate == right.isPrivate else { return }
        objectWillChange.send()
        let shown = [current, beside].compactMap { $0 }
        [left, right].forEach(part)
        join(left, right)
        // They stand side by side in the row of tabs, too: the one that comes goes to the one that is there.
        if shown.contains(where: { $0 === left }) { place([right], in: left.group, after: left, before: nil) } else { place([left], in: right.group, after: nil, before: right) }
        shown.filter { $0 !== left && $0 !== right }.forEach(leave)
        select(wanted ?? current.flatMap { $0 === left || $0 === right ? $0 : nil } ?? right)
    }

    /// Another tab takes the place of one half.
    func put(_ new: Tab, inPlaceOf old: Tab) {
        guard let other = old.partner, new !== old else { return }
        if new === other { swapHalves() } else if old.isRight { pair(other, new, select: new) } else { pair(new, other, select: new) }
    }

    func swapHalves() {
        guard let current, let beside else { return }
        objectWillChange.send()
        current.isRight.toggle()
        beside.isRight.toggle()
        if current.isRight { place([beside], in: beside.group, after: nil, before: current) } else { place([current], in: current.group, after: nil, before: beside) }
        onChange()
        save()
    }

    /// Only this tab stays on screen; the other half stays open.
    func endSplit(keeping tab: Tab? = nil) {
        guard let tab = tab ?? current, let other = tab.partner else { return }
        objectWillChange.send()
        part(tab)
        if current === other { select(tab) } else { leave(other); onChange(); save() }
    }

    private func join(_ left: Tab, _ right: Tab) {
        (left.partner, right.partner) = (right, left)
        (left.isRight, right.isRight) = (false, true)
    }

    private func part(_ tab: Tab) {
        tab.partner?.partner = nil
        tab.partner = nil
    }

    /// Gives the tab a page again.
    func wake(_ tab: Tab) {
        guard tab.page == nil else { return }
        let old = tab.number
        tab.page = makePage(tab)
        if tab.muted { tab.setMuted(true) }
        if tab.number != old { extensions.replaced(old, by: tab) }
    }

    /// The page stays shown until its picture for the overview is taken.
    private func leave(_ tab: Tab) {
        guard let page = tab.page else { return }
        let hide = { [weak self] in if self?.current !== tab, self?.beside !== tab { page.setShown(false) } }
        // Its turn comes after the change that is under way.
        guard !tab.address.isEmpty else { return DispatchQueue.main.async(execute: hide) }
        page.snapshot(withWidth: 320) { image in
            if let image { tab.picture = image }
            hide()
        }
    }

    func show(_ page: any SolenTab) {
        if let tab = tabs.first(where: { $0.page === page }), tab !== current { select(tab) }
    }

    private func makePage(_ tab: Tab) -> any SolenTab {
        let past = tab.past ?? (tab.isPrivate ? nil : pasts.read(tab.id))
        tab.past = nil
        tab.drawn = false
        // A file may have moved since, see below.
        let old = past.flatMap { tab.address.isEmpty || tab.address.hasPrefix("file:") ? nil : engine.openTab?(withPast: $0, address: tab.address, private: tab.isPrivate) }
        let page = old ?? engine.openTab(tab.address.isEmpty ? "about:blank" : DownloadFolder.current(tab.address), private: tab.isPrivate)
        // It has only begun to ask for the page, whose first script sees this.
        if let app = app(of: tab) { page.setAppScope?(app.scope, display: app.display) }
        return page
    }

    /// Tabs whose pages nobody needs now, the one that was not used for the longest time first. They load again when shown.
    private var idle: [Tab] { tabs.filter { $0.page != nil && canRest($0) }.sorted { $0.lastShown < $1.lastShown } }
    private func canRest(_ tab: Tab) -> Bool {
        // The engine forgets the private session with its last page.
        let ends = tab.isPrivate && !tabs.contains { $0 !== tab && $0.isPrivate && $0.page != nil }
        return tab !== current && tab !== beside && !tab.playing && !tab.recorded && !ends && !tab.address.isEmpty && !extensions.staysAwake(tab)
    }

    /// While less than a third of the memory that iOS allows is left, or the whole device has hardly any, idle pages go, the one not seen
    /// for the longest time first. As in Chrome one after another: the memory of each is free only a little later, and it may be enough.
    /// "Low" alone is no reason: a phone can stay there for long. The engine then drops its caches, and iOS ends the process of a page
    /// that nobody sees when it needs the memory; the page comes back when it is shown, as in Safari.
    private func makeRoom() {
        guard !makingRoom, isCritical || os_proc_available_memory() < memoryAtStart / 3, let tab = idle.first else { return }
        discard(tab)
        makingRoom = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [self] in
            makingRoom = false
            makeRoom()
        }
    }

    private func watchMemory() {
        pressure.setEventHandler { [weak self] in
            guard let self else { return }
            let now = pressure.data
            fputs("[memory] iOS says \(now.contains(.normal) ? "enough" : now.contains(.critical) ? "critical" : "low"), pages that can rest: \(idle.count)\n", stderr)
            isCritical = now.contains(.critical) && !now.contains(.normal)
            makeRoom()
        }
        pressure.activate()
    }

    func discard(_ tab: Tab) {
        guard canRest(tab) else { return }
        let page = tab.page
        if tab.isPrivate { tab.past = past(of: tab) } else { pasts.keep(past(of: tab), tab.id) }
        tab.page = nil
        page?.close()
    }

    private func forget(_ tab: Tab) {
        if !tab.isPrivate, !tab.address.isEmpty, tab.app == nil {
            let page = Page(title: tab.name, address: tab.address, group: tab.group)
            recentlyClosed = [page] + recentlyClosed.prefix(99)
            closedPasts[page.id] = tab.past
            closedPasts = closedPasts.filter { id, _ in recentlyClosed.contains { $0.id == id } }
        }
        pasts.remove(tab.id)
        extensions.removed(tab)
    }

    /// Where Back and Forward lead in this tab, also while it sleeps.
    func past(of tab: Tab) -> Data? {
        if let page = tab.page { return page.past?() ?? nil }
        return tab.past ?? (tab.isPrivate ? nil : pasts.read(tab.id))
    }

    /// iOS may end the app at any time once it is out of sight.
    private func keepPasts() { for tab in tabs where !tab.isPrivate && tab.page != nil { pasts.keep(tab.page?.past?() ?? nil, tab.id) } }

    /// Pages that leave the history also leave the lists of Back and Forward. `since`: everything newer goes, whatever its address.
    func forgetPasts(_ gone: Set<String> = [], since date: Date? = nil) {
        for tab in tabs where !tab.isPrivate {
            tab.page?.forgetPages?({ address, time in gone.contains(address) || date.map { time >= $0 } == true })
        }
        // What the engine wrote down is only for the engine, but an address in it can be found.
        let old = gone.map { Data($0.utf8) }
        pasts.remove { data, written in date.map { written >= $0 } == true || old.contains { data.range(of: $0) != nil } }
        closedPasts = closedPasts.filter { _, data in date == nil && !old.contains { data.range(of: $0) != nil } }
        keepPasts()
    }

    /// Opens the tab that was closed last, or the given one.
    func reopen(_ page: Page? = nil) {
        guard let page = page ?? recentlyClosed.first else { return }
        let tab = add(page.address, past: takeClosed(page))
        if groups.contains(where: { $0.id == page.group }) { put([tab], in: page.group) }
    }

    /// Returns where Back and Forward led.
    func takeClosed(_ page: Page) -> Data? {
        forgetClosed { $0.id == page.id }
        return closedPasts.removeValue(forKey: page.id)
    }

    func close(_ tab: Tab) {
        guard let index = tabs.firstIndex(where: { $0 === tab }) else { return }
        tabs.remove(at: index)
        // The next private tabs begin without anything of these.
        if !tabs.contains(where: \.isPrivate) { privatePermissions = [:] }
        let other = tab.partner ?? tab.opener.flatMap { one in tabs.contains { $0 === one } ? one : nil }
        // What an app opened ends with it.
        tabs.filter { $0.opener === tab }.forEach(close)
        part(tab)
        if tab !== current, other === current, other != nil { onChange() }
        if tab === current, let other {
            current = nil
            select(other)
        } else if tab === current {
            current = nil
            // The neighbour in the same group first, then the nearest of the same mode. Without private tabs that mode ends.
            let next = [index, index - 1].first { tabs.indices.contains($0) && tab.group != nil && tabs[$0].group == tab.group } ?? nearest(to: index, private: tab.isPrivate) ?? tabs.firstIndex { $0.isPrivate == tab.isPrivate && $0.app == nil }
            if let next { select(tabs[next]) } else if tab.isPrivate, let active { select(active) } else { open("", always: true) }
        }
        let page = tab.page
        tab.past = past(of: tab)
        tab.page = nil
        page?.close()
        forget(tab)
        tidy()
        save()
    }

    /// All tabs of one mode; pinned ones stay.
    func closeAll(private wanted: Bool) {
        let gone = tabs(private: wanted).filter { !$0.pinned }
        // The shown one last, so that the others are not shown one after another.
        for tab in gone where tab !== current { close(tab) }
        if let current, gone.contains(where: { $0 === current }) { close(current) }
    }

    /// The page closed itself.
    func closed(_ page: any SolenTab) {
        if let tab = tabs.first(where: { $0.page === page }) {
            tab.page = nil
            close(tab)
        }
    }

    func changed(_ page: any SolenTab) {
        guard let tab = tabs.first(where: { $0.page === page }) else { return }
        let before = tab.state
        tab.update()
        if tab.fromWorker, !tab.address.isEmpty {
            tab.fromWorker = false
            // As in Chrome, clients.openWindow() opens an installed website as an app.
            if let app = app(for: tab.address) { objectWillChange.send(); tab.app = app.id; page.setAppScope?(app.scope, display: app.display) }
        }
        if !tab.isPrivate, !tab.address.isEmpty {
            record(tab, after: before)
            if before.loading, !tab.loading {
                save()
                pasts.keep(past(of: tab), tab.id)
            }
        }
        if before.loading, !tab.loading { makeRoom() }
        // Only when it has ended: until then the tab can still have the failure of the page before.
        if before.loading, !tab.loading, let typed = tab.guessed {
            tab.guessed = nil
            // As in Chrome: a website that does not answer over HTTPS, and only for an address without a protocol. Chromium's numbers for a
            // connection that was refused, closed or not secured, or took too long.
            let site = URL(string: tab.address)
            if [-7, -100, -101, -102, -104, -107, -113, -118, -324].contains(tab.failure), site?.scheme == "https", site?.host() == URL(string: "https://" + typed)?.host() {
                DispatchQueue.main.async { tab.page?.load("http://" + typed) }
            }
        }
        // A tab has its next address a moment before it lets go of the icon of the page before.
        if !tab.isPrivate, let icon = tab.icon, !tab.loading, before.loading || icon !== before.icon { Icons.keep(icon, for: tab.address) }
        if !tab.isPrivate, before.loading, !tab.loading { Task { await Icons.improve(for: tab) } }
        if tab === current || tab === beside { onChange() }
        if tab.address != before.address { save() }
        tab.restoreZoom()
        // At every change: a tab from the last start has its address before it has the page. Once is enough for a page.
        extensions.dressStore(tab)
        extensions.updated(tab, from: before)
    }

    func load(_ text: String, in tab: Tab) {
        let address = address(for: text), typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        tab.guessed = address == "https://" + typed ? typed : nil
        tab.page?.load(address)
        tab.page?.focus()
    }

    func tab(of page: any SolenTab) -> Tab? { tabs.first { $0.page === page } }

    // MARK: Addresses

    func address(for text: String) -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.contains("://") || text.hasPrefix("about:") || text.hasPrefix("data:") { return text }
        let host = text.prefix { !"/?#".contains($0) }
        let name = host.split(separator: ":").first ?? ""
        if !text.contains(" "), name == "localhost" || (name.contains(".") && !name.hasSuffix(".") && !name.hasPrefix(".")) {
            let isAddress = name.allSatisfy { $0.isNumber || $0 == "." }
            return (isAddress || name == "localhost" ? "http://" : "https://") + text
        }
        return search(for: text)
    }

    private let finder = PageIndex()
    func suggestions(for typed: String) -> Found {
        finder.find(typed, kept: bookmarks + reading, history: history, open: tabs.filter { $0.isPrivate == isPrivate && $0 !== current && $0 !== beside && !$0.address.isEmpty })
    }

    // MARK: Permissions

    private var privatePermissions: [String: Int] = [:]
    var permissions: [String: Int] {
        get { UserDefaults.standard.dictionary(forKey: "permissions") as? [String: Int] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "permissions"); objectWillChange.send() }
    }

    func permission(_ name: String, _ origin: String, _ isPrivate: Bool) -> SolenPermission {
        SolenPermission(rawValue: (isPrivate ? privatePermissions : permissions)[name + " " + origin] ?? 0) ?? .ask
    }

    func setPermission(_ name: String, _ origin: String, _ isPrivate: Bool, _ value: SolenPermission) {
        if isPrivate { privatePermissions[name + " " + origin] = value.rawValue } else { permissions[name + " " + origin] = value.rawValue }
    }

    // MARK: Bookmarks and history

    /// Where the last bookmark went, for the next one.
    var bookmarkFolder: UUID? {
        get { UserDefaults.standard.string(forKey: "bookmarkFolder").flatMap(UUID.init).flatMap { id in bookmarks.contains { $0.id == id && $0.isFolder } ? id : nil } }
        set { UserDefaults.standard.set(newValue?.uuidString, forKey: "bookmarkFolder") }
    }
    func isBookmarked(_ address: String) -> Bool { bookmarks.contains { $0.address == address } }

    func removeBookmark(_ address: String) { bookmarks.removeAll { $0.address == address }; save() }

    func addReading(_ title: String, _ address: String, read: Bool = false) {
        guard !reading.contains(where: { $0.address == address }) else { return }
        reading.insert(Page(title: title, address: address, read: read), at: 0)
        save()
    }
    func changeReading(_ page: Page, _ change: (inout Page) -> Void) {
        guard let index = reading.firstIndex(where: { $0.id == page.id }) else { return }
        change(&reading[index])
        save()
    }
    func removeReading(_ page: Page) { reading.removeAll { $0.id == page.id }; save() }

    func changeBookmarks(_ change: (inout [Page]) -> Void) { change(&bookmarks); save() }

    func removeHistory(where unwanted: (Page) -> Bool) {
        let gone = history.filter(unwanted)
        guard !gone.isEmpty else { return }
        history.removeAll(where: unwanted)
        historyFile.replace(with: history)
        let addresses = Set(gone.map(\.address))
        forgetPasts(addresses)
        forgetClosed { addresses.contains($0.address) }
        extensions.forgotten(gone)
    }

    func addHistory(_ page: Page) {
        history.insert(page, at: 0)
        historyFile.add(page)
        extensions.visited(page)
    }

    private func record(_ tab: Tab, after before: Tab.State) {
        guard tab.failure == 0, !tab.address.hasPrefix("solen:"), !tab.address.hasPrefix("about:") else { return }
        if tab.visit == nil, history.first?.address == tab.address { tab.visit = history.first }
        if let visit = tab.visit, visit.address == tab.address {
            // The title can change soon after the page is there. Some pages go on changing it forever.
            guard (before.loading && !tab.loading) || (tab.title != before.title && visit.date.timeIntervalSinceNow > -10),
                  let index = history.firstIndex(where: { $0.id == visit.id }), history[index].title != tab.name else { return }
            history[index].title = tab.name
            historyFile.add(history[index])
        } else if !tab.loading || (tab.title != before.title && tab.title != "about:blank") {
            // Until then only the address is new: the title is that of the page before, or of the empty page that a new tab begins with, and a
            // download or an address that does not answer never gets a page.
            let page = Page(title: tab.name, address: tab.address)
            tab.visit = page
            addHistory(page)
            // Kept from a link, it has only the name of the website until it is opened.
            if let kept = reading.first(where: { $0.address == page.address }), kept.title == URL(string: kept.address)?.host() { changeReading(kept) { $0.title = page.title } }
        }
    }

    func forgetClosed(where gone: (Page) -> Bool) { recentlyClosed.removeAll(where: gone); save() }

    var canClearSite: Bool { engine.responds(to: #selector(SolenEngine.clearBrowsingData(since:host:completion:))) }

    func clearSite(_ host: String, _ done: @escaping () -> Void) {
        engine.clearBrowsingData?(since: nil, host: host, completion: done)
    }

    // MARK: Search suggestions

    var asksSearchEngine: Bool {
        get { UserDefaults.standard.object(forKey: "searchSuggestions") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "searchSuggestions") }
    }

    /// What the search engine would complete. Nothing is sent for private tabs, addresses or without the user's consent.
    @MainActor func searches(for typed: String) async -> [String] {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard asksSearchEngine, extensions.wishes.asksSearchEngine, current?.isPrivate == false, !text.isEmpty, text.count < 100, !text.contains("://"), !text.contains("@"), let url = URL(string: SearchEngine.filled(searchEngine.suggestions, with: text)), url.scheme != nil else { return [] }
        var request = URLRequest(url: url, timeoutInterval: 4)
        request.httpShouldHandleCookies = false
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return [] }
        // Some answer in Latin-1.
        let answer = (try? JSONSerialization.jsonObject(with: data)) ?? String(data: data, encoding: .isoLatin1).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) }
        return Array(((answer as? [Any])?.dropFirst().first as? [String] ?? []).prefix(5))
    }

    // MARK: Downloads

    @Published private(set) var transfers: [Transfer] = [] { didSet { work.downloads = transfers.contains { $0.state == "running" }; onTransfers() } }
    /// The button for downloads shows how far they are.
    var onTransfers: () -> Void = {}
    private let work = BackgroundWork()

    func changed(_ transfer: Transfer) {
        if transfer.isOver { transfers.removeAll { $0.id == transfer.id } } else if let index = transfers.firstIndex(where: { $0.id == transfer.id }) { transfers[index] = transfer } else { transfers.append(transfer) }
    }

    func act(_ action: String, on transfer: Transfer) {
        engine.download?(transfer.id, action: action)
        if action == "cancel" { transfers.removeAll { $0.id == transfer.id } }
    }
}
