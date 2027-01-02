import SwiftUI

/// The websites that are visited most, newer visits counting more.
enum Frequent {
    private static var known: (key: String, pages: [Page])?

    static var hidden: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "hiddenSites") ?? []) }
        set { UserDefaults.standard.set(newValue.sorted(), forKey: "hiddenSites"); known = nil }
    }

    static func host(_ address: String) -> String? { URL(string: address)?.host().map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 } }

    private static func plain(_ text: String) -> String { text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber } }

    /// "Lighthouse - Wikipedia" has two parts; one of them is mostly the name of the website.
    private static func parts(_ title: String) -> [String] {
        title.replacing(#/^\(\d+\)\s*/#, with: "").split(separator: #/\s+[-–—·•:]\s+|\s*\|\s*/#).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// The part of the titles that is like the address, else one that most titles share, else the address itself.
    static func name(of host: String, titles: Set<String>) -> String {
        if host.contains(":") || host.allSatisfy({ $0.isNumber || $0 == "." }) { return host }
        let labels = host.split(separator: ".").dropLast().map(String.init)
        // Some pages have only their address as a title.
        let all = titles.map { Set(parts($0).filter { !$0.lowercased().hasSuffix(host) }) }
        var counts: [String: Int] = [:]
        for part in all.joined() where part.count <= 24 { counts[part, default: 0] += 1 }
        let alike = counts.keys.filter { part in
            let text = plain(part)
            return !text.isEmpty && labels.contains { plain($0) == text || text.count > 3 && plain($0).contains(text) || $0.count > 3 && text.contains(plain($0)) }
        }
        if let best = alike.min(by: { ($0.count, $0) < ($1.count, $1) }) { return best }
        if let best = counts.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }), best.value > 1, best.value * 2 >= titles.count { return best.key }
        let label = labels.last { $0.count > 3 } ?? labels.first ?? host
        return label.prefix(1).uppercased() + label.dropFirst()
    }

    /// Best first.
    static func pages(in history: [Page], at now: Date = .now) -> [Page] {
        let key = "\(history.count) \(history.first?.id.uuidString ?? "")"
        if let known, known.key == key { return known.pages }
        struct Site { var score = 0.0, parts: [String: (score: Double, visits: Int, title: String)] = [:] }
        var sites: [String: Site] = [:]
        let hidden = hidden
        for page in history where page.address.hasPrefix("http") {
            // Half as much for every ten days. After two months nothing is left of it, and the newest come first.
            let worth = pow(0.5, max(0, now.timeIntervalSince(page.date)) / 864_000)
            if worth < 0.015 { break }
            guard let host = host(page.address), !hidden.contains(host) else { continue }
            sites[host, default: Site()].score += worth
            let old = sites[host]?.parts[page.address]
            sites[host]?.parts[page.address] = ((old?.score ?? 0) + worth, (old?.visits ?? 0) + 1, old?.title ?? page.title)
        }
        let pages = sites.sorted { ($0.value.score, $1.key) > ($1.value.score, $0.key) }.prefix(24).compactMap { host, site -> Page? in
            guard let top = site.parts.max(by: { $0.value.score < $1.value.score }), let url = URL(string: top.key) else { return nil }
            let name = name(of: host, titles: Set(site.parts.values.map(\.title)))
            // Mostly the first page of the website, unless one other page is what the visits are about.
            if url.path().count > 1, url.query() == nil, top.value.visits > 2, top.value.score * 2 > site.score {
                return Page(title: parts(top.value.title).first { $0 != name } ?? name, address: top.key)
            }
            var first = URLComponents()
            (first.scheme, first.host, first.port, first.path) = (url.scheme, url.host(), url.port, "/")
            return first.string.map { Page(title: name, address: $0) }
        }
        // A page that is still there stays the same one. Else the start page would make all its tiles again after every visit, and
        // SwiftUI does not give the memory of the old ones back.
        let same = pages.map { page in known?.pages.first { $0.address == page.address && $0.title == page.title } ?? page }
        known = (key, same)
        return same
    }
}

struct StartPage: View {
    @ObservedObject var model: Model
    let open: (String) -> Void
    @State private var width = 0.0
    @State private var removing: WebApp?

    /// Twelve on an iPad and eight on an iPhone fill whole rows, whichever way the device is held.
    private var most: Int { UIDevice.current.userInterfaceIdiom == .pad ? 12 : 8 }
    private var columns: Int { width < 600 ? 4 : most == 12 ? 6 : 8 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if model.isPrivate {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(L("Private Mode"), systemImage: "hand.raised.fill").font(.title2.bold())
                        Text(L("Every tab you open here is private: history and cookies are not kept. Your other tabs stay as they are.")).foregroundStyle(.secondary)
                    }
                }
                if !model.isPrivate { apps }
                section(L("Bookmarks"), Array(model.bookmarks.inside(nil).prefix(columns == 6 ? 18 : 16)))
                if !model.isPrivate { section(L("Most Visited"), frequent, removable: true) }
            }
            .padding(24)
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
        }
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .background(Color(.systemBackground))
    }

    @ViewBuilder private var apps: some View {
        if !model.apps.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text(L("Apps")).font(.title2.bold())
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: columns), spacing: 18) {
                    ForEach(model.apps) { app in
                        Button { model.launch(app) } label: {
                            VStack(spacing: 7) {
                                AppIcon(model: model, app: app)
                                Text(app.name).font(.caption).lineLimit(2).multilineTextAlignment(.center).foregroundStyle(Color.primary)
                            }
                            .frame(maxWidth: .infinity)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { AppMenu(model: model, app: app, open: { model.launch(app, at: $0) }, addIcon: { model.addIcon(app) }, remove: { removing = app }) }
                    }
                }
            }
            .modifier(AppRemoval(model: model, app: $removing))
        }
    }

    /// Only full rows, as long as there is one.
    private var frequent: [Page] {
        let all = Frequent.pages(in: model.history), count = min(all.count, most)
        return Array(all.prefix(count < columns ? count : count - count % columns))
    }

    private func tile(_ page: Page) -> some View {
        VStack(spacing: 7) {
            if page.isFolder {
                Image(systemName: "folder.fill").font(.title2).foregroundStyle(.tint).frame(width: 56, height: 56).background(.tint.opacity(0.18), in: .rect(cornerRadius: 14))
            } else { Icon(image: Icons.image(for: page.address), name: page.title, size: 56) }
            Text(page.title).font(.caption).lineLimit(2).multilineTextAlignment(.center).foregroundStyle(Color.primary)
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
    }

    @ViewBuilder private func section(_ title: String, _ pages: [Page], removable: Bool = false) -> some View {
        if !pages.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text(title).font(.title2.bold())
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: columns), spacing: 18) {
                    ForEach(pages, id: \.self) { page in
                        if page.isFolder { Menu { BookmarkMenu(model: model, folder: page.id, open: open) } label: { tile(page) }.buttonStyle(.plain) } else {
                            Button { open(page.address) } label: { tile(page) }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button(L("Open in New Tab"), systemImage: "plus.square.on.square") { model.open(page.address, isPrivate: model.isPrivate, always: true) }
                                    if !model.isPrivate { Button(L("Open in Private Tab"), systemImage: "hand.raised") { model.open(page.address, isPrivate: true, always: true) } }
                                    if removable, let host = Frequent.host(page.address) {
                                        Button(L("Remove"), systemImage: "minus.circle", role: .destructive) { Frequent.hidden.insert(host); model.objectWillChange.send() }
                                    }
                                }
                        }
                    }
                }
            }
        }
    }
}
