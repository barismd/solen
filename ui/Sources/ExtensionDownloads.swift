import UIKit

/// A download of a page or an extension since the start. The engine carries it out.
final class Download {
    let number: Int, id: String, start = Date()
    let by: Extension?
    /// What the extension asked for.
    let wanted: JSON
    /// After and before redirects.
    private(set) var address = "", original = ""
    private(set) var path = "", type = "", referrer = ""
    private var received = 0, total = -1
    /// Set when it is complete.
    var file: URL?
    var state = "in_progress"
    var error: String?
    var end: Date?
    var paused = false, resumable = false
    /// Comes from a private tab.
    private(set) var isPrivate = false
    /// Extensions that may still choose a name, and the last choice.
    var naming: (waiting: Set<String>, choice: (name: String, action: String)?, done: ((String, String)?) -> Void)?

    init(_ number: Int, _ id: String, by: Extension? = nil, wanted: JSON = [:]) {
        self.number = number
        self.id = id
        self.by = by
        self.wanted = wanted
        original = wanted["url"] as? String ?? ""
        address = original
    }

    func update(_ info: JSON) {
        address = info["address"] as? String ?? address
        // Its tab may be closed by now.
        isPrivate = isPrivate || info["private"] as? Bool == true
        original = info["original"] as? String ?? original
        path = info["path"] as? String ?? path
        type = info["type"] as? String ?? type
        referrer = info["referrer"] as? String ?? referrer
        received = (info["received"] as? NSNumber)?.intValue ?? received
        total = (info["total"] as? NSNumber)?.intValue ?? total
    }

    /// As extensions see it: below a folder with this name.
    var shown: String { file.map { "/Downloads/" + DownloadFolder.name(of: $0) } ?? (path.isEmpty ? "" : "/Downloads/" + (path as NSString).lastPathComponent) }

    var described: JSON {
        let size = file.flatMap { try? FileManager.default.attributesOfItem(atPath: $0.path)[.size] as? Int }
        var info: JSON = [
            "id": number, "url": original, "finalUrl": address, "referrer": referrer, "filename": shown, "incognito": isPrivate, "danger": "safe", "mime": type, "startTime": start.ISO8601Format(),
            "state": state, "paused": paused, "canResume": paused || resumable, "bytesReceived": size ?? received, "totalBytes": size ?? (total > 0 ? total : -1), "fileSize": size ?? (total > 0 ? total : -1),
            "exists": size != nil || state == "in_progress",
        ]
        info["endTime"] = end?.ISO8601Format()
        info["error"] = error
        info["byExtensionId"] = by?.id
        info["byExtensionName"] = by?.name
        return info
    }
}

extension Extensions {
    // MARK: What the engine tells

    /// An extension started this one. The answer is its number.
    func downloadStarted(_ call: Call) {
        guard let id = call.text(0) else { return call.fail("Download failed.") }
        call.answer(begin(id, by: find(call.id), wanted: call.object(1)).number)
    }

    @discardableResult private func begin(_ id: String, by: Extension? = nil, wanted: JSON = [:], _ info: JSON = [:]) -> Download {
        let item = Download((downloads.last?.number ?? 0) + 1, id, by: by, wanted: wanted)
        item.update(info)
        downloads.append(item)
        tell("downloads.onCreated", private: item.isPrivate, [item.described])
        return item
    }

    func transferred(_ info: JSON) {
        guard !isEmpty, let id = info["id"] as? String else { return }
        let item = downloads.first { $0.id == id } ?? begin(id, info)
        item.update(info)
        let state = info["state"] as? String ?? ""
        item.resumable = state == "interrupted"
        switch state {
        case "running", "paused":
            if item.state != "in_progress" { change(item, "in_progress") }
            guard item.paused != (state == "paused") else { return }
            item.paused.toggle()
            tell("downloads.onChanged", private: item.isPrivate, [["id": item.number, "paused": ["previous": !item.paused, "current": item.paused], "canResume": ["previous": !item.paused, "current": item.paused]] as JSON])
        case "interrupted", "failed": if item.state == "in_progress" { change(item, "interrupted", error: "NETWORK_FAILED") }
        case "cancelled": if item.state == "in_progress" { change(item, "interrupted", error: "USER_CANCELED") }
        // The file follows.
        default: break
        }
    }

    /// A file is complete. Extensions may choose its name before the user hears of it; `done` gets its last place.
    func downloaded(_ path: String, _ done: @escaping (String) -> Void) {
        guard let item = downloads.last(where: { $0.path == path && $0.state == "in_progress" }) else { return done(path) }
        let file = URL(filePath: path), action = item.wanted["conflictAction"] as? String ?? ""
        var own = (item.wanted["filename"] as? String).map { ($0, action) }
        // The engine has already avoided the file with the same name.
        if own == nil, action == "overwrite" { own = (file.lastPathComponent.replacingOccurrences(of: " \\(\\d+\\)(?=(\\.[^.]*)?$)", with: "", options: .regularExpression), action) }
        name(item, own?.0 ?? file.lastPathComponent) { [self] choice in
            let choice = choice ?? own
            item.file = choice.flatMap { DownloadFolder.move(file, to: $0.0, overwrite: $0.1 == "overwrite") } ?? file
            change(item, "complete")
            done(item.file?.path ?? path)
        }
    }

    private func change(_ item: Download, _ state: String, error: String? = nil) {
        var delta: JSON = ["id": item.number, "state": ["previous": item.state, "current": state]]
        if item.error != error { delta["error"] = ["previous": item.error, "current": error].compactMapValues { $0 } }
        item.state = state
        item.error = error
        item.paused = false
        item.end = state == "in_progress" ? nil : .now
        if let end = item.end { delta["endTime"] = ["current": end.ISO8601Format()] }
        if item.file != nil { delta["filename"] = ["current": item.shown] }
        tell("downloads.onChanged", private: item.isPrivate, [delta])
    }

    // MARK: Names

    /// Asks the extensions that want to choose a name. As in Chrome they have 15 seconds.
    private func name(_ item: Download, _ suggested: String, _ done: @escaping ((String, String)?) -> Void) {
        let asked = observers(private: item.isPrivate).filter { listens($0.id, "downloads.onDeterminingFilename") }.map(\.id)
        guard !asked.isEmpty else { return done(nil) }
        item.naming = (Set(asked), nil, done)
        let info = item.described.merging(["filename": suggested]) { $1 }
        for id in asked { send("downloads.onDeterminingFilename", [info], to: id) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in self?.named(item) }
    }

    private func named(_ item: Download) {
        guard let naming = item.naming else { return }
        item.naming = nil
        naming.done(naming.choice)
    }

    /// The answer of one extension; an empty name leaves it as it is.
    func determineFilename(_ call: Call) {
        guard call.name == "determineFilename" else { return call.unknown() }
        guard let item = downloads.first(where: { $0.number == call.number(0) }), item.naming?.waiting.remove(call.id) != nil else { return call.fail("Unexpected call to determineFilename") }
        let name = call.text(1) ?? ""
        if !name.isEmpty {
            guard DownloadFolder.isSafe(name) else { finish(); return call.fail("Invalid filename") }
            item.naming?.choice = (name, call.text(2) ?? "")
        }
        finish()
        call.answer()
        func finish() { if item.naming?.waiting.isEmpty == true { named(item) } }
    }

    // MARK: chrome.downloads

    private func seen(by id: String) -> [Download] { downloads.filter { !$0.isPrivate || find(id)?.seesPrivate == true } }

    private func find(_ wanted: JSON, for id: String) -> [Download] {
        func fits(_ item: Download) -> Bool {
            let info = item.described
            for key in ["id", "url", "finalUrl", "filename", "mime", "state", "danger", "paused", "exists", "error", "bytesReceived", "totalBytes", "fileSize", "startTime", "endTime"] {
                if let value = wanted[key], !(value is NSNull), "\(value)" != "\(info[key] ?? "")" { return false }
            }
            for (key, field) in [("filenameRegex", "filename"), ("urlRegex", "url"), ("finalUrlRegex", "finalUrl")] {
                if let pattern = wanted[key] as? String, (info[field] as? String ?? "").range(of: pattern, options: .regularExpression) == nil { return false }
            }
            for word in wanted["query"] as? [String] ?? [] {
                let found = "\(info["filename"] ?? "") \(item.original) \(item.address)".localizedCaseInsensitiveContains(word.drop { $0 == "-" })
                if found == word.hasPrefix("-") { return false }
            }
            for (key, date, after) in [("startedAfter", item.start, true), ("startedBefore", item.start, false), ("endedAfter", item.end ?? .distantFuture, true), ("endedBefore", item.end ?? .distantFuture, false)] {
                if let text = wanted[key] as? String, let limit = Self.date(text), after ? date <= limit : date >= limit { return false }
            }
            if let limit = wanted["totalBytesGreater"] as? Int, info["totalBytes"] as? Int ?? -1 <= limit { return false }
            if let limit = wanted["totalBytesLess"] as? Int, info["totalBytes"] as? Int ?? -1 >= limit { return false }
            return true
        }
        var found = seen(by: id).filter(fits).map { ($0, $0.described) }
        for key in (wanted["orderBy"] as? [String] ?? []).reversed() {
            let name = String(key.drop { $0 == "-" }), falls = key.hasPrefix("-")
            // Equal ones keep their order.
            found = found.enumerated().sorted { one, other in
                let (a, b) = falls ? (other.element.1[name], one.element.1[name]) : (one.element.1[name], other.element.1[name])
                if let a = a as? Int, let b = b as? Int, a != b { return a < b }
                let (first, second) = ("\(a ?? "")", "\(b ?? "")")
                return a is Int || first == second ? one.offset < other.offset : first < second
            }.map(\.element)
        }
        let limit = wanted["limit"] as? Int ?? 1000
        return (limit == 0 ? found[...] : found.prefix(max(limit, 0))).map(\.0)
    }

    /// ISO 8601 or milliseconds since 1970.
    private static func date(_ text: String) -> Date? {
        Double(text).map { Date(timeIntervalSince1970: $0 / 1000) } ?? (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))) ?? (try? Date(text, strategy: .iso8601))
    }

    func downloadsCall(_ call: Call) {
        switch call.name {
        case "search": return call.answer(find(call.object(0), for: call.id).map(\.described))
        case "erase":
            let gone = find(call.object(0), for: call.id).filter { $0.state != "in_progress" }.map(\.number)
            downloads.removeAll { gone.contains($0.number) }
            call.answer(gone)
            return gone.forEach { send("downloads.onErased", [$0]) }
        case "showDefaultFolder": screen?.showPanel(.downloads); return call.answer()
        case "setShelfEnabled", "setUiOptions": return call.answer()
        case "pause", "resume", "cancel", "open", "show", "removeFile", "acceptDanger", "getFileIcon": break
        default: return call.unknown()
        }
        guard let item = seen(by: call.id).first(where: { $0.number == call.number(0) }) else { return call.fail("Invalid download id") }
        switch call.name {
        case "pause", "resume":
            guard item.state == "in_progress" || (call.name == "resume" && item.resumable) else { return call.fail("Download must be in progress") }
            model.engine.download?(item.id, action: call.name)
        case "cancel": if item.state == "in_progress" { model.engine.download?(item.id, action: "cancel") }
        case "removeFile":
            guard item.state == "complete" else { return call.fail("Download must be complete") }
            guard let file = item.file, (try? FileManager.default.removeItem(at: file)) != nil else { return call.fail("Download file already deleted") }
            tell("downloads.onChanged", private: item.isPrivate, [["id": item.number, "exists": ["previous": true, "current": false]] as JSON])
        case "open", "show":
            guard item.file != nil else { return call.fail("Download must be complete") }
            screen?.showPanel(.downloads)
        case "getFileIcon":
            // iOS knows the icon by the name alone.
            let name = (item.shown as NSString).lastPathComponent, side = CGFloat(call.object(1)["size"] as? Int == 16 ? 16 : 32)
            guard !name.isEmpty, let icon = UIDocumentInteractionController(url: item.file ?? DownloadFolder.url.appending(path: name)).icons.last else { return call.fail("Icon not found") }
            let format = UIGraphicsImageRendererFormat(), box = CGRect(x: 0, y: 0, width: side, height: side)
            format.scale = 1
            return call.answer("data:image/png;base64," + UIGraphicsImageRenderer(size: box.size, format: format).pngData { _ in icon.draw(in: box) }.base64EncodedString())
        default: break
        }
        call.answer()
    }
}
