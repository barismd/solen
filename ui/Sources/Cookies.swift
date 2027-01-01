import SwiftUI

/// A cookie that the open page and everything in it can use.
struct Cookie: Identifiable, Hashable {
    let name, value, domain, path: String
    /// Nil if it goes when Solen ends.
    let until: Date?
    /// Set if it only counts inside one other website, as the engine wants it back.
    let place: Data?

    var id: Self { self }
    var host: String { domain.hasPrefix(".") ? String(domain.dropFirst()) : domain }

    init?(_ info: [String: Any]) {
        guard let name = info["name"] as? String, let domain = info["domain"] as? String else { return nil }
        (self.name, self.domain) = (name, domain)
        value = info["value"] as? String ?? ""
        path = info["path"] as? String ?? "/"
        let end = (info["expires"] as? NSNumber)?.doubleValue ?? -1
        until = info["session"] as? Bool == true || end < 0 ? nil : Date(timeIntervalSince1970: end)
        place = (info["partitionKey"] as? [String: Any]).flatMap { try? JSONSerialization.data(withJSONObject: $0, options: .sortedKeys) }
    }
}

@MainActor extension Tab {
    /// Asks the engine through the developer tools, those that are attached already or some for this one question.
    private func withTools<Answer>(of extensions: Extensions, _ work: (Debugger) async -> Answer) async -> Answer? {
        if let (_, attached) = extensions.debuggers[number] { return await work(attached) }
        guard let page, let own = Debugger(page, tools: true) else { return nil }
        defer { own.end() }
        return await work(own)
    }

    func cookies(_ extensions: Extensions) async -> [Cookie]? {
        await withTools(of: extensions) { tools in
            // The engine takes the addresses of frames only. Others that the page loads something from have cookies too.
            var addresses = Set<String>()
            func look(_ tree: [String: Any]) {
                let own = [(tree["frame"] as? [String: Any])?["url"] as? String], parts = (tree["resources"] as? [[String: Any]] ?? []).map { $0["url"] as? String }
                addresses.formUnion((own + parts).compactMap { $0 }.filter { $0.hasPrefix("http") })
                for child in tree["childFrames"] as? [[String: Any]] ?? [] { look(child) }
            }
            if let tree = await tools.send("Page.getResourceTree")?["frameTree"] as? [String: Any] { look(tree) }
            if addresses.isEmpty { addresses = [address] }
            return (await tools.send("Network.getCookies", ["urls": Array(addresses)])?["cookies"] as? [[String: Any]])?.compactMap(Cookie.init)
        } ?? nil
    }

    func remove(_ cookies: [Cookie], _ extensions: Extensions) async {
        _ = await withTools(of: extensions) { tools in
            for one in cookies {
                var which: [String: Any] = ["name": one.name, "domain": one.domain, "path": one.path]
                which["partitionKey"] = one.place.flatMap { try? JSONSerialization.jsonObject(with: $0) }
                _ = await tools.send("Network.deleteCookies", which)
            }
        }
    }
}

struct CookieList: View {
    @ObservedObject var model: Model
    let tab: Tab
    /// Nil until the engine has answered.
    @State private var cookies: [Cookie]?
    @State private var confirming = false

    /// The website itself first, then the others by name.
    private var groups: [(host: String, own: Bool, cookies: [Cookie])] {
        func isOwn(_ host: String) -> Bool { host == tab.host || host == "www." + tab.host || tab.host.hasSuffix("." + host) || host.hasSuffix("." + tab.host) }
        return Dictionary(grouping: cookies ?? [], by: \.host).map { ($0.key, isOwn($0.key), $0.value.sorted { ($0.name, $0.path) < ($1.name, $1.path) }) }
            .sorted { $0.1 != $1.1 ? $0.1 : $0.0 < $1.0 }
    }

    var body: some View {
        List {
            ForEach(groups, id: \.host) { group in
                Section {
                    ForEach(group.cookies) { one in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(one.name).lineLimit(1).truncationMode(.middle)
                            // Some are thousands of letters long.
                            Text(one.value.prefix(200)).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                            Text(one.until.map { String(format: L("Until %@"), $0.formatted(date: .abbreviated, time: .shortened)) } ?? L("Until Solen is closed")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .onDelete { offsets in remove(offsets.map { group.cookies[$0] }) }
                } header: {
                    HStack {
                        Text(group.host).textCase(nil).lineLimit(1).truncationMode(.middle)
                        if !group.own { Text(L("Other website")).textCase(nil).font(.caption2).padding(.horizontal, 6).padding(.vertical, 2).background(.quaternary, in: .capsule) }
                        Spacer(minLength: 8)
                        Button { remove(group.cookies) } label: { Text(L("Delete")).padding(.leading, 20).frame(minHeight: 44).contentShape(.rect) }.textCase(nil).font(.subheadline).padding(.vertical, -10).accessibilityLabel(String(format: L("Delete the cookies of %@"), group.host))
                    }
                }
            }
        }
        .overlay {
            if let cookies { if cookies.isEmpty { ContentUnavailableView(L("No Cookies"), systemImage: "circle.dotted", description: Text(L("This page stored none."))) } } else { ProgressView() }
        }
        .navigationTitle(L("Cookies"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(L("Delete All"), role: .destructive) { confirming = true }.disabled(cookies?.isEmpty != false)
                    .confirmationDialog(L("You may be signed out of these websites."), isPresented: $confirming, titleVisibility: .visible) {
                        Button(L("Delete All"), role: .destructive) { remove(cookies ?? []) }
                    }
            }
        }
        .task { await load() }
    }

    private func load() async { cookies = await tab.cookies(model.extensions) ?? [] }

    private func remove(_ gone: [Cookie]) {
        cookies?.removeAll(where: gone.contains)
        // What the engine still has afterwards is what counts: the page may have written one again.
        Task { await tab.remove(gone, model.extensions); await load() }
    }
}
