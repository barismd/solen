import SwiftUI
import UIKit

struct Page: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var address: String
    var date = Date()
    var webKit: Bool?
    // Of a bookmark: the folder it is in. An entry without an address is a folder itself.
    var folder: UUID?
    var isFolder: Bool { address.isEmpty }
    // Of the reading list.
    var read: Bool?
    // Of an open tab.
    var group: Int?
    var pinned: Bool?
}

enum SearchEngine: String, CaseIterable, Identifiable {
    case google = "Google", duckduckgo = "DuckDuckGo", bing = "Bing", yandex = "Yandex", brave = "Brave"
    var id: String { rawValue }
    var prefix: String {
        switch self {
        case .google: "https://www.google.com/search?q="
        case .duckduckgo: "https://duckduckgo.com/?q="
        case .bing: "https://www.bing.com/search?q="
        case .yandex: "https://yandex.com/search/?text="
        case .brave: "https://search.brave.com/search?q="
        }
    }
    func suggestions(for text: String) -> URL? {
        let start = switch self {
        case .google: "https://suggestqueries.google.com/complete/search?client=firefox&q="
        case .duckduckgo: "https://duckduckgo.com/ac/?type=list&q="
        case .bing: "https://api.bing.com/osjson.aspx?query="
        case .yandex: "https://suggest.yandex.com/suggest-ff.cgi?part="
        case .brave: "https://search.brave.com/api/suggest?q="
        }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return text.addingPercentEncoding(withAllowedCharacters: allowed).flatMap { URL(string: start + $0) }
    }
}

extension Sequence<Page> {
    /// The first pages with different keys.
    func distinct(_ count: Int, by key: (Page) -> String) -> [Page] {
        var seen = Set<String>(), result: [Page] = []
        for page in self where result.count < count && seen.insert(key(page)).inserted { result.append(page) }
        return result
    }
}

/// Icons of visited sites, kept for the start page, bookmarks and history.
enum Icons {
    private static let folder = URL.cachesDirectory.appending(path: "SolenIcons")
    private static let memory = NSCache<NSString, UIImage>()
    private static func key(_ address: String) -> String? { URL(string: address)?.host() }

    static func image(for address: String) -> UIImage? {
        guard let key = key(address) else { return nil }
        if let known = memory.object(forKey: key as NSString) { return known.size == .zero ? nil : known }
        let image = UIImage(contentsOfFile: folder.appending(path: key + ".png").path)
        memory.setObject(image ?? UIImage(), forKey: key as NSString)
        return image
    }

    static func keep(_ image: UIImage, for address: String) {
        guard let key = key(address), memory.object(forKey: key as NSString) !== image else { return }
        memory.setObject(image, forKey: key as NSString)
        DispatchQueue.global(qos: .utility).async {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? image.pngData()?.write(to: folder.appending(path: key + ".png"), options: .atomic)
        }
    }

    private static let shades = NSMapTable<UIImage, NSNumber>.weakToStrongObjects()
    /// Dark signs on a transparent ground.
    static func isDark(_ image: UIImage) -> Bool {
        if let known = shades.object(forKey: image) { return known.boolValue }
        let side = 16
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        if let picture = image.cgImage {
            CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
                .draw(picture, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        var light = 0, cover = 0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            light += (Int(pixels[index]) * 3 + Int(pixels[index + 1]) * 6 + Int(pixels[index + 2])) / 10
            cover += Int(pixels[index + 3])
        }
        let isDark = cover > 0 && cover < side * side * 235 && light * 100 < cover * 30
        shades.setObject(NSNumber(value: isDark), forKey: image)
        return isDark
    }

    static func clear() {
        memory.removeAllObjects()
        try? FileManager.default.removeItem(at: folder)
    }
}

/// One tab of the interface. A restored tab gets its engine page only when it is first shown.
final class Tab: ObservableObject, Identifiable {
    let id = UUID()
    let isPrivate: Bool
    fileprivate(set) var page: (any SolenTab)? { didSet { number = Self.number(of: page) ?? number } }
    /// What chrome.tabs calls this tab: the engine's number of its page. A tab without one keeps its last number.
    private(set) var number: Int
    private static var lastNumber = 1_000_000_000
    @Published fileprivate(set) var title: String
    @Published fileprivate(set) var address: String
    @Published fileprivate(set) var icon: UIImage?
    @Published fileprivate(set) var loading = false
    @Published fileprivate(set) var progress = 0.0
    @Published fileprivate(set) var canGoBack = false
    @Published fileprivate(set) var canGoForward = false
    @Published fileprivate(set) var secure = false
    @Published fileprivate(set) var playing = false
    @Published fileprivate(set) var crashed = false
    /// For which page and website the size was set.
    var zoomed: (page: ObjectIdentifier, host: String)?
    var printing = false
    /// Why there is no page, as one of Chromium's network errors, or zero.
    @Published fileprivate(set) var failure = 0
    @Published fileprivate(set) var canAcceptCertificate = false
    @Published var picture: UIImage?
    /// Drawn by Apple's engine, see WebKitTab. Private tabs always are: Chromium runs in one process here, where
    /// private and other pages would share their storage.
    fileprivate(set) var webKit = false
    @Published var group: Int?
    @Published var pinned = false
    fileprivate var lastShown = Date.distantPast

    init(title: String = "", address: String = "", isPrivate: Bool = false, webKit: Bool = false, page: (any SolenTab)? = nil) {
        self.title = title
        self.address = address
        self.isPrivate = isPrivate
        self.webKit = webKit || isPrivate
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
        let loading, playing: Bool
        let icon: UIImage?
    }
    var state: State { State(address: address, title: title, loading: loading, playing: playing, icon: icon) }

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
        set(\.crashed, page.crashed)
        set(\.failure, page.failure ?? 0)
        set(\.canAcceptCertificate, page.canAcceptCertificate ?? false)
    }
}

final class Model: ObservableObject {
    let engine: any SolenEngine
    weak var ui: (any SolenUI)?
    @Published private(set) var tabs: [Tab] = []
    @Published private(set) var current: Tab?
    /// The tab shown last that is not private: the only kind that extensions know.
    var active: Tab? { tabs.first { $0 === lastActive } ?? tabs.last { !$0.isPrivate } }
    private weak var lastActive: Tab?
    private(set) var recentlyClosed: [Page] = []
    @Published private(set) var bookmarks: [Page] { didSet { extensions.bookmarksChanged(from: oldValue) } }
    @Published private(set) var history: [Page]
    /// Newest first.
    @Published private(set) var reading: [Page] { didSet { extensions.readingChanged(from: oldValue) } }
    @Published private(set) var groups: [TabGroup] { didSet { extensions.groupsChanged(from: oldValue) } }
    /// The tab under the finger.
    weak var dragged: Tab?
    /// The current tab or its state changed.
    var onChange: () -> Void = {}
    private(set) lazy var extensions = Extensions(model: self)

    let folder = URL.applicationSupportDirectory.appending(path: "SolenUI")
    private var saving = false

    init(engine: any SolenEngine) {
        self.engine = engine
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        bookmarks = Self.read(folder.appending(path: "bookmarks.json"))
        history = Self.read(folder.appending(path: "history.json"))
        reading = Self.read(folder.appending(path: "reading.json"))
        groups = Self.read(folder.appending(path: "groups.json"))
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
            let open = tabs.filter { !$0.isPrivate && !$0.address.isEmpty && !$0.address.hasPrefix("solen:") }
            let session = open.map { Page(title: $0.title, address: $0.address, webKit: $0.webKit ? true : nil, group: $0.group, pinned: $0.pinned ? true : nil) }
            UserDefaults.standard.set(open.firstIndex { $0 === current } ?? 0, forKey: "currentTab")
            let groups = groups.filter { group in open.contains { $0.group == group.id } }
            let files: [(String, any Encodable)] = [("bookmarks", bookmarks), ("history", history), ("reading", reading), ("session", session), ("groups", groups)]
            let folder = folder
            DispatchQueue.global(qos: .utility).async {
                for (name, items) in files {
                    try? JSONEncoder().encode(items).write(to: folder.appending(path: name + ".json"), options: .atomic)
                }
            }
        }
    }

    // MARK: Tabs

    func restore() {
        let pages: [Page] = Self.read(folder.appending(path: "session.json"))
        tabs = pages.map { page in
            let tab = Tab(title: page.title, address: page.address, webKit: page.webKit == true)
            tab.pinned = page.pinned == true
            tab.icon = Icons.image(for: page.address)
            tab.group = page.group.flatMap { id in groups.contains { $0.id == id } ? id : nil }
            return tab
        }
        tidy()
        let index = UserDefaults.standard.integer(forKey: "currentTab")
        if !tabs.isEmpty { select(tabs[min(max(index, 0), tabs.count - 1)]) }
    }

    /// A link opened behind the current page. It loads when it is shown.
    func openInBackground(_ address: String, isPrivate: Bool) {
        let index = tabs.firstIndex { $0 === current }.map { $0 + 1 } ?? tabs.count
        let tab = Tab(address: address, isPrivate: isPrivate)
        insert(tab, at: index, after: current)
        extensions.created(tab)
        save()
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
    @discardableResult func add(_ address: String, isPrivate: Bool = false, at index: Int? = nil, shown: Bool = true) -> Tab {
        let tab = Tab(address: address, isPrivate: isPrivate)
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
        let tab = Tab(isPrivate: page.isPrivate, webKit: page is WebKitTab, page: page)
        let index = tabs.firstIndex { $0.page === opener }
        insert(tab, at: index.map { $0 + 1 } ?? tabs.count, after: index.map { tabs[$0] })
        tab.update()
        extensions.created(tab, shown: true)
        select(tab)
    }

    func select(_ tab: Tab) {
        let isNew = tab !== current
        if isNew { leave() }
        wake(tab)
        current = tab
        if let group = group(of: tab), group.collapsed { change(group) { $0.collapsed = false } }
        if !tab.isPrivate { lastActive = tab }
        tab.lastShown = .now
        tab.page?.setShown(true)
        unload(keeping: 6)
        onChange()
        save()
        if isNew { extensions.activated(tab) }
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
    private func leave() {
        guard let tab = current, let page = tab.page, !tab.address.isEmpty else { current?.page?.setShown(false); return }
        page.snapshot(withWidth: 260) { [weak self] image in
            if let image { tab.picture = image }
            if self?.current !== tab { page.setShown(false) }
        }
    }

    func show(_ page: any SolenTab) {
        if let tab = tabs.first(where: { $0.page === page }), tab !== current { select(tab) }
    }

    private func makePage(_ tab: Tab) -> any SolenTab {
        if tab.webKit, let ui { return WebKitTab(address: tab.address, isPrivate: tab.isPrivate, ui: ui) }
        return engine.openTab(tab.address.isEmpty ? "about:blank" : DownloadFolder.current(tab.address), private: tab.isPrivate)
    }

    /// Opens the same address with the other engine. Both keep their own cookies.
    func switchEngine(_ tab: Tab) {
        let old = tab.page
        tab.page?.setShown(false)
        tab.page = nil
        old?.close()
        tab.webKit.toggle()
        select(tab)
    }

    /// Frees the pages of tabs that were not used for the longest time; they load again when shown.
    func unload(keeping count: Int) {
        let live = tabs.filter { $0.page != nil && $0 !== current }.sorted { $0.lastShown > $1.lastShown }
        for tab in live.dropFirst(count) { discard(tab) }
    }

    func discard(_ tab: Tab) {
        guard tab !== current, !tab.playing, !tab.isPrivate, !tab.address.isEmpty else { return }
        let page = tab.page
        tab.page = nil
        page?.close()
    }

    private func forget(_ tab: Tab) {
        if !tab.isPrivate, !tab.address.isEmpty { recentlyClosed = [Page(title: tab.name, address: tab.address, webKit: tab.webKit ? true : nil, group: tab.group)] + recentlyClosed.prefix(24) }
        extensions.removed(tab)
    }

    /// Opens the tab that was closed last, or the given one.
    func reopen(_ page: Page? = nil) {
        guard let page = page ?? recentlyClosed.first else { return }
        takeClosed(page)
        let tab = add(page.webKit == true ? "" : page.address)
        if page.webKit == true { switchEngine(tab); load(page.address, in: tab) }
        if groups.contains(where: { $0.id == page.group }) { put([tab], in: page.group) }
    }

    func takeClosed(_ page: Page) { recentlyClosed.removeAll { $0.id == page.id } }

    func close(_ tab: Tab) {
        guard let index = tabs.firstIndex(where: { $0 === tab }) else { return }
        tabs.remove(at: index)
        if tab === current {
            current = nil
            // The neighbour in the same group first.
            let next = [index, index - 1].first { tabs.indices.contains($0) && tab.group != nil && tabs[$0].group == tab.group } ?? nearest(to: index) ?? min(index, tabs.count - 1)
            if tabs.isEmpty { open("") } else { select(tabs[next]) }
        }
        let page = tab.page
        tab.page = nil
        page?.close()
        if tab.isPrivate, !tabs.contains(where: \.isPrivate) { WebKitTab.forgetPrivatePages() }
        forget(tab)
        tidy()
        save()
    }

    /// Pinned tabs stay.
    func closeAll() {
        guard !tabs.contains(where: \.pinned) else {
            if current?.pinned != true, let first = tabs.first { select(first) }
            return tabs.filter { !$0.pinned }.forEach(close)
        }
        let old = tabs
        tabs = []
        groups = []
        current?.page?.setShown(false)
        current = nil
        open("")
        for tab in old {
            let page = tab.page
            tab.page = nil
            page?.close()
            forget(tab)
        }
        WebKitTab.forgetPrivatePages()
        save()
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
        if !tab.isPrivate, !tab.address.isEmpty, tab.address != before.address || (before.loading && !tab.loading) { record(tab) }
        if !tab.isPrivate, let icon = tab.icon, !tab.loading { Icons.keep(icon, for: tab.address) }
        if tab === current { onChange() }
        if tab.address != before.address { save() }
        tab.restoreZoom()
        extensions.updated(tab, from: before)
    }

    func load(_ text: String, in tab: Tab) {
        tab.page?.load(address(for: text))
        tab.page?.focus()
    }

    func tab(of page: any SolenTab) -> Tab? { tabs.first { $0.page === page } }

    // MARK: Addresses

    var searchEngine: SearchEngine {
        get { SearchEngine(rawValue: UserDefaults.standard.string(forKey: "searchEngine") ?? "") ?? .google }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "searchEngine") }
    }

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

    func search(for text: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return searchEngine.prefix + (text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text)
    }

    func suggestions(for typed: String) -> [Page] {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        return (bookmarks + reading + history).lazy
            .filter { !$0.isFolder }.filter { $0.title.localizedCaseInsensitiveContains(text) || $0.address.localizedCaseInsensitiveContains(text) }
            .distinct(6) { $0.address }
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

    func isBookmarked(_ address: String) -> Bool { bookmarks.contains { $0.address == address } }

    func toggleBookmark(_ tab: Tab) {
        if isBookmarked(tab.address) {
            bookmarks.removeAll { $0.address == tab.address }
        } else {
            bookmarks.append(Page(title: tab.name, address: tab.address))
        }
        save()
    }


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
    func removeHistory(_ page: Page) { removeHistory { $0.id == page.id } }

    func removeHistory(where unwanted: (Page) -> Bool) {
        let gone = history.filter(unwanted)
        guard !gone.isEmpty else { return }
        history.removeAll(where: unwanted)
        extensions.forgotten(gone)
        save()
    }

    func addHistory(_ page: Page) {
        history.insert(page, at: 0)
        if history.count > 5000 { history.removeLast(history.count - 5000) }
        extensions.visited(page)
        save()
    }

    private func record(_ tab: Tab) {
        guard tab.failure == 0, !tab.address.hasPrefix("solen:") else { return }
        if history.first?.address == tab.address {
            history[0].title = tab.name
            save()
        } else {
            addHistory(Page(title: tab.name, address: tab.address))
        }
    }

    func clearEverything(_ done: @escaping () -> Void) {
        removeHistory { _ in true }
        recentlyClosed = []
        permissions = [:]
        Icons.clear()
        save()
        Tab.forgetZooms()
        engine.clearBrowsingData { WebKitTab.clear(done) }
    }

    var canClearSite: Bool { engine.responds(to: #selector(SolenEngine.clearBrowsingData(since:host:completion:))) }

    /// Only what is newer.
    func clear(since date: Date, _ done: @escaping () -> Void) {
        removeHistory { $0.date >= date }
        recentlyClosed.removeAll { $0.date >= date }
        engine.clearBrowsingData?(since: date, host: nil) { WebKitTab.clear(since: date, done) }
    }

    func clearSite(_ host: String, _ done: @escaping () -> Void) {
        engine.clearBrowsingData?(since: nil, host: host) { WebKitTab.clear(host: host, done) }
    }

    // MARK: Search suggestions

    var asksSearchEngine: Bool {
        get { UserDefaults.standard.object(forKey: "searchSuggestions") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "searchSuggestions") }
    }

    /// What the search engine would complete. Nothing is sent for private tabs, addresses or without the user's consent.
    @MainActor func searches(for typed: String) async -> [String] {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard asksSearchEngine, current?.isPrivate == false, !text.isEmpty, text.count < 100, !text.contains("://"), !text.contains("@"), let url = searchEngine.suggestions(for: text) else { return [] }
        var request = URLRequest(url: url, timeoutInterval: 4)
        request.httpShouldHandleCookies = false
        guard let (data, _) = try? await URLSession.shared.data(for: request) else { return [] }
        // Some answer in Latin-1.
        let answer = (try? JSONSerialization.jsonObject(with: data)) ?? String(data: data, encoding: .isoLatin1).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) }
        return Array(((answer as? [Any])?.dropFirst().first as? [String] ?? []).prefix(5))
    }

    // MARK: Downloads

    @Published private(set) var transfers: [Transfer] = []

    func changed(_ transfer: Transfer) {
        if transfer.isOver { transfers.removeAll { $0.id == transfer.id } } else if let index = transfers.firstIndex(where: { $0.id == transfer.id }) { transfers[index] = transfer } else { transfers.append(transfer) }
    }

    func act(_ action: String, on transfer: Transfer) {
        engine.download?(transfer.id, action: action)
        if action == "cancel" { transfers.removeAll { $0.id == transfer.id } }
    }
}
