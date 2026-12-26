import NaturalLanguage
import UIKit

/// A file that an extension or a page downloaded since the start.
final class Download {
    let number: Int, address: String, start = Date()
    let by: Extension?
    var file: URL?
    var type = ""
    var state = "in_progress"
    var error: String?
    var end: Date?
    var paused = false
    var task: URLSessionDownloadTask?

    init(_ number: Int, _ address: String, by: Extension? = nil, file: URL? = nil) {
        self.number = number
        self.address = address
        self.by = by
        self.file = file
    }

    var described: JSON {
        let size = file.flatMap { (try? $0.resourceValues(forKeys: [.fileSizeKey]))?.fileSize }
        var info: JSON = [
            "id": number, "url": address, "finalUrl": task?.currentRequest?.url?.absoluteString ?? address, "referrer": "", "filename": file.map { "/Downloads/" + $0.lastPathComponent } ?? "",
            "incognito": false, "danger": "safe", "mime": type, "startTime": start.ISO8601Format(), "state": state, "paused": paused, "canResume": paused,
            "bytesReceived": size ?? Int(task?.countOfBytesReceived ?? 0), "totalBytes": size ?? Int(task?.countOfBytesExpectedToReceive ?? -1), "fileSize": size ?? -1, "exists": size != nil,
        ]
        info["endTime"] = end?.ISO8601Format()
        info["error"] = error
        info["byExtensionId"] = by?.id
        info["byExtensionName"] = by?.name
        return info
    }
}

/// A sign-in for chrome.identity.launchWebAuthFlow. It ends at an address that belongs to the extension.
final class Flow {
    let page: any SolenTab, call: Call, end: String, shown: Bool
    var loading = false
    init(_ page: any SolenTab, _ call: Call, shown: Bool) {
        self.page = page
        self.call = call
        self.shown = shown
        end = "https://\(call.id).chromiumapp.org/"
    }
}

extension Extensions {
    func call(_ call: Call) {
        if call.space == "webstorePrivate" { return store(call) }
        if call.space == "solen" { return ownCall(call) }
        guard let one = find(call.id) else { return call.fail("Unknown extension.") }
        switch call.space {
        case "tabs": tabsCall(call, one)
        case "windows": windowsCall(call)
        case "action", "browserAction", "pageAction": actionCall(call, one)
        case "commands": call.name == "getAll" ? call.answer(one.commands.map { ["name": $0.name, "description": $0.title, "shortcut": $0.shown] }) : call.unknown()
        case "contextMenus": contextMenusCall(call, one)
        case "notifications": notificationsCall(call, one)
        case "downloads": downloadsCall(call, one)
        case "sessions": sessionsCall(call)
        case "history": historyCall(call)
        case "bookmarks": bookmarksCall(call)
        case "topSites": call.answer(model.history.distinct(20) { URL(string: $0.address)?.host() ?? $0.address }.map { ["url": $0.address, "title": $0.title] })
        case "sidePanel": sidePanelCall(call, one)
        case "search": searchCall(call)
        case "identity": identityCall(call)
        case "omnibox": omniboxCall(call, one)
        case "browsingData": browsingDataCall(call)
        case "debugger": debuggerCall(call, one)
        case "tabGroups": tabGroupsCall(call)
        case "readingList": readingListCall(call)
        case "tts": speech.call(call)
        case "fontSettings": fontSettingsCall(call)
        default: call.unknown()
        }
    }

    // MARK: Tabs

    /// The tab with the number in this argument, without one the shown tab. Answers the call if there is none.
    private func tab(_ call: Call, _ index: Int = 0) -> Tab? {
        let number = call.number(index)
        let tab = number == nil ? model.active : tabs.first { $0.number == number }
        if tab == nil { call.fail(number.map { "No tab with id: \($0)." } ?? "No active tab.") }
        return tab
    }

    /// All tabs with these numbers, or an answer.
    private func found(_ call: Call, _ numbers: [Int]) -> [Tab]? {
        let found = numbers.compactMap { number in tabs.first { $0.number == number } }
        if let missing = numbers.first(where: { number in !found.contains { $0.number == number } }) { call.fail("No tab with id: \(missing)."); return nil }
        return found
    }

    /// The full address, or nil for one that an extension may not open.
    private func resolve(_ address: String, for id: String) -> String? {
        guard let url = URL(string: address, relativeTo: URL(string: "chrome-extension://\(id)/"))?.absoluteURL else { return nil }
        if url.scheme == "chrome", url.host() == "newtab" { return "" }
        // The pages of another extension trust whoever opens them.
        if url.scheme == "chrome-extension" { return url.host() == id ? url.absoluteString : nil }
        return ["http", "https", "about", "data", "blob"].contains(url.scheme?.lowercased() ?? "") ? url.absoluteString : nil
    }

    /// The place among all tabs for a place among those that extensions see.
    private func place(_ index: Int?) -> Int? {
        let tabs = tabs
        guard let index, tabs.indices.contains(index) else { return nil }
        return model.tabs.firstIndex { $0 === tabs[index] }
    }

    private func query(_ wanted: JSON, for id: String) -> [Tab] {
        let patterns = wanted["url"] as? [String] ?? (wanted["url"] as? String).map { [$0] }, title = wanted["title"] as? String, tabs = tabs
        let window = wanted["windowId"] as? Int
        return tabs.indices.filter { index in
            let tab = tabs[index], active = tab === model.active
            func differs(_ key: String, _ value: Bool) -> Bool { (wanted[key] as? Bool).map { $0 != value } ?? false }
            if differs("active", active) || differs("highlighted", active) || differs("audible", tab.playing) || differs("discarded", tab.page == nil) || differs("pinned", tab.pinned) { return false }
            if differs("muted", tab.muted) || differs("frozen", false) || differs("autoDiscardable", true) || differs("currentWindow", true) || differs("lastFocusedWindow", true) { return false }
            if let status = wanted["status"] as? String, status != self.status(of: tab) { return false }
            if let wanted = wanted["index"] as? Int, wanted != index { return false }
            if let window, window != -2, window != self.window(of: tab) { return false }
            if let kind = wanted["windowType"] as? String, kind != windows[tab.id]?.kind ?? "normal" { return false }
            if let group = wanted["groupId"] as? Int, group != tab.group ?? -1 { return false }
            guard patterns != nil || title != nil else { return true }
            guard canSee(tab, id) else { return false }
            if let patterns, !patterns.contains(where: { matches($0, address(of: tab)) }) { return false }
            return title.map { glob($0, tab.name, single: true) } ?? true
        }.map { tabs[$0] }
    }

    private func tabsCall(_ call: Call, _ one: Extension) {
        func describe(_ tab: Tab) -> JSON { self.describe(tab, for: one.id) }
        switch call.name {
        case "get": if let tab = tab(call) { call.answer(describe(tab)) }
        case "getCurrent": if let tab = tabs.first(where: { $0.number == call.tab }) { call.answer(describe(tab)) } else { call.answer() }
        case "getSelected": if let tab = model.active { call.answer(describe(tab)) } else { call.fail("No active tab.") }
        case "getAllInWindow": call.answer(tabs.map(describe))
        case "query": call.answer(query(call.object(0), for: one.id).map(describe))
        case "create":
            let wanted = call.object(0)
            guard let address = resolve(wanted["url"] as? String ?? "chrome://newtab", for: one.id) else { return call.fail("Solen does not open this address for an extension.") }
            let shown = wanted["active"] as? Bool ?? wanted["selected"] as? Bool ?? true
            let tab = model.add(address, at: place(wanted["index"] as? Int), shown: shown)
            if wanted["pinned"] as? Bool == true { model.pin(tab, true) }
            call.answer(describe(tab))
        case "update":
            guard let tab = tab(call) else { return }
            let wanted = call.object(1)
            if let text = wanted["url"] as? String {
                guard let address = resolve(text, for: one.id) else { return call.fail("Solen does not open this address for an extension.") }
                model.wake(tab)
                tab.page?.load(address.isEmpty ? "about:blank" : address)
            }
            if ["active", "selected", "highlighted"].contains(where: { wanted[$0] as? Bool == true }) { model.select(tab) }
            if let muted = wanted["muted"] as? Bool { tab.setMuted(muted) }
            if let pinned = wanted["pinned"] as? Bool, pinned != tab.pinned { model.pin(tab, pinned) }
            call.answer(describe(tab))
        case "remove":
            guard let found = found(call, call.numbers(0)) else { return }
            call.answer()
            // The caller may be one of them.
            DispatchQueue.main.async { [model] in found.forEach(model.close) }
        case "reload":
            guard let tab = tab(call) else { return }
            if tab.page == nil { model.wake(tab) } else { tab.page?.reload() }
            call.answer()
        case "duplicate":
            guard let tab = tab(call) else { return }
            call.answer(describe(model.add(tab.address, at: model.tabs.firstIndex { $0 === tab }.map { $0 + 1 })))
        case "move":
            guard let found = found(call, call.numbers(0)) else { return }
            var index = call.object(1)["index"] as? Int ?? -1
            for tab in found {
                model.move(tab, to: place(index) ?? model.tabs.count)
                if index >= 0 { index += 1 }
            }
            if call.value(0) is [Any] { call.answer(found.map(describe)) } else if let tab = found.first { call.answer(describe(tab)) }
        case "highlight":
            let wanted = call.object(0)["tabs"], tabs = tabs
            guard let index = wanted as? Int ?? (wanted as? [Int])?.first, tabs.indices.contains(index) else { return call.fail("No tab at this index.") }
            model.select(tabs[index])
            call.answer(describeWindow(window(of: tabs[index]), full: true, for: one.id))
        case "discard":
            guard let tab = tab(call) else { return }
            model.discard(tab)
            tab.page == nil ? call.answer(describe(tab)) : call.fail("This tab is in use.")
        case "goBack", "goForward":
            guard let tab = tab(call) else { return }
            let back = call.name == "goBack"
            guard back ? tab.canGoBack : tab.canGoForward else { return call.fail("Cannot find a next page in history.") }
            if back { tab.page?.goBack() } else { tab.page?.goForward() }
            call.answer()
        case "captureVisibleTab":
            guard let tab = model.current, !tab.isPrivate, let page = tab.page, canAccess(tab, one.id) else { return call.fail("Either the '<all_urls>' or 'activeTab' permission is required.") }
            let options = call.object(1), quality = Double(options["quality"] as? Int ?? 92) / 100
            page.snapshot(withWidth: screen?.pageSize.width ?? 800) { image in
                let png = options["format"] as? String == "png"
                guard let image, let data = png ? image.pngData() : image.jpegData(compressionQuality: quality) else { return call.fail("Failed to capture tab: image readback failed") }
                call.answer("data:image/\(png ? "png" : "jpeg");base64," + data.base64EncodedString())
            }
        case "getZoom": if let tab = tab(call) { call.answer(tab.zoom ?? 1) }
        case "setZoomSettings":
            guard tab(call) != nil else { return }
            let settings = call.value(1) as? JSON ?? call.value(0) as? JSON
            settings?["mode"] as? String ?? "automatic" == "automatic" ? call.answer() : call.fail("Solen zooms every page itself.")
        case "getZoomSettings": if tab(call) != nil { call.answer(["mode": "automatic", "scope": "per-origin", "defaultZoomFactor": 1] as JSON) }
        case "setZoom":
            guard let tab = tab(call) else { return }
            let wanted = call.value(1) as? Double ?? 0, old = tab.zoom ?? 1, new = wanted > 0 ? min(max(wanted, 0.25), 5) : 1
            guard tab.zoom != nil else { return call.fail("This page cannot be zoomed.") }
            tab.setZoom(new)
            if old != new { send("tabs.onZoomChange", [["tabId": tab.number, "oldZoomFactor": old, "newZoomFactor": new, "zoomSettings": ["mode": "automatic", "scope": "per-origin", "defaultZoomFactor": 1]] as JSON]) }
            call.answer()
        case "detectLanguage":
            guard let tab = tab(call) else { return }
            // Only the title is known here.
            call.answer(canSee(tab, one.id) ? NLLanguageRecognizer.dominantLanguage(for: tab.name)?.rawValue ?? "und" : "und")
        case "group":
            let wanted = call.object(0)
            guard let chosen = found(call, wanted["tabIds"] as? [Int] ?? (wanted["tabIds"] as? Int).map { [$0] } ?? []) else { return }
            if let id = wanted["groupId"] as? Int, !visibleGroups.contains(where: { $0.id == id }) { return call.fail("No group with id: \(id).") }
            let id = wanted["groupId"] as? Int ?? model.makeGroup()
            model.put(chosen, in: id)
            call.answer(id)
        case "ungroup":
            guard let chosen = found(call, call.numbers(0)) else { return }
            model.put(chosen, in: nil)
            call.answer()
        default: call.unknown()
        }
    }

    // MARK: Tab groups

    /// Extensions do not learn about private tabs.
    private var visibleGroups: [TabGroup] { model.groups.filter { group in !group.isPrivate && tabs.contains { $0.group == group.id } } }
    func describe(_ group: TabGroup) -> JSON { ["id": group.id, "title": group.title, "color": group.color, "collapsed": group.collapsed, "windowId": 1, "shared": false] }

    private func tabGroupsCall(_ call: Call) {
        if call.name == "query" {
            let wanted = call.object(0)
            return call.answer(visibleGroups.filter { group in
                (wanted["title"] as? String).map { glob($0, group.title, single: true) } ?? true && (wanted["color"] as? String).map { $0 == group.color } ?? true
                    && (wanted["collapsed"] as? Bool).map { $0 == group.collapsed } ?? true && (wanted["shared"] as? Bool) != true
            }.map(describe))
        }
        let id = call.number(0) ?? -1, wanted = call.object(1)
        func answer() { if let group = model.groups.first(where: { $0.id == id }) { call.answer(describe(group)) } else { call.answer() } }
        guard let group = visibleGroups.first(where: { $0.id == id }) else { return call.fail("No group with id: \(id).") }
        switch call.name {
        case "get": answer()
        case "update":
            if let color = wanted["color"] as? String, !TabGroup.colors.contains(where: { $0.0 == color }) { return call.fail("Unknown color.") }
            model.change(group) {
                $0.title = wanted["title"] as? String ?? $0.title
                $0.color = wanted["color"] as? String ?? $0.color
            }
            if let collapsed = wanted["collapsed"] as? Bool, collapsed != group.collapsed { model.fold(group, collapsed) }
            answer()
        case "move":
            let index = wanted["index"] as? Int ?? -1, members = model.tabs(of: group)
            model.reorder { all in
                all.removeAll { $0.group == id }
                let others = all.filter { !$0.isPrivate }
                let place = others.indices.contains(index) ? all.firstIndex { $0 === others[index] } ?? all.count : all.count
                all.insert(contentsOf: members, at: place)
            }
            send("tabGroups.onMoved", [describe(group)])
            answer()
        default: call.unknown()
        }
    }

    // MARK: Windows

    private func describeWindow(_ number: Int, full: Bool, for id: String) -> JSON {
        let size = screen?.pageSize ?? .zero, tabs = tabs.filter { window(of: $0) == number }
        var info: JSON = [
            "id": number, "focused": number == focusedWindow, "top": 0, "left": 0, "width": Int(size.width), "height": Int(size.height), "incognito": false,
            "type": tabs.first.flatMap { windows[$0.id]?.kind } ?? "normal", "state": "maximized", "alwaysOnTop": false,
        ]
        if full { info["tabs"] = tabs.map { describe($0, for: id) } }
        return info
    }

    private func windowsCall(_ call: Call) {
        let here = tabs.first { $0.number == call.tab } ?? model.active, current = here.map { window(of: $0) } ?? 1
        func full(_ index: Int) -> Bool { call.object(index)["populate"] as? Bool == true }
        /// The window with the number in the first argument, or an answer.
        func wanted() -> Int? {
            let number = call.number(0) ?? -2
            if number == -2 { return current }
            if number == 1 || windows.values.contains(where: { $0.number == number }) { return number }
            call.fail("No window with id: \(number).")
            return nil
        }
        switch call.name {
        case "get": if let number = wanted() { call.answer(describeWindow(number, full: full(1), for: call.id)) }
        case "getCurrent": call.answer(describeWindow(current, full: full(0), for: call.id))
        case "getLastFocused": call.answer(describeWindow(model.active.map { window(of: $0) } ?? 1, full: full(0), for: call.id))
        case "getAll":
            let all = Set(windows.values.map(\.number)).union([1]).sorted().map { describeWindow($0, full: full(0), for: call.id) }
            let kinds = call.object(0)["windowTypes"] as? [String]
            call.answer(all.filter { kinds?.contains($0["type"] as? String ?? "") ?? true })
        case "create":
            let wanted = call.object(0)
            if wanted["incognito"] as? Bool == true { return call.fail("Extensions do not work in private tabs.") }
            let texts = wanted["url"] as? [String] ?? [wanted["url"] as? String ?? "chrome://newtab"], addresses = texts.compactMap { resolve($0, for: call.id) }
            guard addresses.count == texts.count else { return call.fail("Solen does not open this address for an extension.") }
            var made: [Tab] = []
            if let number = wanted["tabId"] as? Int {
                guard let tab = tabs.first(where: { $0.number == number }) else { return call.fail("No tab with id: \(number).") }
                made = [tab]
            } else {
                made = addresses.map { model.add($0, shown: false) }
            }
            lastWindow += 1
            for tab in made { windows[tab.id] = (lastWindow, wanted["type"] as? String ?? "normal") }
            send("windows.onCreated", [describeWindow(lastWindow, full: false, for: "")])
            if wanted["focused"] as? Bool != false, let tab = made.first { model.select(tab) }
            call.answer(describeWindow(lastWindow, full: true, for: call.id))
        case "update":
            guard let number = wanted() else { return }
            if call.object(1)["focused"] as? Bool == true, number != current, let tab = tabs.last(where: { window(of: $0) == number }) { model.select(tab) }
            call.answer(describeWindow(number, full: false, for: call.id))
        case "remove":
            guard let number = wanted() else { return }
            if number == 1 { return call.fail("Solen's own window stays open.") }
            let found = tabs.filter { window(of: $0) == number }
            call.answer()
            DispatchQueue.main.async { [model] in found.forEach(model.close) }
        default: call.unknown()
        }
    }

    // MARK: Buttons

    private static let colors = [
        "black": [0, 0, 0, 255], "white": [255, 255, 255, 255], "red": [255, 0, 0, 255], "green": [0, 128, 0, 255], "blue": [0, 0, 255, 255], "gray": [128, 128, 128, 255],
        "grey": [128, 128, 128, 255], "orange": [255, 165, 0, 255], "yellow": [255, 255, 0, 255], "purple": [128, 0, 128, 255], "transparent": [0, 0, 0, 0],
    ]

    /// A CSS color or four numbers, as four numbers.
    private func color(_ value: Any?) -> [Int]? {
        if let numbers = value as? [Int] { return numbers.count == 4 && numbers.allSatisfy((0...255).contains) ? numbers : nil }
        guard let text = (value as? String)?.lowercased().trimmingCharacters(in: .whitespaces) else { return nil }
        if text.hasPrefix("rgb") {
            var numbers = text.split { !"0123456789.".contains($0) }.compactMap { Double($0) }
            guard numbers.count >= 3, numbers.allSatisfy({ $0 <= 255 }) else { return nil }
            if numbers.count > 3 { numbers[3] *= 255 } else { numbers.append(255) }
            return numbers.prefix(4).map { Int(min($0, 255)) }
        }
        guard text.hasPrefix("#") else { return Self.colors[text] }
        var digits = String(text.dropFirst())
        if digits.count < 5 { digits = digits.map { "\($0)\($0)" }.joined() }
        if digits.count == 6 { digits += "ff" }
        guard digits.count == 8, let number = UInt32(digits, radix: 16) else { return nil }
        return [24, 16, 8, 0].map { Int(number >> $0 & 255) }
    }

    private func actionCall(_ call: Call, _ one: Extension) {
        let details = call.object(0), number = details["tabId"] as? Int ?? call.number(0)
        if let number, !tabs.contains(where: { $0.number == number }) { return call.fail("No tab with id: \(number).") }
        func set(_ key: String, _ value: Any?) { self.set(key, value, one, number); call.answer() }
        switch call.name {
        case "setTitle": set("title", details["title"] as? String)
        case "getTitle": call.answer(title(one, number))
        case "setPopup": set("popup", details["popup"] as? String)
        case "getPopup": call.answer(popup(one, number))
        case "setBadgeText": set("badge", details["text"] as? String)
        case "getBadgeText": call.answer(setting("badge", one, number) as? String ?? "")
        case "setBadgeBackgroundColor", "setBadgeTextColor":
            guard let color = color(details["color"]) else { return call.fail("The color specification could not be parsed.") }
            set(call.name == "setBadgeTextColor" ? "front" : "back", color)
        case "getBadgeBackgroundColor": call.answer(setting("back", one, number) as? [Int] ?? [0, 0, 0, 0])
        case "getBadgeTextColor": call.answer(setting("front", one, number) as? [Int] ?? [0, 0, 0, 0])
        case "setIcon":
            // The engine passes image data on as a PNG in Base64, one for each size.
            if let picture = Extension.best(details["imageData"]) { return set("icon", picture.hasPrefix("data:") ? picture : "data:image/png;base64," + picture) }
            guard let path = Extension.best(details["path"]) else { return call.fail("Icon invalid.") }
            set("icon", path)
        case "enable", "show": set("enabled", true)
        case "disable", "hide": set("enabled", false)
        case "isEnabled": call.answer(isEnabled(one, number))
        case "getUserSettings": call.answer(["isOnToolbar": isPinned(one)])
        case "openPopup":
            let popup = popup(one, model.current?.number)
            guard !popup.isEmpty, model.current?.isPrivate == false else { return call.fail("Extension does not have a popup on the active tab.") }
            screen?.showPopup(popup, of: one)
            call.answer()
        default: call.unknown()
        }
    }

    // MARK: Context menus

    private func contextMenusCall(_ call: Call, _ one: Extension) {
        var all = menus(one.id)
        func place(_ id: Any?) -> Int? { id.flatMap { id in all.firstIndex { "\($0["id"] ?? "")" == "\(id)" } } }
        func missing(_ id: Any?) { call.fail("Cannot find menu item with id \(id ?? "")") }
        switch call.name {
        case "create":
            var item = call.object(0)
            let id = item["id"] ?? item.removeValue(forKey: "generatedId") ?? UUID().uuidString
            if place(id) != nil { return call.fail("Cannot create item with duplicate id \(id)") }
            if let parent = item["parentId"], place(parent) == nil { return missing(parent) }
            if item["type"] as? String != "separator", (item["title"] as? String ?? "").isEmpty { return call.fail("All menu items except for separators must have a title") }
            item["id"] = id
            all.append(item)
        case "update":
            guard let index = place(call.value(0)) else { return missing(call.value(0)) }
            all[index].merge(call.object(1).filter { $0.key != "id" && !($0.value is NSNull) }) { $1 }
        case "remove":
            guard let index = place(call.value(0)) else { return missing(call.value(0)) }
            var gone = ["\(all.remove(at: index)["id"] ?? "")"]
            while let id = gone.popLast() {
                let below = all.filter { "\($0["parentId"] ?? "")" == id }.map { "\($0["id"] ?? "")" }
                gone += below
                all.removeAll { below.contains("\($0["id"] ?? "")") }
            }
        case "removeAll": all = []
        default: return call.unknown()
        }
        keep("menus", all, for: one.id)
        call.answer()
    }

    // MARK: Notifications

    private func notificationsCall(_ call: Call, _ one: Extension) {
        let id = call.text(0) ?? "", key = one.id + " " + id
        func show(_ id: String, _ options: JSON) {
            let key = one.id + " " + id
            notes[key] = options
            let list = (options["items"] as? [JSON] ?? []).map { "\($0["title"] ?? ""): \($0["message"] ?? "")" }
            let words = [options["message"] as? String ?? ""] + list + [options["contextMessage"] as? String ?? ""]
            screen?.showBanner(Banner(
                key: key, title: options["title"] as? String ?? one.name, text: words.filter { !$0.isEmpty }.joined(separator: "\n"),
                image: one.image(options["iconUrl"]) ?? one.icon, buttons: (options["buttons"] as? [JSON] ?? []).prefix(2).compactMap { $0["title"] as? String },
                stays: options["requireInteraction"] as? Bool == true
            ) { [weak self] event in
                guard let self, notes[key] != nil else { return }
                switch event {
                case .tapped: send("notifications.onClicked", [id], to: one.id, gesture: true)
                case let .button(index): send("notifications.onButtonClicked", [id, index], to: one.id, gesture: true)
                case let .closed(byUser):
                    notes[key] = nil
                    send("notifications.onClosed", [id, byUser], to: one.id)
                }
            })
        }
        switch call.name {
        case "create":
            let id = id.isEmpty ? UUID().uuidString : id, options = call.object(1)
            guard options["title"] is String, options["message"] is String else { return call.fail("Some of the required properties are missing: type, iconUrl, title and message.") }
            show(id, options)
            call.answer(id)
        case "update":
            guard let old = notes[key] else { return call.answer(false) }
            show(id, old.merging(call.object(1).filter { !($0.value is NSNull) }) { $1 })
            call.answer(true)
        case "clear":
            let known = notes.removeValue(forKey: key) != nil
            screen?.hideBanner(key)
            call.answer(known)
        case "getAll":
            call.answer(Dictionary(uniqueKeysWithValues: notes.keys.filter { $0.hasPrefix(one.id + " ") }.map { (String($0.dropFirst(one.id.count + 1)), true) }))
        case "getPermissionLevel": call.answer("granted")
        default: call.unknown()
        }
    }

    // MARK: Downloads

    private func change(_ item: Download, _ state: String, error: String? = nil) {
        var delta: JSON = ["id": item.number, "state": ["previous": item.state, "current": state]]
        item.state = state
        item.error = error
        item.end = .now
        delta["error"] = error.map { ["current": $0] }
        delta["filename"] = item.file.map { ["current": "/Downloads/" + $0.lastPathComponent] }
        item.task = nil
        send("downloads.onChanged", [delta])
    }

    /// A page's own download is on disk.
    func downloaded(_ path: String) {
        guard !isEmpty else { return }
        let item = Download((downloads.last?.number ?? 0) + 1, "", file: URL(fileURLWithPath: path))
        downloads.append(item)
        send("downloads.onCreated", [item.described])
        change(item, "complete")
    }

    private func download(_ call: Call, _ one: Extension) {
        let wanted = call.object(0)
        guard let address = wanted["url"] as? String, let url = URL(string: address), let scheme = url.scheme?.lowercased() else { return call.fail("Invalid URL") }
        guard ["http", "https", "data"].contains(scheme) else { return call.fail("Solen downloads only http, https and data addresses for extensions.") }
        let asked = (wanted["filename"] as? String).map { ($0 as NSString).lastPathComponent }.flatMap { ["", ".", "..", "/"].contains($0) ? nil : $0 }
        let item = Download((downloads.last?.number ?? 0) + 1, address, by: one)
        downloads.append(item)
        call.answer(item.number)
        send("downloads.onCreated", [item.described])
        let overwrite = wanted["conflictAction"] as? String == "overwrite"

        func finish(_ name: String?, _ type: String?, _ save: (URL) throws -> Void) {
            let name = asked ?? name.map { ($0 as NSString).lastPathComponent } ?? "download"
            let file = overwrite ? DownloadFolder.url.appending(path: name) : DownloadFolder.file(name)
            if overwrite {
                try? FileManager.default.createDirectory(at: DownloadFolder.url, withIntermediateDirectories: true)
                try? FileManager.default.removeItem(at: file)
            }
            item.type = type ?? ""
            do { try save(file) } catch { return change(item, "interrupted", error: "FILE_FAILED") }
            item.file = file
            change(item, "complete")
            screen?.showNote(L("Downloaded") + ": " + file.lastPathComponent)
        }
        if scheme == "data" {
            let head = address.dropFirst(5).prefix { $0 != "," }, body = String(address.dropFirst(6 + head.count))
            let data = head.hasSuffix(";base64") ? Data(base64Encoded: body.removingPercentEncoding ?? body, options: .ignoreUnknownCharacters) : body.removingPercentEncoding.map { Data($0.utf8) }
            guard let data else { return change(item, "interrupted", error: "FILE_FAILED") }
            return finish(nil, head.split(separator: ";").first.map(String.init)) { try data.write(to: $0) }
        }
        var request = URLRequest(url: url)
        request.httpMethod = wanted["method"] as? String ?? "GET"
        request.httpBody = (wanted["body"] as? String).map { Data($0.utf8) }
        for header in wanted["headers"] as? [JSON] ?? [] { if let name = header["name"] as? String { request.setValue(header["value"] as? String, forHTTPHeaderField: name) } }
        let task = session.downloadTask(with: request) { [weak self] temporary, response, _ in
            // The file is gone after this block.
            let kept = URL.temporaryDirectory.appending(path: UUID().uuidString), status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let moved = temporary.map { (try? FileManager.default.moveItem(at: $0, to: kept)) != nil } ?? false
            DispatchQueue.main.async {
                guard item.state == "in_progress" else { try? FileManager.default.removeItem(at: kept); return }
                if moved, (200..<300).contains(status) {
                    finish(response?.suggestedFilename, response?.mimeType) { try FileManager.default.moveItem(at: kept, to: $0) }
                } else {
                    try? FileManager.default.removeItem(at: kept)
                    self?.change(item, "interrupted", error: moved ? "SERVER_FAILED" : "NETWORK_FAILED")
                }
            }
        }
        item.task = task
        task.resume()
    }

    private func find(_ wanted: JSON) -> [Download] {
        func fits(_ item: Download) -> Bool {
            let info = item.described
            for key in ["id", "url", "finalUrl", "filename", "mime", "state", "danger", "paused", "exists", "error", "bytesReceived", "totalBytes", "fileSize", "startTime", "endTime"] {
                if let value = wanted[key], !(value is NSNull), "\(value)" != "\(info[key] ?? "")" { return false }
            }
            for (key, field) in [("filenameRegex", "filename"), ("urlRegex", "url"), ("finalUrlRegex", "finalUrl")] {
                if let pattern = wanted[key] as? String, (info[field] as? String ?? "").range(of: pattern, options: .regularExpression) == nil { return false }
            }
            for word in wanted["query"] as? [String] ?? [] {
                let found = "\(info["filename"] ?? "") \(item.address)".localizedCaseInsensitiveContains(word.drop { $0 == "-" })
                if found == word.hasPrefix("-") { return false }
            }
            for (key, date, after) in [("startedAfter", item.start, true), ("startedBefore", item.start, false), ("endedAfter", item.end ?? .distantFuture, true), ("endedBefore", item.end ?? .distantFuture, false)] {
                if let text = wanted[key] as? String, let limit = Self.date(text), after ? date <= limit : date >= limit { return false }
            }
            return true
        }
        var found = downloads.filter(fits)
        if (wanted["orderBy"] as? [String])?.first?.hasPrefix("-") == true { found.reverse() }
        return Array(found.prefix(max(wanted["limit"] as? Int ?? 1000, 0)))
    }

    /// ISO 8601 or milliseconds since 1970.
    private static func date(_ text: String) -> Date? {
        Double(text).map { Date(timeIntervalSince1970: $0 / 1000) } ?? (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))) ?? (try? Date(text, strategy: .iso8601))
    }

    private func downloadsCall(_ call: Call, _ one: Extension) {
        let item = call.number(0).flatMap { number in downloads.first { $0.number == number } }
        switch call.name {
        case "download": return download(call, one)
        case "search": return call.answer(find(call.object(0)).map(\.described))
        case "erase":
            let gone = find(call.object(0)).filter { $0.task == nil }.map(\.number)
            downloads.removeAll { gone.contains($0.number) }
            call.answer(gone)
            return gone.forEach { send("downloads.onErased", [$0]) }
        case "showDefaultFolder": screen?.showPanel(.downloads); return call.answer()
        case "setShelfEnabled", "setUiOptions": return call.answer()
        case "pause", "resume", "cancel", "open", "show", "removeFile", "acceptDanger": break
        default: return call.unknown()
        }
        guard let item else { return call.fail("Invalid download id") }
        switch call.name {
        case "pause", "resume":
            guard let task = item.task else { return call.fail("Download must be in progress") }
            item.paused = call.name == "pause"
            if item.paused { task.suspend() } else { task.resume() }
        case "cancel":
            item.task?.cancel()
            if item.task != nil { change(item, "interrupted", error: "USER_CANCELED") }
        case "removeFile":
            guard let file = item.file, (try? FileManager.default.removeItem(at: file)) != nil else { return call.fail("The file is not there any more.") }
        case "open", "show":
            guard item.file != nil else { return call.fail("Download must be complete") }
            screen?.showPanel(.downloads)
        default: break
        }
        call.answer()
    }

    // MARK: History, bookmarks, closed tabs

    func describe(_ page: Page) -> JSON { ["id": page.id.uuidString, "url": page.address, "title": page.title, "lastVisitTime": milliseconds(page.date), "visitCount": 1, "typedCount": 0] }
    private func milliseconds(_ date: Date) -> Double { (date.timeIntervalSince1970 * 1000).rounded() }

    private func historyCall(_ call: Call) {
        let wanted = call.object(0), address = wanted["url"] as? String
        func date(_ key: String) -> Date? { (wanted[key] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) } }
        switch call.name {
        case "search":
            let words = (wanted["text"] as? String ?? "").split(separator: " "), limit = wanted["maxResults"] as? Int ?? 100
            let start = date("startTime") ?? .now.addingTimeInterval(-86400), end = date("endTime") ?? .distantFuture
            let found = model.history.lazy.filter { page in
                page.date >= start && page.date < end && words.allSatisfy { page.title.localizedCaseInsensitiveContains($0) || page.address.localizedCaseInsensitiveContains($0) }
            }.distinct(limit == 0 ? .max : max(limit, 0)) { $0.address }
            let counts = model.history.reduce(into: [String: Int]()) { $0[$1.address, default: 0] += 1 }
            call.answer(found.map { describe($0).merging(["visitCount": counts[$0.address] ?? 1]) { $1 } })
        case "getVisits":
            call.answer(model.history.filter { $0.address == address }.map {
                ["id": $0.id.uuidString, "visitId": $0.id.uuidString, "visitTime": milliseconds($0.date), "referringVisitId": "0", "transition": "link", "isLocal": true] as JSON
            })
        case "addUrl":
            guard let address, let url = URL(string: address), url.scheme != nil else { return call.fail("Url is invalid.") }
            model.addHistory(Page(title: url.host() ?? address, address: address))
            call.answer()
        case "deleteUrl": model.removeHistory { $0.address == address }; call.answer()
        case "deleteRange":
            guard let start = date("startTime"), let end = date("endTime") else { return call.fail("The range is invalid.") }
            model.removeHistory { $0.date >= start && $0.date < end }
            call.answer()
        case "deleteAll": model.removeHistory { _ in true }; call.answer()
        default: call.unknown()
        }
    }

    func describe(_ page: Page, at index: Int) -> JSON {
        var node: JSON = ["id": page.id.uuidString, "parentId": page.folder?.uuidString ?? "1", "index": index, "title": page.title, "dateAdded": milliseconds(page.date), "syncing": false]
        if !page.isFolder { node["url"] = page.address }
        return node
    }

    /// Extensions see Solen's bookmarks as the bookmarks bar, folder "1" below the root "0".
    private func bookmarksCall(_ call: Call) {
        let all = model.bookmarks
        func children(_ folder: UUID?, full: Bool) -> [JSON] { all.inside(folder).enumerated().map { node($1, at: $0, full: full) } }
        func node(_ page: Page, at index: Int, full: Bool) -> JSON {
            let own = describe(page, at: index)
            return full && page.isFolder ? own.merging(["children": children(page.id, full: true)]) { $1 } : own
        }
        func node(_ id: String, full: Bool = false) -> JSON? {
            var bar: JSON = ["id": "1", "parentId": "0", "index": 0, "title": L("Bookmarks"), "folderType": "bookmarks-bar", "syncing": false], root: JSON = ["id": "0", "title": "", "syncing": false]
            if full { bar["children"] = children(nil, full: true); root["children"] = [bar] }
            return id == "0" ? root : id == "1" ? bar : all.first { $0.id.uuidString == id }.map { node($0, at: all.place(of: $0), full: full) }
        }
        /// The folder with this id, nil for the bar, or an answer.
        func folder(_ id: String?) -> UUID?? {
            guard let id, id != "1" else { return .some(nil) }
            if let folder = all.first(where: { $0.isFolder && $0.id.uuidString == id }) { return folder.id }
            call.fail("Can't find parent bookmark for id.")
            return nil
        }
        func answer(_ page: Page) { call.answer(describe(page, at: model.bookmarks.place(of: page))) }
        let id = call.text(0) ?? "", found = all.first { $0.id.uuidString == id }
        switch call.name {
        case "get":
            let ids = call.value(0) as? [String] ?? [id], nodes = ids.compactMap { node($0) }
            nodes.count == ids.count ? call.answer(nodes) : call.fail("Can't find bookmark for id.")
        case "getTree": call.answer([node("0", full: true) ?? [:]])
        case "getSubTree": if let node = node(id, full: true) { call.answer([node]) } else { call.fail("Can't find bookmark for id.") }
        case "getChildren":
            if id == "0" { return call.answer([node("1") ?? [:]]) }
            guard id == "1" || found != nil else { return call.fail("Can't find bookmark for id.") }
            call.answer(found?.isFolder == false ? [] : children(found?.id, full: false))
        case "getRecent": call.answer(all.filter { !$0.isFolder }.sorted { $0.date > $1.date }.prefix(max(call.number(0) ?? 0, 0)).map { describe($0, at: all.place(of: $0)) })
        case "search":
            let wanted = call.object(0), words = (call.text(0) ?? wanted["query"] as? String ?? "").split(separator: " ")
            call.answer(all.filter { page in
                (wanted["url"] as? String).map { $0 == page.address } ?? true && (wanted["title"] as? String).map { $0 == page.title } ?? true
                    && words.allSatisfy { page.title.localizedCaseInsensitiveContains($0) || page.address.localizedCaseInsensitiveContains($0) }
            }.map { describe($0, at: all.place(of: $0)) })
        case "create":
            let wanted = call.object(0), address = wanted["url"] as? String ?? ""
            guard address.isEmpty || URL(string: address)?.scheme != nil else { return call.fail("Invalid URL.") }
            guard let folder = folder(wanted["parentId"] as? String) else { return }
            let page = Page(title: wanted["title"] as? String ?? address, address: address, folder: folder)
            model.changeBookmarks { $0.put(page, at: wanted["index"] as? Int) }
            answer(page)
        case "update":
            guard var page = found, let index = all.firstIndex(where: { $0.id == page.id }) else { return call.fail("Can't find bookmark for id.") }
            let wanted = call.object(1)
            if let title = wanted["title"] as? String { page.title = title }
            if !page.isFolder, let address = wanted["url"] as? String, URL(string: address)?.scheme != nil { page.address = address }
            model.changeBookmarks { $0[index] = page }
            answer(page)
        case "move":
            guard var page = found else { return call.fail("Can't find bookmark for id.") }
            let wanted = call.object(1)
            if let id = wanted["parentId"] as? String {
                guard let folder = folder(id) else { return }
                if let folder, all.whole(page.id).contains(folder) { return call.fail("Can't move a folder to itself or its descendant.") }
                page.folder = folder
            }
            model.changeBookmarks { $0.put(page, at: wanted["index"] as? Int) }
            answer(page)
        case "remove", "removeTree":
            guard let page = found else { return call.fail("Can't find bookmark for id.") }
            if call.name == "remove", !all.inside(page.id).isEmpty { return call.fail("Can't remove non-empty folder (use recursive to force).") }
            model.changeBookmarks { $0.drop([page.id]) }
            call.answer()
        default: call.unknown()
        }
    }

    func entry(_ page: Page) -> JSON {
        ["url": page.address, "title": page.title, "hasBeenRead": page.read == true, "creationTime": milliseconds(page.date), "lastUpdateTime": milliseconds(page.date)]
    }

    private func readingListCall(_ call: Call) {
        let wanted = call.object(0), address = wanted["url"] as? String, title = wanted["title"] as? String, read = wanted["hasBeenRead"] as? Bool
        let known = model.reading.first { $0.address == address }
        switch call.name {
        case "query":
            call.answer(model.reading.filter { page in address.map { $0 == page.address } ?? true && title.map { $0 == page.title } ?? true && read.map { $0 == (page.read == true) } ?? true }.map(entry))
        case "addEntry":
            guard let address, URL(string: address)?.scheme?.hasPrefix("http") == true else { return call.fail("URL is not supported.") }
            guard known == nil else { return call.fail("Duplicate URL.") }
            model.addReading(title ?? address, address, read: read == true)
            call.answer()
        case "updateEntry":
            guard let known else { return call.fail("URL not found.") }
            model.changeReading(known) { $0.title = title ?? $0.title; $0.read = read ?? $0.read }
            call.answer()
        case "removeEntry":
            guard let known else { return call.fail("URL not found.") }
            model.removeReading(known)
            call.answer()
        default: call.unknown()
        }
    }

    private func sessionsCall(_ call: Call) {
        switch call.name {
        case "getDevices": call.answer([Any]())
        case "getRecentlyClosed":
            let visible = model.engine.extension?(call.id, hasPermission: "tabs") == true
            call.answer(model.recentlyClosed.prefix(max(call.object(0)["maxResults"] as? Int ?? 25, 0)).map { page in
                var tab: JSON = ["index": 0, "windowId": 1, "groupId": -1, "active": false, "selected": false, "highlighted": false, "pinned": false, "incognito": false, "sessionId": page.id.uuidString,
                                 "discarded": false, "autoDiscardable": true, "frozen": false, "lastAccessed": milliseconds(page.date)]
                if visible { tab["url"] = page.address; tab["title"] = page.title }
                return ["lastModified": Int(page.date.timeIntervalSince1970), "tab": tab] as JSON
            })
        case "restore":
            guard let page = call.text(0).map({ id in model.recentlyClosed.first { $0.id.uuidString == id } }) ?? model.recentlyClosed.first else { return call.fail("There are no recently closed sessions.") }
            model.takeClosed(page)
            call.answer(["lastModified": Int(Date.now.timeIntervalSince1970), "tab": describe(model.add(page.address), for: call.id)] as JSON)
        default: call.unknown()
        }
    }

    private func browsingDataCall(_ call: Call) {
        let all = ["cache", "cacheStorage", "cookies", "fileSystems", "indexedDB", "localStorage", "serviceWorkers", "webSQL"], others = ["appcache", "downloads", "formData", "history", "passwords", "pluginData"]
        if call.name == "settings" {
            let every = Dictionary(uniqueKeysWithValues: (all + others).map { ($0, true) })
            return call.answer(["options": ["since": 0, "originTypes": ["unprotectedWeb": true]], "dataToRemove": every, "dataRemovalPermitted": every] as JSON)
        }
        guard call.name.hasPrefix("remove") else { return call.unknown() }
        let options = call.object(0), since = Date(timeIntervalSince1970: (options["since"] as? Double ?? 0) / 1000)
        let single = call.name.dropFirst(6).lowercased()
        let wanted = single.isEmpty ? Set(call.object(1).filter { $0.value as? Bool == true }.keys) : Set((all + others).filter { $0.lowercased() == single })
        // The engine empties all of its stores at once. Doing that for a part would sign the user out unasked.
        let stores = !wanted.isDisjoint(with: all)
        if stores, !wanted.isSuperset(of: ["cache", "cookies", "localStorage"]) || since > Date(timeIntervalSince1970: 0) || options["origins"] is [Any] || options["excludeOrigins"] is [Any] {
            return call.fail("Solen can only remove cookies, cache and storage of all sites and times together.")
        }
        if wanted.contains("history") { model.removeHistory { $0.date >= since } }
        if wanted.contains("downloads") { downloads.removeAll { $0.task == nil && $0.start >= since } }
        if stores { model.engine.clearBrowsingData { call.answer() } } else { call.answer() }
    }

    // MARK: Side panel

    /// The address of the panel for this tab, nil without one.
    func panel(_ one: Extension, _ tab: Int?) -> String? {
        let all = saved[one.id]?["panel"] as? JSON ?? [:], own = tab.flatMap { local[one.id]?[$0]?["panel"] as? JSON } ?? [:]
        guard own["enabled"] as? Bool ?? all["enabled"] as? Bool ?? true else { return nil }
        guard let path = own["path"] as? String ?? all["path"] as? String ?? (one.manifest["side_panel"] as? JSON)?["default_path"] as? String else { return nil }
        return path.hasPrefix(one.base) ? path : one.base + path.drop { $0 == "/" }
    }

    private func sidePanelCall(_ call: Call, _ one: Extension) {
        let options = call.object(0), number = options["tabId"] as? Int
        var all = saved[one.id]?["panel"] as? JSON ?? [:]
        switch call.name {
        case "setOptions":
            let new = options.filter { ["path", "enabled"].contains($0.key) && !($0.value is NSNull) }
            if let number { local[one.id, default: [:]][number, default: [:]]["panel"] = (local[one.id]?[number]?["panel"] as? JSON ?? [:]).merging(new) { $1 } } else { keep("panel", all.merging(new) { $1 }, for: one.id) }
            call.answer()
        case "getOptions":
            var info: JSON = ["enabled": panel(one, number) != nil]
            info["path"] = panel(one, number).map { String($0.dropFirst(one.base.count)) }
            info["tabId"] = number
            call.answer(info)
        case "setPanelBehavior":
            all["click"] = options["openPanelOnActionClick"] as? Bool ?? false
            keep("panel", all, for: one.id)
            call.answer()
        case "getPanelBehavior": call.answer(["openPanelOnActionClick": all["click"] as? Bool ?? false])
        case "getLayout": call.answer(["side": "right"])
        case "open":
            guard call.gesture else { return call.fail("`sidePanel.open()` may only be called in response to a user gesture.") }
            guard let path = panel(one, number ?? model.active?.number) else { return call.fail("No active side panel for this tab.") }
            screen?.showSidePanel(path, of: one)
            call.answer()
        case "close": screen?.closeSidePanel(of: one.id); call.answer()
        default: call.unknown()
        }
    }

    // MARK: Search, sign-in, address field

    /// The fonts of the device can be listed. The standard fonts and sizes are the engine's and stay as they are.
    private func fontSettingsCall(_ call: Call) {
        switch call.name {
        case "getFontList": call.answer(UIFont.familyNames.sorted().map { ["fontId": $0, "displayName": $0] })
        case "getFont": call.answer(["fontId": "", "levelOfControl": "not_controllable"])
        case "getDefaultFontSize": call.answer(["pixelSize": 16, "levelOfControl": "not_controllable"] as JSON)
        case "getDefaultFixedFontSize": call.answer(["pixelSize": 13, "levelOfControl": "not_controllable"] as JSON)
        case "getMinimumFontSize": call.answer(["pixelSize": 0, "levelOfControl": "not_controllable"] as JSON)
        default: call.unknown()
        }
    }

    private func searchCall(_ call: Call) {
        let wanted = call.object(0)
        guard call.name == "query", let text = wanted["text"] as? String, !text.isEmpty else { return call.fail("Empty text parameter.") }
        let address = model.search(for: text)
        if let number = wanted["tabId"] as? Int {
            guard let tab = tabs.first(where: { $0.number == number }) else { return call.fail("No tab with id: \(number).") }
            model.wake(tab)
            tab.page?.load(address)
        } else if let tab = model.active, wanted["disposition"] as? String ?? "CURRENT_TAB" == "CURRENT_TAB" { tab.page?.load(address) } else { model.add(address) }
        call.answer()
    }

    private func identityCall(_ call: Call) {
        switch call.name {
        case "getProfileUserInfo": call.answer(["email": "", "id": ""])
        case "getAccounts": call.answer([Any]())
        case "removeCachedAuthToken", "clearAllCachedAuthTokens": call.answer()
        case "getRedirectURL": call.answer("https://\(call.id).chromiumapp.org/" + (call.text(0) ?? "").drop { $0 == "/" })
        case "launchWebAuthFlow":
            let wanted = call.object(0), shown = wanted["interactive"] as? Bool == true
            guard let address = wanted["url"] as? String, ["http", "https"].contains(URL(string: address)?.scheme?.lowercased() ?? "") else { return call.fail("Authorization page could not be loaded.") }
            guard let page = shown ? model.add(address).page : model.engine.openTab(address, private: false) else { return }
            if !shown { page.setShown(false) }
            let flow = Flow(page, call, shown: shown)
            flows.append(flow)
            if !shown {
                let time = min(max(wanted["timeoutMsForNonInteractive"] as? Double ?? 60000, 0), 60000) / 1000
                DispatchQueue.main.asyncAfter(deadline: .now() + time) { [weak self] in self?.end(flow, error: "User interaction required.") }
            }
        default: call.fail("Solen has no Google account for extensions. chrome.identity.launchWebAuthFlow works.")
        }
    }

    private func end(_ flow: Flow, _ address: String? = nil, error: String = "") {
        guard let index = flows.firstIndex(where: { $0 === flow }) else { return }
        flows.remove(at: index)
        if let address { flow.call.answer(address) } else { flow.call.fail(error) }
        // Not inside the page's own message.
        DispatchQueue.main.async { [model] in
            if let tab = model.tab(of: flow.page) { model.close(tab) } else if !flow.shown { flow.page.close() }
        }
    }

    /// Whether the page is one of an extension and not a tab.
    func pageChanged(_ page: any SolenTab) -> Bool {
        guard !list.isEmpty else { return false }
        guard let flow = flows.first(where: { $0.page === page }) else { return screen?.extensionPageChanged(page) ?? false }
        if page.address.hasPrefix(flow.end) {
            end(flow, page.address)
            return true
        }
        if page.loading { flow.loading = true } else if flow.loading, !flow.shown { end(flow, error: "User interaction required.") }
        return !flow.shown
    }

    func pageClosed(_ page: any SolenTab) -> Bool {
        guard !list.isEmpty else { return false }
        guard let flow = flows.first(where: { $0.page === page }) else { return screen?.extensionPageClosed(page) ?? false }
        flows.removeAll { $0 === flow }
        flow.call.fail("The user did not approve access.")
        return !flow.shown
    }

    private func omniboxCall(_ call: Call, _ one: Extension) {
        guard let keyword = one.keyword else { return call.fail("The manifest has no omnibox keyword.") }
        /// Descriptions may contain <match>, <dim> and <url>.
        func plain(_ value: Any?) -> String {
            (value as? String ?? "").replacingOccurrences(of: "</?(match|dim|url)>", with: "", options: .regularExpression).replacingOccurrences(of: "&lt;", with: "<")
                .replacingOccurrences(of: "&gt;", with: ">").replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&apos;", with: "'").replacingOccurrences(of: "&amp;", with: "&")
        }
        switch call.name {
        case "setDefaultSuggestion": hint = Page(title: plain(call.object(0)["description"]), address: keyword + " ")
        case "sendSuggestions":
            guard typing?.id == one.id else { break }
            let pages = (call.value(1) as? [JSON] ?? []).prefix(8).map { Page(title: plain($0["description"]), address: keyword + " " + ($0["content"] as? String ?? "")) }
            screen?.suggest((hint.map { [$0] } ?? []) + pages)
        default: return call.unknown()
        }
        call.answer()
    }

    private func omnibox(_ text: String?) -> (one: Extension, rest: String)? {
        guard !list.isEmpty, let text, let space = text.firstIndex(of: " ") else { return nil }
        let word = text[..<space].lowercased()
        return list.first { $0.enabled && $0.keyword?.lowercased() == word }.map { ($0, String(text[text.index(after: space)...])) }
    }

    /// The address field changed. Whether its text belongs to an extension.
    func typed(_ text: String?) -> Bool {
        guard let found = omnibox(text) else {
            // Editing also ends right before `entered`.
            DispatchQueue.main.async { [self] in
                guard let old = typing else { return }
                send("omnibox.onInputCancelled", [], to: old.id)
                typing = nil
                hint = nil
            }
            return false
        }
        if typing == nil { send("omnibox.onInputStarted", [], to: found.one.id) }
        typing = found.one
        send("omnibox.onInputChanged", [found.rest, 0], to: found.one.id)
        return true
    }

    func entered(_ text: String) -> Bool {
        guard let found = omnibox(text) else { return false }
        typing = nil
        hint = nil
        if let tab = model.current, !tab.isPrivate { grant(tab, found.one) }
        send("omnibox.onInputEntered", [found.rest, "currentTab"], to: found.one.id, gesture: true)
        return true
    }

    // MARK: Requests of the engine itself

    private func ownCall(_ call: Call) {
        // The page that an extension wants to be shown after its removal opens without an extension.
        let one = find(call.id)
        switch call.name {
        case "openOptionsPage":
            guard let one else { return call.fail("Unknown extension.") }
            openOptions(one)
            call.answer()
        case "openTab":
            guard let address = resolve(call.text(0) ?? "", for: call.id) else { return call.fail("Solen does not open this address for an extension.") }
            model.add(address)
            call.answer()
        case "confirmUninstall":
            guard let target = call.text(0).flatMap(find), let screen else { return call.answer(false) }
            screen.ask(target.name, L("The extension and its data are removed."), accept: L("Remove Extension"), refuse: L("Cancel")) { [weak self] yes, _ in
                if yes { self?.forget(target.id) }
                call.answer(yes)
            }
        case "requestPermissions":
            guard let one else { return call.answer(false) }
            let powers = Powers(["permissions": call.value(0) ?? [Any](), "host_permissions": call.value(1) ?? [Any]()])
            if powers.sentences.isEmpty { return call.answer(true) }
            guard let screen else { return call.answer(false) }
            screen.askInstall(Question(title: String(format: L("%@ wants to do more"), one.name), accept: L("Allow"), image: one.icon, powers: powers)) { call.answer($0) }
        default: call.unknown()
        }
    }

    func openOptions(_ one: Extension) {
        guard let path = one.options else { return }
        let address = path.hasPrefix(one.base) ? path : one.base + path.drop { $0 == "/" }
        if one.optionsInTab {
            screen?.dismiss(animated: true)
            model.add(address)
        } else { screen?.showExtensionPage(address, of: one) }
    }
}

// MARK: chrome.debugger

extension Extensions {
    /// As in Chrome, not on other extensions' pages or in the store. The engine watches this as well.
    func mayDebug(_ address: String) -> Bool {
        guard let url = URL(string: address), ["http", "https"].contains(url.scheme) else { return address.isEmpty || address == "about:blank" }
        return url.host() != "chromewebstore.google.com" && !address.contains("//chrome.google.com/webstore")
    }

    fileprivate func debuggerCall(_ call: Call, _ one: Extension) {
        if call.name == "getTargets" {
            return call.answer(tabs.map { ["id": String($0.number), "tabId": $0.number, "type": "page", "title": $0.name, "url": address(of: $0), "attached": debuggers[$0.number] != nil] as JSON })
        }
        guard let number = call.object(0)["tabId"] as? Int, let tab = tabs.first(where: { $0.number == number }) else { return call.fail("No tab with given id.") }
        let source: JSON = ["tabId": number]
        switch call.name {
        case "attach":
            guard debuggers[number] == nil, !tab.printing else { return call.fail("Another debugger is already attached to the tab with id: \(number).") }
            guard mayDebug(tab.address), let page = tab.page, let debugger = Debugger(page) else { return call.fail("Cannot attach to this target.") }
            debuggers[number] = (one.id, debugger)
            debugger.onEvent = { [weak self] event in
                if let (name, values) = event { self?.send("debugger.onEvent", [source, name, values], to: one.id) } else {
                    self?.debuggers[number] = nil
                    self?.send("debugger.onDetach", [source, "target_closed"], to: one.id)
                }
            }
            call.answer()
        case "detach", "sendCommand":
            guard let (owner, debugger) = debuggers[number], owner == one.id else { return call.fail("Debugger is not attached to the tab with id: \(number).") }
            if call.name == "detach" { debugger.end(); debuggers[number] = nil; return call.answer() }
            guard let method = call.value(1) as? String else { return call.fail("Invalid command.") }
            Task { @MainActor in
                if let result = await debugger.send(method, call.object(2)) { call.answer(result) } else { call.fail("'\(method)' failed.") }
            }
        default: call.unknown()
        }
    }
}
