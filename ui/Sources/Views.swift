import QuickLook
import SwiftUI

struct Icon: View {
    let image: UIImage?
    let name: String
    var size: CGFloat = 24
    var body: some View {
        if let image {
            // Icons made for a dark tab strip are white; the tile keeps them visible.
            Image(uiImage: image).resizable().scaledToFit().frame(width: size, height: size)
                .background(Color(.systemGray4)).clipShape(.rect(cornerRadius: size / 4))
        } else {
            Text(name.first.map { String($0).uppercased() } ?? "•")
                .font(.system(size: size * 0.55, weight: .semibold, design: .rounded))
                .frame(width: size, height: size)
                .background(.tint.opacity(0.18), in: .rect(cornerRadius: size / 4))
        }
    }
}

// MARK: Start page

struct StartPage: View {
    @ObservedObject var model: Model
    let open: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if model.current?.isPrivate == true {
                    Label(L("Private tab: history and cookies are not kept."), systemImage: "hand.raised.fill").foregroundStyle(.secondary)
                }
                section(L("Bookmarks"), Array(model.bookmarks.prefix(12)))
                if model.current?.isPrivate != true { section(L("Recent"), recent) }
            }
            .padding(24)
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemBackground))
    }

    private var recent: [Page] {
        model.history.distinct(12) { URL(string: $0.address)?.host() ?? $0.address }
    }

    @ViewBuilder private func section(_ title: String, _ pages: [Page]) -> some View {
        if !pages.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text(title).font(.title2.bold())
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 14, alignment: .top)], spacing: 18) {
                    ForEach(pages) { page in
                        Button { open(page.address) } label: {
                            VStack(spacing: 7) {
                                Icon(image: Icons.image(for: page.address), name: page.title, size: 56)
                                Text(page.title).font(.caption).lineLimit(1).foregroundStyle(.primary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

// MARK: Suggestions

struct Suggestions: View {
    var pages: [Page]
    var searches: [String] = []
    let open: (String) -> Void
    let search: (String) -> Void
    var height: CGFloat { CGFloat(searches.count * 44 + pages.count * 58) }
    var body: some View {
        List {
            ForEach(searches, id: \.self) { text in
                Button { search(text) } label: {
                    HStack(spacing: 12) { Image(systemName: "magnifyingglass").foregroundStyle(.secondary).frame(width: 30); Text(text).lineLimit(1).foregroundStyle(Color.primary) }.frame(height: 44)
                }
            }
            .listRowBackground(Color.clear).listRowInsets(.init(top: 0, leading: 16, bottom: 0, trailing: 16))
            ForEach(pages) { page in
                Button { open(page.address) } label: { PageRow(page: page).frame(height: 58) }
            }
            .listRowBackground(Color.clear).listRowInsets(.init(top: 0, leading: 16, bottom: 0, trailing: 16))
        }
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 0)
        .scrollContentBackground(.hidden)
        .background(.thickMaterial)
    }
}

struct PageRow: View {
    let page: Page
    var body: some View {
        HStack(spacing: 12) {
            Icon(image: Icons.image(for: page.address), name: page.title, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(page.title).lineLimit(1).foregroundStyle(Color.primary)
                Text(page.address).font(.caption).lineLimit(1).foregroundStyle(Color.secondary)
            }
        }
    }
}

// MARK: Tabs

struct TabStrip: View {
    @ObservedObject var model: Model
    var body: some View {
        HStack(spacing: 4) {
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(model.tabs) { tab in StripItem(model: model, tab: tab, selected: model.current === tab).id(tab.id) }
                    }
                    .padding(.horizontal, 12)
                }
                .onChange(of: model.current?.id) { _, id in withAnimation { reader.scrollTo(id) } }
            }
            Button(L("New Tab"), systemImage: "plus") { model.open("") }
                .labelStyle(.iconOnly).foregroundStyle(Color.primary).frame(width: 44, height: 40)
        }
    }
}

private struct StripItem: View {
    let model: Model
    @ObservedObject var tab: Tab
    // A value, so that SwiftUI sees the change; it does not follow `model` in here.
    let selected: Bool
    var body: some View {
        HStack(spacing: 8) {
            if tab.isPrivate { Image(systemName: "hand.raised.fill").font(.caption2) } else { Icon(image: tab.icon, name: tab.name, size: 18) }
            Text(tab.name).font(.footnote.weight(selected ? .medium : .regular)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            if tab.playing { Image(systemName: "play.fill").font(.caption2) }
            Button(L("Close Tab"), systemImage: "xmark") { model.close(tab) }.labelStyle(.iconOnly).font(.caption2).foregroundStyle(.secondary)
        }
        .foregroundStyle(selected ? Color.primary : Color.secondary)
        .padding(.horizontal, 10)
        .frame(width: 190, height: 34)
        .background(selected ? Color(.secondarySystemFill) : .clear, in: .capsule)
        .contentShape(.capsule)
        .onTapGesture { model.select(tab) }
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

struct TabGrid: View {
    @ObservedObject var model: Model
    @Environment(\.horizontalSizeClass) private var width
    let close: () -> Void
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: width == .regular ? 230 : 158, maximum: 320), spacing: 16)], spacing: 16) {
                    ForEach(model.tabs) { tab in
                        TabCard(model: model, tab: tab, selected: model.current === tab) { model.select(tab); close() }
                    }
                }
                .padding(16)
                .animation(.snappy, value: model.tabs.map(\.id))
            }
            .navigationTitle(L("Tabs"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L("Close All"), role: .destructive) { model.closeAll(); close() }
                }
                ToolbarItem(placement: .topBarTrailing) { Button(L("Done"), action: close) }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button(L("New Private Tab"), systemImage: "hand.raised") { model.open("", isPrivate: true); close() }
                    Spacer()
                    if !model.recentlyClosed.isEmpty {
                        Menu(L("Recently Closed"), systemImage: "clock.arrow.circlepath") {
                            ForEach(model.recentlyClosed.prefix(15)) { page in Button(page.title) { model.reopen(page); close() } }
                        }
                        Spacer()
                    }
                    Button(L("New Tab"), systemImage: "plus") { model.open(""); close() }
                }
            }
        }
    }
}

private struct TabCard: View {
    let model: Model
    @ObservedObject var tab: Tab
    let selected: Bool
    let select: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Icon(image: tab.icon, name: tab.name, size: 20)
                Text(tab.name).font(.footnote.weight(.medium)).lineLimit(1)
                Spacer(minLength: 0)
                Button(L("Close Tab"), systemImage: "xmark") { model.close(tab) }
                    .labelStyle(.iconOnly).font(.footnote).foregroundStyle(.secondary).frame(width: 32, height: 32)
            }
            .padding(.leading, 10)
            .frame(height: 38)
            Color(.secondarySystemBackground)
                .aspectRatio(0.8, contentMode: .fit)
                .overlay(alignment: .top) {
                    if let picture = tab.picture { Image(uiImage: picture).resizable().scaledToFill() }
                }
                .clipped()
        }
        .background(.background.secondary)
        .clipShape(.rect(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator), lineWidth: selected ? 3 : 1) }
        .contentShape(.rect(cornerRadius: 16))
        .onTapGesture(perform: select)
        .accessibilityElement(children: .contain)
    }
}

// MARK: Panels

enum Panel { case bookmarks, history, downloads, extensions, settings }

struct PanelView: View {
    @ObservedObject var model: Model
    let panel: Panel
    let open: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var files: [URL] = []
    @State private var shownFile: URL?
    @State private var confirming = false
    @State private var importing = false

    var body: some View {
        NavigationStack {
            content
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(L("Done")) { dismiss() } } }
                .navigationBarTitleDisplayMode(.inline)
        }
    }

    @ViewBuilder private var content: some View {
        switch panel {
        case .bookmarks:
            List {
                ForEach(model.bookmarks) { row($0) }.onDelete(perform: model.removeBookmarks).onMove(perform: model.moveBookmarks)
            }
            .overlay { if model.bookmarks.isEmpty { ContentUnavailableView(L("No bookmarks yet"), systemImage: "bookmark") } }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .topBarLeading) {
                    Menu(L("More"), systemImage: "ellipsis") {
                        Button(L("Import from a File"), systemImage: "square.and.arrow.down") { importing = true }
                        if !model.bookmarks.isEmpty, let file = BookmarkFile.write(model.bookmarks) { ShareLink(item: file) { Label(L("Export"), systemImage: "square.and.arrow.up") } }
                    }
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.html]) { result in
                guard let file = try? result.get() else { return }
                let allowed = file.startAccessingSecurityScopedResource()
                defer { if allowed { file.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: file) else { return }
                model.changeBookmarks { pages in
                    let known = Set(pages.map(\.address))
                    pages += BookmarkFile.read(String(decoding: data, as: UTF8.self)).filter { !known.contains($0.address) }.distinct(.max) { $0.address }
                }
            }
            .navigationTitle(L("Bookmarks"))
        case .history:
            List(found) { page in
                row(page).swipeActions { Button(L("Delete"), role: .destructive) { model.removeHistory(page) } }
            }
            .searchable(text: $search)
            .overlay { if found.isEmpty { ContentUnavailableView(L("Nothing here"), systemImage: "clock") } }
            .navigationTitle(L("History"))
        case .downloads:
            List {
                ForEach(model.transfers) { transfer in TransferRow(transfer: transfer) { model.act($0, on: transfer) } }
                ForEach(files, id: \.self) { file in
                    Button { shownFile = file } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "doc").font(.title3).foregroundStyle(.tint)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(file.lastPathComponent).lineLimit(1).truncationMode(.middle)
                                Text(details(of: file)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            ShareLink(item: file).labelStyle(.iconOnly).buttonStyle(.borderless)
                        }
                    }
                    .foregroundStyle(.primary)
                }
                .onDelete { offsets in
                    for index in offsets { try? FileManager.default.removeItem(at: files[index]) }
                    readFiles()
                }
            }
            .overlay { if files.isEmpty, model.transfers.isEmpty { ContentUnavailableView(L("No downloads"), systemImage: "arrow.down.circle") } }
            .onAppear(perform: readFiles)
            .onChange(of: model.transfers.map(\.id)) { readFiles() }
            .quickLookPreview($shownFile, in: files)
            .navigationTitle(L("Downloads"))
        case .extensions: ExtensionList(extensions: model.extensions)
        case .settings:
            Form {
                Section {
                    Button { dismiss(); model.open("https://buymeacoffee.com/barismd", always: true) } label: {
                        Label { VStack(alignment: .leading, spacing: 2) { Text(L("Support Solen")).foregroundStyle(Color.primary); Text(L("Free, without ads or tracking. Your support keeps it going.")).font(.caption).foregroundStyle(.secondary) } } icon: { Image(systemName: "heart.fill").foregroundStyle(.pink) }
                    }
                }
                Picker(L("Search Engine"), selection: Binding(get: { model.searchEngine }, set: { model.searchEngine = $0; model.objectWillChange.send() })) {
                    ForEach(SearchEngine.allCases) { Text($0.rawValue).tag($0) }
                }
                Toggle(isOn: Binding(get: { model.asksSearchEngine }, set: { model.asksSearchEngine = $0; model.objectWillChange.send() })) {
                    VStack(alignment: .leading, spacing: 2) { Text(L("Search Suggestions")); Text(L("What you type goes to the search engine, except in private tabs.")).font(.caption).foregroundStyle(.secondary) }
                }
                NavigationLink { PasswordList() } label: { Label(L("Passwords"), systemImage: "key") }
                Section {
                    Button(L("Clear History and Website Data"), role: .destructive) { confirming = true }
                        .confirmationDialog(L("This removes history, cookies and stored data, and signs you out of websites."), isPresented: $confirming, titleVisibility: .visible) {
                            if model.canClearSite {
                                Button(L("Last Hour"), role: .destructive) { model.clear(since: Date(timeIntervalSinceNow: -3600)) { dismiss() } }
                                Button(L("Last 24 Hours"), role: .destructive) { model.clear(since: Date(timeIntervalSinceNow: -86400)) { dismiss() } }
                            }
                            Button(L(model.canClearSite ? "Everything" : "Clear"), role: .destructive) { model.clearEverything { dismiss() } }
                        }
                }
                FastModeSettings()
                Section {
                    LabeledContent("Chromium", value: model.engine.engineVersion)
                    LabeledContent(L("Memory Available"), value: Int64(os_proc_available_memory()).formatted(.byteCount(style: .memory)))
                    if let more = ProcessInfo.processInfo.environment["SOLEN_INCREASED_MEMORY"] { LabeledContent(L("Increased Memory Limit"), value: more == "1" ? L("On") : L("Off")) }
                } footer: {
                    if ProcessInfo.processInfo.environment["SOLEN_INCREASED_MEMORY"] == "0" { Text(L("Sign the app with the “Increased Memory Limit” permission to open heavier pages. Inside LiveContainer, LiveContainer needs it.")) }
                }
            }
            .navigationTitle(L("Settings"))
        }
    }

    private var found: [Page] {
        let all = search.isEmpty ? model.history : model.history.filter { $0.title.localizedCaseInsensitiveContains(search) || $0.address.localizedCaseInsensitiveContains(search) }
        return Array(all.prefix(500))
    }

    private func row(_ page: Page) -> some View {
        Button { open(page.address) } label: { PageRow(page: page) }
    }

    private func readFiles() {
        files = ((try? FileManager.default.contentsOfDirectory(at: DownloadFolder.url, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey])) ?? [])
            .filter { $0.pathExtension != "crdownload" }.sorted { date(of: $0) > date(of: $1) }
    }

    private func date(of file: URL) -> Date { (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }

    private func details(of file: URL) -> String {
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        return size.formatted(.byteCount(style: .file)) + " · " + date(of: file).formatted(date: .abbreviated, time: .shortened)
    }
}
