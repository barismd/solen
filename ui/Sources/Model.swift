import SwiftUI
import UIKit

struct Page: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var address: String
    var date = Date()
    var webKit: Bool?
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

    static func clear() {
        memory.removeAllObjects()
        try? FileManager.default.removeItem(at: folder)
    }
}

/// One tab of the interface. A restored tab gets its engine page only when it is first shown.
final class Tab: ObservableObject, Identifiable {
    let id = UUID()
    let isPrivate: Bool
    fileprivate(set) var page: (any SolenTab)?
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
    @Published var picture: UIImage?
    /// Drawn by Apple's engine, see WebKitTab. Private tabs always are: Chromium runs in one process here, where
    /// private and other pages would share their storage.
    fileprivate(set) var webKit = false
    fileprivate var lastShown = Date.distantPast

    init(title: String = "", address: String = "", isPrivate: Bool = false, webKit: Bool = false, page: (any SolenTab)? = nil) {
        self.title = title
        self.address = address
        self.isPrivate = isPrivate
        self.webKit = webKit || isPrivate
        self.page = page
    }

    var name: String { !title.isEmpty ? title : address.isEmpty ? L("New Tab") : host }
    var host: String {
        guard let host = URL(string: address)?.host() else { return address }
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
    }
}

final class Model: ObservableObject {
    let engine: any SolenEngine
    weak var ui: (any SolenUI)?
    @Published private(set) var tabs: [Tab] = []
    @Published private(set) var current: Tab?
    @Published private(set) var bookmarks: [Page]
    @Published private(set) var history: [Page]
    /// The current tab or its state changed.
    var onChange: () -> Void = {}

    private let folder = URL.applicationSupportDirectory.appending(path: "SolenUI")
    private var saving = false

    init(engine: any SolenEngine) {
        self.engine = engine
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        bookmarks = Self.read(folder.appending(path: "bookmarks.json"))
        history = Self.read(folder.appending(path: "history.json"))
    }

    private static func read(_ url: URL) -> [Page] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Page].self, from: data)) ?? []
    }

    /// Several changes in a row are written once.
    private func save() {
        guard !saving else { return }
        saving = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in
            saving = false
            let open = tabs.filter { !$0.isPrivate && !$0.address.isEmpty }
            let session = open.map { Page(title: $0.title, address: $0.address, webKit: $0.webKit ? true : nil) }
            UserDefaults.standard.set(open.firstIndex { $0 === current } ?? 0, forKey: "currentTab")
            let files = [("bookmarks", bookmarks), ("history", history), ("session", session)]
            let folder = folder
            DispatchQueue.global(qos: .utility).async {
                for (name, pages) in files {
                    try? JSONEncoder().encode(pages).write(to: folder.appending(path: name + ".json"), options: .atomic)
                }
            }
        }
    }

    // MARK: Tabs

    func restore() {
        tabs = Self.read(folder.appending(path: "session.json")).map { Tab(title: $0.title, address: $0.address, webKit: $0.webKit == true) }
        let index = UserDefaults.standard.integer(forKey: "currentTab")
        if !tabs.isEmpty { select(tabs[min(max(index, 0), tabs.count - 1)]) }
    }

    /// A link opened behind the current page. It loads when it is shown.
    func openInBackground(_ address: String, isPrivate: Bool) {
        let index = tabs.firstIndex { $0 === current }.map { $0 + 1 } ?? tabs.count
        tabs.insert(Tab(address: address, isPrivate: isPrivate), at: index)
        save()
    }

    func open(_ address: String, isPrivate: Bool = false, always: Bool = false) {
        // An unused tab is taken before a new one is made.
        if !always, let current, current.address.isEmpty, current.isPrivate == isPrivate, !address.isEmpty {
            load(address, in: current)
            return
        }
        let tab = Tab(address: address, isPrivate: isPrivate)
        tabs.append(tab)
        select(tab)
    }

    func adopt(_ page: any SolenTab, after opener: any SolenTab) {
        let tab = Tab(isPrivate: page.isPrivate, webKit: page is WebKitTab, page: page)
        let index = tabs.firstIndex { $0.page === opener }.map { $0 + 1 } ?? tabs.count
        tabs.insert(tab, at: index)
        tab.update()
        select(tab)
    }

    func select(_ tab: Tab) {
        if tab !== current { leave() }
        if tab.page == nil { tab.page = makePage(tab) }
        current = tab
        tab.lastShown = .now
        tab.page?.setShown(true)
        unload(keeping: 6)
        onChange()
        save()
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
        return engine.openTab(tab.address.isEmpty ? "about:blank" : tab.address, private: tab.isPrivate)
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
        for tab in live.dropFirst(count) where !tab.playing && !tab.isPrivate && !tab.address.isEmpty {
            let page = tab.page
            tab.page = nil
            page?.close()
        }
    }

    func close(_ tab: Tab) {
        guard let index = tabs.firstIndex(where: { $0 === tab }) else { return }
        tabs.remove(at: index)
        if tab === current {
            current = nil
            if tabs.isEmpty { open("") } else { select(tabs[min(index, tabs.count - 1)]) }
        }
        let page = tab.page
        tab.page = nil
        page?.close()
        if tab.isPrivate, !tabs.contains(where: \.isPrivate) { WebKitTab.forgetPrivatePages() }
        save()
    }

    func closeAll() {
        let old = tabs
        tabs = []
        current?.page?.setShown(false)
        current = nil
        open("")
        for tab in old {
            let page = tab.page
            tab.page = nil
            page?.close()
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
        let before = tab.address
        let wasLoading = tab.loading
        tab.update()
        if !tab.isPrivate, !tab.address.isEmpty, tab.address != before || (wasLoading && !tab.loading) { record(tab) }
        if !tab.isPrivate, let icon = tab.icon, !tab.loading { Icons.keep(icon, for: tab.address) }
        if tab === current { onChange() }
        if tab.address != before { save() }
    }

    func load(_ text: String, in tab: Tab) {
        tab.page?.load(address(for: text))
        tab.page?.focus()
    }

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
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return searchEngine.prefix + (text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text)
    }

    func suggestions(for typed: String) -> [Page] {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [] }
        return (bookmarks + history).lazy
            .filter { $0.title.localizedCaseInsensitiveContains(text) || $0.address.localizedCaseInsensitiveContains(text) }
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

    func removeBookmarks(at offsets: IndexSet) { bookmarks.remove(atOffsets: offsets); save() }
    func moveBookmarks(from: IndexSet, to: Int) { bookmarks.move(fromOffsets: from, toOffset: to); save() }
    func removeHistory(_ page: Page) { history.removeAll { $0.id == page.id }; save() }

    private func record(_ tab: Tab) {
        if history.first?.address == tab.address {
            history[0].title = tab.name
        } else {
            history.insert(Page(title: tab.name, address: tab.address), at: 0)
            if history.count > 5000 { history.removeLast(history.count - 5000) }
        }
        save()
    }

    func clearEverything(_ done: @escaping () -> Void) {
        history = []
        permissions = [:]
        Icons.clear()
        save()
        engine.clearBrowsingData(done)
    }
}
