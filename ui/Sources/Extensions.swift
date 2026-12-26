import SwiftUI
import UIKit

typealias JSON = [String: Any]

enum Json {
    /// Manifests may contain comments.
    static func read(_ data: Data) -> Any? { try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed, .json5Allowed]) }
    static func object(_ data: Data?) -> JSON { data.flatMap(read) as? JSON ?? [:] }
    static func object(_ text: String?) -> JSON { object(text.map { Data($0.utf8) }) }
    static func text(_ value: Any) -> String {
        guard JSONSerialization.isValidJSONObject(value), let data = try? JSONSerialization.data(withJSONObject: value) else { return "[]" }
        return String(decoding: data, as: UTF8.self)
    }
}

/// An extension as the engine describes it.
final class Extension: Identifiable {
    let id, name, version, about: String
    let enabled, fromStore: Bool
    let manifest: JSON
    let files: Package

    init?(_ entry: JSON) {
        guard let id = entry["id"] as? String else { return nil }
        self.id = id
        files = Package(URL(fileURLWithPath: entry["path"] as? String ?? "/", isDirectory: true))
        manifest = Json.object(entry["manifest"] as? String)
        name = files.localized(entry["name"] as? String ?? id)
        version = entry["version"] as? String ?? ""
        about = files.localized(entry["description"] as? String ?? "")
        enabled = entry["enabled"] as? Bool ?? true
        fromStore = entry["fromStore"] as? Bool ?? false
    }

    var base: String { "chrome-extension://\(id)/" }
    lazy var icon = image(manifest["icons"])

    /// "action", or what it was called before manifest version 3; nil without a button.
    lazy var actionKey = ["action", "browser_action", "page_action"].first { manifest[$0] != nil }
    var action: JSON { actionKey.flatMap { manifest[$0] } as? JSON ?? [:] }
    /// The same in the names of events.
    var actionSpace: String { actionKey == "browser_action" ? "browserAction" : actionKey == "page_action" ? "pageAction" : "action" }

    var options: String? { (manifest["options_ui"] as? JSON)?["page"] as? String ?? manifest["options_page"] as? String }
    var optionsInTab: Bool { (manifest["options_ui"] as? JSON)?["open_in_tab"] as? Bool ?? (manifest["options_ui"] == nil) }
    var keyword: String? { (manifest["omnibox"] as? JSON)?["keyword"] as? String }

    /// `value`: a path in the extension, a data: address, or a dictionary with one of them for each size.
    func image(_ value: Any?) -> UIImage? {
        guard let text = Self.best(value) else { return nil }
        if text.hasPrefix("data:") { return text.firstIndex(of: ",").flatMap { Data(base64Encoded: String(text[text.index(after: $0)...])) }.flatMap(UIImage.init(data:)) }
        return files.file(text.hasPrefix(base) ? String(text.dropFirst(base.count)) : text).flatMap(UIImage.init(data:))
    }

    /// The smallest picture that is sharp on a button.
    static func best(_ value: Any?) -> String? {
        if let text = value as? String { return text }
        let sizes = (value as? JSON ?? [:]).compactMap { size, path in (path as? String).map { (Int(size) ?? 0, $0) } }.sorted { $0.0 < $1.0 }
        return (sizes.first { $0.0 >= 64 } ?? sizes.last)?.1
    }

    struct Command {
        let name, title, key, shown: String
        let flags: UIKeyModifierFlags
    }
    lazy var commands: [Command] = (manifest["commands"] as? JSON ?? [:]).sorted { $0.key < $1.key }.map { name, value in
        let entry = value as? JSON ?? [:], keys = entry["suggested_key"] as? JSON
        let mac = keys?["mac"] as? String
        let wanted = mac ?? keys?["default"] as? String ?? entry["suggested_key"] as? String ?? ""
        var flags: UIKeyModifierFlags = [], shown = "", key = ""
        for part in wanted.split(separator: "+").map(String.init) {
            switch part {
            case "Ctrl", "Command", "CommandOrControl": flags.insert(.command)
            case "MacCtrl": flags.insert(.control)
            case "Alt", "Option": flags.insert(.alternate)
            case "Shift": flags.insert(.shift)
            default: key = part
            }
        }
        for (flag, sign) in [(UIKeyModifierFlags.control, "⌃"), (.alternate, "⌥"), (.shift, "⇧"), (.command, "⌘")] where flags.contains(flag) { shown += sign }
        shown += key
        let special = ["Comma": ",", "Period": ".", "Space": " ", "Up": UIKeyCommand.inputUpArrow, "Down": UIKeyCommand.inputDownArrow,
                       "Left": UIKeyCommand.inputLeftArrow, "Right": UIKeyCommand.inputRightArrow, "Home": UIKeyCommand.inputHome, "End": UIKeyCommand.inputEnd,
                       "PageUp": UIKeyCommand.inputPageUp, "PageDown": UIKeyCommand.inputPageDown, "Delete": UIKeyCommand.inputDelete]
        let title = files.localized(entry["description"] as? String ?? "")
        return Command(name: name, title: title.isEmpty ? self.name : title, key: special[key] ?? key.lowercased(), shown: shown, flags: flags)
    }
}

/// Single files of an extension: out of its folder, a .zip or a .crx.
final class Package {
    private let folder: URL?
    private let data: Data
    private var entries: [String: (packed: Bool, size: Int, start: Int)] = [:]

    init(_ url: URL) {
        folder = url.hasDirectoryPath ? url.standardizedFileURL : nil
        data = url.hasDirectoryPath ? Data() : (try? Data(contentsOf: url)) ?? Data()
        guard let end = data.range(of: Data([0x50, 0x4b, 5, 6]), options: .backwards)?.lowerBound else { return }
        // A .crx has its signatures in front of the zip; the zip does not count them.
        var at = end - number(end + 12, 4)
        let base = at - number(end + 16, 4)
        for _ in 0..<number(end + 10, 2) where at >= 0 && number(at, 4) == 0x02014b50 {
            let name = number(at + 28, 2)
            guard at + 46 + name <= data.count else { return }
            entries[String(decoding: data[at + 46..<at + 46 + name], as: UTF8.self)] = (number(at + 10, 2) == 8, number(at + 20, 4), base + number(at + 42, 4))
            at += 46 + name + number(at + 30, 2) + number(at + 32, 2)
        }
    }

    private func number(_ at: Int, _ bytes: Int) -> Int {
        guard at >= 0, at + bytes <= data.count else { return 0 }
        return (0..<bytes).reduce(0) { $0 | Int(data[at + $1]) << (8 * $1) }
    }

    func file(_ path: String) -> Data? {
        let path = String(path.drop { $0 == "/" })
        if let folder {
            let file = folder.appending(path: path).standardizedFileURL
            return file.path.hasPrefix(folder.path + "/") ? try? Data(contentsOf: file) : nil
        }
        guard let entry = entries[path] else { return nil }
        let start = entry.start + 30 + number(entry.start + 26, 2) + number(entry.start + 28, 2)
        guard start >= 0, start + entry.size <= data.count else { return nil }
        let packed = data.subdata(in: start..<start + entry.size)
        guard entry.packed else { return packed }
        return try? (packed as NSData).decompressed(using: .zlib) as Data
    }

    lazy var manifest = Json.object(file("manifest.json"))

    private lazy var words: [String: String] = {
        var words: [String: String] = [:]
        let language = (Locale.preferredLanguages.first ?? "en").replacingOccurrences(of: "-", with: "_")
        for name in [manifest["default_locale"] as? String ?? "en", String(language.prefix(2)), language] {
            for (key, value) in Json.object(file("_locales/\(name)/messages.json")) { words[key.lowercased()] = (value as? JSON)?["message"] as? String }
        }
        return words
    }()

    /// Replaces a __MSG_name__ of a manifest.
    func localized(_ text: String) -> String {
        guard text.hasPrefix("__MSG_"), text.hasSuffix("__"), text.count > 8 else { return text }
        return words[text.dropFirst(6).dropLast(2).lowercased()] ?? text
    }
}

/// What a manifest asks for, in the words of the user.
struct Powers {
    var names: Set<String>
    var hosts: Set<String> = []
    var everywhere = false

    init(_ manifest: JSON) {
        let scripts = manifest["content_scripts"] as? [JSON] ?? []
        names = Set(manifest["permissions"] as? [String] ?? [])
        let patterns = names.filter { $0.contains("://") || $0 == "<all_urls>" }
        names.subtract(patterns)
        for pattern in patterns.union(manifest["host_permissions"] as? [String] ?? []).union(scripts.flatMap { $0["matches"] as? [String] ?? [] }) {
            let host = pattern.components(separatedBy: "://").last?.prefix { $0 != "/" } ?? ""
            if pattern == "<all_urls>" || host == "*" || host.isEmpty { everywhere = true } else { hosts.insert(host.hasPrefix("*.") ? String(host.dropFirst(2)) : String(host)) }
        }
        if !names.isDisjoint(with: ["debugger", "pageCapture", "proxy"]) { everywhere = true }
        if everywhere { hosts = [] }
    }

    init?(of file: URL) {
        let manifest = Package(file).manifest
        if manifest.isEmpty { return nil }
        self.init(manifest)
    }

    private static let known: [(String, String, String)] = [
        ("tabs", "clock", "See which pages you visit"), ("webNavigation", "clock", "See which pages you visit"), ("topSites", "clock", "See which pages you visit"),
        ("sessions", "clock", "See which pages you visit"), ("history", "clock.arrow.circlepath", "Read and change your history"), ("bookmarks", "bookmark", "Read and change your bookmarks"),
        ("downloads", "arrow.down.circle", "Manage your downloads"), ("notifications", "bell", "Show notifications"), ("clipboardRead", "doc.on.clipboard", "Read what you copy"),
        ("clipboardWrite", "doc.on.clipboard", "Change what you copy"), ("declarativeNetRequest", "shield", "Block content on any page"), ("management", "puzzlepiece.extension", "Manage your extensions"),
        ("geolocation", "location", "Know where you are"), ("privacy", "hand.raised", "Change privacy settings"), ("userScripts", "chevron.left.forwardslash.chevron.right", "Run scripts that you add"),
        ("readingList", "eyeglasses", "Read and change your reading list"), ("debugger", "ladybug", "Control every page like developer tools"),
    ]

    struct Sentence { let symbol, text: String }
    var sentences: [Sentence] {
        var all: [Sentence] = []
        if everywhere { all.append(Sentence(symbol: "globe", text: L("Read and change everything on all websites"))) }
        if !hosts.isEmpty { all.append(Sentence(symbol: "globe", text: L("Read and change everything on:") + " " + hosts.sorted().formatted(.list(type: .and)))) }
        for (name, symbol, key) in Self.known where names.contains(name) && !all.contains(where: { $0.text == L(key) }) {
            // Who reads all pages knows them anyway.
            if !(everywhere && key == "See which pages you visit") { all.append(Sentence(symbol: symbol, text: L(key))) }
        }
        return all
    }

    func covers(_ other: Powers) -> Bool {
        var old = Set(sentences.map(\.text))
        if everywhere { old.insert(L("See which pages you visit")) }
        return (everywhere || (!other.everywhere && other.hosts.isSubset(of: hosts))) && other.sentences.allSatisfy { $0.symbol == "globe" || old.contains($0.text) }
    }
}

/// Text with * for anything and, in titles, ? for one letter.
func glob(_ pattern: String, _ text: String, single: Bool = false) -> Bool {
    let pattern = Array(pattern.unicodeScalars), text = Array(text.unicodeScalars)
    var p = 0, t = 0, star = -1, mark = 0
    while t < text.count {
        if p < pattern.count, pattern[p] == "*" {
            star = p; mark = t; p += 1
        } else if p < pattern.count, pattern[p] == text[t] || (single && pattern[p] == "?") {
            p += 1; t += 1
        } else if star >= 0 {
            p = star + 1; mark += 1; t = mark
        } else { return false }
    }
    return pattern[p...].allSatisfy { $0 == "*" }
}

/// Chrome's match patterns: <scheme>://<host>/<path>.
func matches(_ pattern: String, _ address: String) -> Bool {
    guard let url = URLComponents(string: address), let scheme = url.scheme?.lowercased() else { return false }
    // Files of this device are not for extensions, as in Chrome.
    if pattern == "<all_urls>" { return ["http", "https", "ftp", "ws", "wss"].contains(scheme) }
    guard let split = pattern.range(of: "://") else { return false }
    let wanted = pattern[..<split.lowerBound], rest = pattern[split.upperBound...]
    guard wanted == "*" ? scheme == "http" || scheme == "https" : wanted == scheme else { return false }
    var host = rest.prefix { $0 != "/" }
    let path = rest.dropFirst(host.count)
    if let colon = host.lastIndex(of: ":"), !host.hasSuffix("]") {
        let port = host[host.index(after: colon)...]
        if port != "*", Int(port) != url.port ?? (scheme == "http" ? 80 : 443) { return false }
        host = host[..<colon]
    }
    let actual = url.host?.lowercased() ?? ""
    if host.hasPrefix("*.") {
        let parent = host.dropFirst(2).lowercased()
        guard actual == parent || actual.hasSuffix("." + parent) else { return false }
    } else if host != "*", host.lowercased() != actual { return false }
    let place = (url.percentEncodedPath.isEmpty ? "/" : url.percentEncodedPath) + (url.percentEncodedQuery.map { "?" + $0 } ?? "")
    return glob(path.isEmpty ? "/*" : String(path), place)
}

/// One chrome.* call. It always gets an answer: at the latest when nobody holds it any more.
final class Call {
    let name, space, id: String
    let tab: Int
    let gesture: Bool
    private let arguments: [Any]
    private var done: ((String?, String?) -> Void)?

    init(_ name: String, _ arguments: String, from id: String, tab: Int, gesture: Bool, _ done: @escaping (String?, String?) -> Void) {
        let dot = name.lastIndex(of: ".") ?? name.startIndex
        space = String(name[..<dot])
        self.name = String(name[dot...].drop { $0 == "." })
        self.arguments = Json.read(Data(arguments.utf8)) as? [Any] ?? []
        self.id = id
        self.tab = tab
        self.gesture = gesture
        self.done = done
    }
    deinit { done?(nil, "The request was cancelled.") }

    /// The arguments of the callback.
    func answer(_ values: Any...) { finish(Json.text(values), nil) }
    func fail(_ text: String) { finish(nil, text) }
    func unknown() { fail("chrome.\(space).\(name) is not available in Solen.") }
    private func finish(_ result: String?, _ error: String?) {
        let done = done
        self.done = nil
        done?(result, error)
    }

    func value(_ index: Int) -> Any? { arguments.indices.contains(index) && !(arguments[index] is NSNull) ? arguments[index] : nil }
    func object(_ index: Int) -> JSON { value(index) as? JSON ?? [:] }
    func text(_ index: Int) -> String? { value(index) as? String }
    func number(_ index: Int) -> Int? { value(index) as? Int }
    func numbers(_ index: Int) -> [Int] { value(index) as? [Int] ?? number(index).map { [$0] } ?? [] }
}

/// The extensions, what they see of the tabs, and what they set. ExtensionCalls.swift answers their calls,
/// ExtensionStore.swift installs them. Without an extension every method here returns at once.
final class Extensions: ObservableObject {
    unowned let model: Model
    weak var screen: BrowserController?
    @Published private(set) var list: [Extension] = []
    /// Newer versions that want more than the installed ones may.
    @Published var waiting: [String: URL] = [:]
    /// Kept between starts: for each extension "action", "menus", "panel", "pinned", "version".
    private(set) var saved: [String: JSON] = [:]
    private var saving = false
    /// What an extension set for one tab only.
    var local: [String: [Int: JSON]] = [:]
    /// Windows made by extensions. They are tabs like the others; an extension may close them by their number.
    var windows: [UUID: (number: Int, kind: String)] = [:]
    var lastWindow = 1, focusedWindow = 1
    var notes: [String: JSON] = [:]
    var downloads: [Download] = []
    var flows: [Flow] = []
    /// By the number of the tab: who debugs it. Without an owner it is Solen itself, for the developer tools.
    var debuggers: [Int: (owner: String, debugger: Debugger)] = [:]
    private(set) lazy var speech: Speech = {
        let speech = Speech()
        speech.onEvent = { [weak self] id, event in self?.send("tts.onEvent", [event], to: id) }
        return speech
    }()
    var hint: Page?
    /// The extension whose keyword starts the address field's text.
    var typing: Extension?
    var approved: [String: Powers] = [:]
    var installing: Set<String> = []
    var checking = false
    lazy var session = URLSession(configuration: .ephemeral)
    private var icons: [String: UIImage] = [:]
    private var file: URL { model.folder.appending(path: "extensions.json") }

    init(model: Model) { self.model = model }

    var isEmpty: Bool { list.isEmpty }
    /// The engine can have extensions.
    var possible: Bool { model.engine.extensions != nil }
    func find(_ id: String) -> Extension? { list.first { $0.id == id } }

    func refresh() {
        let entries = model.engine.extensions ?? []
        if entries.isEmpty, list.isEmpty { return }
        if list.isEmpty { start() }
        list = entries.compactMap(Extension.init).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        waiting = waiting.filter { find($0.key) != nil }
        // A new version makes its menus again.
        for one in list where saved[one.id]?["version"] as? String != one.version {
            if saved[one.id]?["version"] != nil { keep("menus", nil, for: one.id) }
            keep("version", one.version, for: one.id)
        }
        screen?.closeExtensionPages { find($0)?.enabled != true }
        for (number, one) in debuggers where !one.owner.isEmpty && find(one.owner)?.enabled != true { one.debugger.end(); debuggers[number] = nil }
        speech.keep { find($0)?.enabled == true }
        changed()
    }

    private var started = false
    private func start() {
        guard !started else { return }
        started = true
        saved = Json.object(try? Data(contentsOf: file)).compactMapValues { $0 as? JSON }
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.focus(); self?.update() }
        center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.focus(-1) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in self?.update() }
    }

    func keep(_ key: String, _ value: Any?, for id: String) {
        saved[id, default: [:]][key] = value
        guard !saving else { return }
        saving = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [self] in
            saving = false
            try? Data(Json.text(saved).utf8).write(to: file, options: .atomic)
        }
    }

    func forget(_ id: String) {
        keep("action", nil, for: id)
        saved[id] = nil
        local[id] = nil
    }

    /// The buttons may look different now.
    func changed() { screen?.updateExtensions() }

    // MARK: Events

    func send(_ name: String, _ arguments: [Any], to id: String? = nil, gesture: Bool = false) {
        model.engine.sendExtensionEvent?(name, arguments: Json.text(arguments), to: id, url: nil, userGesture: gesture)
    }

    /// Tabs look different to each extension.
    private func tell(_ name: String, _ arguments: (String) -> [Any]) {
        for one in list where one.enabled { send(name, arguments(one.id), to: one.id) }
    }

    private func sees(_ tab: Tab) -> Bool { !list.isEmpty && !tab.isPrivate }

    func created(_ tab: Tab, shown: Bool = false) {
        guard sees(tab) else { return }
        tell("tabs.onCreated") { [describe(tab, for: $0).merging(["active": shown, "selected": shown, "highlighted": shown]) { $1 }] }
    }

    func updated(_ tab: Tab, from old: Tab.State) {
        guard sees(tab) else { return }
        let now = tab.state
        if now.address != old.address, let one = debuggers[tab.number], !mayDebug(now.address) {
            one.debugger.end()
            debuggers[tab.number] = nil
            send("debugger.onDetach", [["tabId": tab.number], "target_closed"], to: one.owner)
        }
        var open: JSON = [:], secret: JSON = [:]
        if now.loading != old.loading || (now.loading && now.address != old.address) { open["status"] = now.loading ? "loading" : "complete" }
        if now.playing != old.playing { open["audible"] = now.playing }
        if now.address != old.address { secret["url"] = address(of: tab) }
        if now.title != old.title { secret["title"] = tab.name }
        if now.loading, !old.loading {
            // A new page: what was set for the old one is gone.
            for id in local.keys where local[id]?.removeValue(forKey: tab.number) != nil { changed() }
        }
        guard now.icon !== old.icon || !open.isEmpty || !secret.isEmpty else { return }
        for one in list where one.enabled {
            var change = open
            if canSee(tab, one.id) {
                change.merge(secret) { $1 }
                if now.icon !== old.icon { change["favIconUrl"] = tab.iconAddress }
            }
            if !change.isEmpty { send("tabs.onUpdated", [tab.number, change, describe(tab, for: one.id)], to: one.id) }
        }
    }

    func activated(_ tab: Tab) {
        guard !list.isEmpty else { return }
        screen?.closePopup()
        changed()
        if !tab.isPrivate {
            send("tabs.onActivated", [["tabId": tab.number, "windowId": window(of: tab)]])
            send("tabs.onHighlighted", [["tabIds": [tab.number], "windowId": window(of: tab)]])
        }
        focus()
    }

    func replaced(_ old: Int, by tab: Tab) {
        guard sees(tab) else { return }
        for id in local.keys {
            let own = local[id]?.removeValue(forKey: old)
            local[id]?[tab.number] = own
        }
        send("tabs.onReplaced", [tab.number, old])
    }

    func removed(_ tab: Tab) {
        guard sees(tab) else { return }
        for id in local.keys { local[id]?[tab.number] = nil }
        send("tabs.onRemoved", [tab.number, ["windowId": window(of: tab), "isWindowClosing": false] as JSON])
        if let window = windows.removeValue(forKey: tab.id), !windows.values.contains(where: { $0.number == window.number }) { send("windows.onRemoved", [window.number]) }
        send("sessions.onChanged", [])
    }

    /// Private tabs count as another program.
    func focus(_ window: Int? = nil) {
        let window = window ?? (model.current?.isPrivate == true ? -1 : model.active.map { self.window(of: $0) } ?? 1)
        guard window != focusedWindow, !list.isEmpty else { return }
        focusedWindow = window
        send("windows.onFocusChanged", [window])
    }

    func visited(_ page: Page) {
        guard !list.isEmpty else { return }
        send("history.onVisited", [describe(page)])
    }

    func forgotten(_ pages: [Page]) {
        guard !list.isEmpty else { return }
        let left = Set(model.history.map(\.address)), gone = Set(pages.map(\.address)).subtracting(left)
        send("history.onVisitRemoved", [["allHistory": left.isEmpty, "urls": left.isEmpty ? [] : Array(gone)] as JSON])
    }

    func bookmarksChanged(from old: [Page]) {
        guard !list.isEmpty else { return }
        let now = model.bookmarks, before = Dictionary(old.map { ($0.id, $0) }) { $1 }, after = Dictionary(now.map { ($0.id, $0) }) { $1 }
        func parent(_ page: Page) -> String { page.folder?.uuidString ?? "1" }
        // Of a folder only itself is reported, not what was in it.
        for page in old where after[page.id] == nil && page.folder.map({ after[$0] != nil }) ?? true {
            send("bookmarks.onRemoved", [page.id.uuidString, ["parentId": parent(page), "index": old.place(of: page), "node": describe(page, at: old.place(of: page))] as JSON])
        }
        for page in now {
            guard let was = before[page.id] else { send("bookmarks.onCreated", [page.id.uuidString, describe(page, at: now.place(of: page))]); continue }
            if (was.title, was.address) != (page.title, page.address) { send("bookmarks.onChanged", [page.id.uuidString, (page.isFolder ? ["title": page.title] : ["title": page.title, "url": page.address]) as JSON]) }
        }
        var moved = Set(now.filter { page in before[page.id].map { $0.folder != page.folder } ?? false }.map(\.id))
        func stayed(_ pages: [Page], _ folder: UUID?) -> [UUID] { pages.inside(folder).filter { before[$0.id] != nil && after[$0.id] != nil && !moved.contains($0.id) }.map(\.id) }
        for folder in Set(now.map(\.folder)) {
            for case let .insert(_, id, _?) in stayed(now, folder).difference(from: stayed(old, folder)).inferringMoves() { moved.insert(id) }
        }
        for page in now where moved.contains(page.id) {
            guard let was = before[page.id] else { continue }
            send("bookmarks.onMoved", [page.id.uuidString, ["parentId": parent(page), "index": now.place(of: page), "oldParentId": parent(was), "oldIndex": old.place(of: was)] as JSON])
        }
    }

    func readingChanged(from old: [Page]) {
        guard !list.isEmpty else { return }
        let now = model.reading
        for page in old where !now.contains(where: { $0.id == page.id }) { send("readingList.onEntryRemoved", [entry(page)]) }
        for page in now {
            guard let was = old.first(where: { $0.id == page.id }) else { send("readingList.onEntryAdded", [entry(page)]); continue }
            if was != page { send("readingList.onEntryUpdated", [entry(page)]) }
        }
    }

    func groupsChanged(from old: [TabGroup]) {
        guard !list.isEmpty else { return }
        // Not a word about private tabs.
        let now = model.groups.filter { !$0.isPrivate }, old = old.filter { !$0.isPrivate }
        for group in old where !now.contains(where: { $0.id == group.id }) { send("tabGroups.onRemoved", [describe(group), ["isWindowClosing": false]]) }
        for group in now {
            guard let was = old.first(where: { $0.id == group.id }) else { send("tabGroups.onCreated", [describe(group)]); continue }
            if was != group { send("tabGroups.onUpdated", [describe(group)]) }
        }
    }

    /// The numbers of the tabs in their order, with what can change together with it.
    var arrangement: [(tab: Int, group: Int?, pinned: Bool)] { list.isEmpty ? [] : tabs.map { ($0.number, $0.group, $0.pinned) } }

    func arranged(from old: [(tab: Int, group: Int?, pinned: Bool)]) {
        guard !list.isEmpty else { return }
        let now = arrangement
        for case let .insert(index, number, before?) in now.map(\.tab).difference(from: old.map(\.tab)).inferringMoves() {
            send("tabs.onMoved", [number, ["windowId": tabs.first { $0.number == number }.map { window(of: $0) } ?? 1, "fromIndex": before, "toIndex": index]])
        }
        for tab in tabs {
            guard let was = old.first(where: { $0.tab == tab.number }) else { continue }
            var changes: JSON = [:]
            if was.group != tab.group { changes["groupId"] = tab.group ?? -1 }
            if was.pinned != tab.pinned { changes["pinned"] = tab.pinned }
            if !changes.isEmpty { tell("tabs.onUpdated") { [tab.number, changes, describe(tab, for: $0)] } }
        }
    }

    // MARK: Tabs as extensions see them

    var tabs: [Tab] { model.tabs.filter { !$0.isPrivate } }
    func window(of tab: Tab) -> Int { windows[tab.id]?.number ?? 1 }
    func address(of tab: Tab) -> String { tab.address.isEmpty ? "chrome://newtab/" : tab.address }
    func status(of tab: Tab) -> String { tab.page == nil ? "unloaded" : tab.loading ? "loading" : "complete" }

    func canAccess(_ tab: Tab, _ id: String) -> Bool {
        tab.address.hasPrefix("chrome-extension://\(id)/") || model.engine.extension?(id, canAccess: tab.address, tab: tab.number) == true
    }
    func canSee(_ tab: Tab, _ id: String) -> Bool { model.engine.extension?(id, hasPermission: "tabs") == true || canAccess(tab, id) }

    func describe(_ tab: Tab, for id: String) -> JSON {
        let active = tab === model.active, size = screen?.pageSize ?? .zero
        var info: JSON = [
            "id": tab.number, "index": tabs.firstIndex { $0 === tab } ?? -1, "groupId": tab.group ?? -1, "windowId": window(of: tab), "active": active, "selected": active, "highlighted": active,
            "pinned": tab.pinned, "audible": tab.playing, "mutedInfo": ["muted": tab.muted], "frozen": false, "discarded": tab.page == nil, "autoDiscardable": true,
            "incognito": false, "status": status(of: tab), "width": Int(size.width), "height": Int(size.height), "lastAccessed": tab.lastAccessed,
        ]
        if canSee(tab, id) {
            info["url"] = address(of: tab)
            info["title"] = tab.name
            info["favIconUrl"] = tab.iconAddress
        }
        return info
    }

    // MARK: Buttons

    struct Look: Equatable {
        let id, name, title, badge, icon: String
        let back, front: [Int]
        let enabled: Bool
    }

    /// What was set for the tab, or else for all tabs.
    func setting(_ key: String, _ one: Extension, _ tab: Int?) -> Any? { tab.flatMap { local[one.id]?[$0]?[key] } ?? (saved[one.id]?["action"] as? JSON)?[key] }

    func set(_ key: String, _ value: Any?, _ one: Extension, _ tab: Int?) {
        if let tab { local[one.id, default: [:]][tab, default: [:]][key] = value } else {
            var all = saved[one.id]?["action"] as? JSON ?? [:]
            all[key] = value
            keep("action", all, for: one.id)
        }
        changed()
    }

    func title(_ one: Extension, _ tab: Int?) -> String { setting("title", one, tab) as? String ?? one.files.localized(one.action["default_title"] as? String ?? one.name) }
    func isEnabled(_ one: Extension, _ tab: Int?) -> Bool { setting("enabled", one, tab) as? Bool ?? (one.actionKey != "page_action") }
    /// The full address, empty without a popup.
    func popup(_ one: Extension, _ tab: Int?) -> String {
        let path = setting("popup", one, tab) as? String ?? one.action["default_popup"] as? String ?? ""
        return path.isEmpty || path.hasPrefix(one.base) ? path : one.base + path.drop { $0 == "/" }
    }

    func look(of one: Extension) -> Look {
        let tab = model.current?.number
        return Look(id: one.id, name: one.name, title: title(one, tab), badge: setting("badge", one, tab) as? String ?? "",
                    icon: setting("icon", one, tab) as? String ?? Extension.best(one.action["default_icon"]) ?? "",
                    back: setting("back", one, tab) as? [Int] ?? [], front: setting("front", one, tab) as? [Int] ?? [], enabled: isEnabled(one, tab))
    }

    func icon(_ look: Look) -> UIImage? {
        let key = look.id + look.icon
        if let known = icons[key] { return known }
        guard let one = find(look.id), let image = one.image(look.icon) ?? one.icon else { return nil }
        // Some extensions draw a new icon for every page.
        if icons.count > 40 { icons = [:] }
        icons[key] = image
        return image
    }

    /// Extensions with a button. The user can keep some of them out of the bar.
    var buttons: [Extension] { list.filter { $0.enabled && $0.actionKey != nil } }
    /// Pinned extensions have their own button; the time of pinning is their order.
    var pinned: [Extension] { buttons.filter(isPinned).sorted { pinTime($0) < pinTime($1) } }
    func isPinned(_ one: Extension) -> Bool { pinTime(one) > 0 }
    private func pinTime(_ one: Extension) -> Double { saved[one.id]?["pinned"] as? Double ?? 0 }
    func setPinned(_ one: Extension, _ pinned: Bool) { objectWillChange.send(); keep("pinned", pinned ? Date.now.timeIntervalSince1970 : nil, for: one.id); changed() }

    /// A tap on the button of an extension, or its keyboard shortcut.
    func click(_ one: Extension) {
        guard let tab = model.current, !tab.isPrivate else { screen?.showNote(L("Extensions do not work in private tabs.")); return }
        guard isEnabled(one, tab.number) else { return }
        grant(tab, one)
        let popup = popup(one, tab.number)
        if (saved[one.id]?["panel"] as? JSON)?["click"] as? Bool == true, let path = panel(one, tab.number) {
            screen?.showSidePanel(path, of: one)
        } else if !popup.isEmpty { screen?.showPopup(popup, of: one) } else { send(one.actionSpace + ".onClicked", [describe(tab, for: one.id)], to: one.id, gesture: true) }
    }

    /// The user used the extension on this page, so it may see it.
    func grant(_ tab: Tab, _ one: Extension) { if let page = tab.page, !tab.webKit { model.engine.grantActiveTab?(page, to: one.id) } }

    func run(_ command: String, of one: Extension) {
        if command.hasPrefix("_execute_") { return click(one) }
        guard let tab = model.current, !tab.isPrivate else { return }
        grant(tab, one)
        send("commands.onCommand", [command, describe(tab, for: one.id)], to: one.id, gesture: true)
    }

    // MARK: Context menus

    func menus(_ id: String) -> [JSON] { saved[id]?["menus"] as? [JSON] ?? [] }

    /// The entries for this place below `parent`, in order.
    func menu(_ one: Extension, below parent: Any? = nil, contexts: Set<String>, link: String? = nil, image: String? = nil, tab: Tab) -> [JSON] {
        menus(one.id).filter { item in
            guard item["parentId"].map({ "\($0)" }) == parent.map({ "\($0)" }), item["visible"] as? Bool != false else { return false }
            let wanted = Set(item["contexts"] as? [String] ?? ["page"])
            guard wanted.contains("all") || !wanted.isDisjoint(with: contexts) else { return false }
            if let patterns = item["documentUrlPatterns"] as? [String], !patterns.isEmpty, !patterns.contains(where: { matches($0, tab.address) }) { return false }
            guard let patterns = item["targetUrlPatterns"] as? [String], !patterns.isEmpty else { return true }
            return [link, image].compactMap { $0 }.contains { target in patterns.contains { matches($0, target) } }
        }
    }

    func choose(_ item: JSON, _ one: Extension, link: String?, image: String?, tab: Tab) {
        guard let id = item["id"] else { return }
        var info: JSON = ["menuItemId": id, "editable": false, "frameId": 0, "pageUrl": address(of: tab)]
        info["parentMenuItemId"] = item["parentId"]
        info["linkUrl"] = link
        info["srcUrl"] = image
        if image != nil { info["mediaType"] = "image" }
        let kind = item["type"] as? String
        if kind == "checkbox" || kind == "radio" {
            let was = item["checked"] as? Bool ?? false, now = kind == "radio" || !was
            info["wasChecked"] = was
            info["checked"] = now
            var all = menus(one.id)
            for index in all.indices where kind == "radio" && all[index]["type"] as? String == "radio" && all[index]["parentId"].map({ "\($0)" }) == item["parentId"].map({ "\($0)" }) { all[index]["checked"] = false }
            if let index = all.firstIndex(where: { "\($0["id"] ?? "")" == "\(id)" }) { all[index]["checked"] = now }
            keep("menus", all, for: one.id)
        }
        grant(tab, one)
        send("contextMenus.onClicked", [info, describe(tab, for: one.id)], to: one.id, gesture: true)
    }
}
