import QuickLook
import SwiftUI

struct Icon: View {
    let image: UIImage?
    let name: String
    var size: CGFloat = 24
    var body: some View {
        if let image {
            // Some icons are white, others black, both without a background; the tile keeps them visible.
            Image(uiImage: image).resizable().scaledToFit().frame(width: size, height: size)
                .background(Icons.isDark(image) ? Color.white : Color(.systemGray4)).clipShape(.rect(cornerRadius: size / 4))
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
                section(L("Bookmarks"), Array(model.bookmarks.inside(nil).prefix(16)))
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

    private func tile(_ page: Page) -> some View {
        VStack(spacing: 7) {
            if page.isFolder {
                Image(systemName: "folder.fill").font(.title2).foregroundStyle(.tint).frame(width: 56, height: 56).background(.tint.opacity(0.18), in: .rect(cornerRadius: 14))
            } else { Icon(image: Icons.image(for: page.address), name: page.title, size: 56) }
            Text(page.title).font(.caption).lineLimit(1).foregroundStyle(Color.primary)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func section(_ title: String, _ pages: [Page]) -> some View {
        if !pages.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text(title).font(.title2.bold())
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 14, alignment: .top)], spacing: 18) {
                    ForEach(pages) { page in
                        Group {
                            if page.isFolder { Menu { BookmarkMenu(model: model, folder: page.id, open: open) } label: { tile(page) } } else { Button { open(page.address) } label: { tile(page) } }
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

// MARK: Panels

enum Panel { case bookmarks, reading, history, downloads, extensions, settings }

struct PanelView: View {
    @ObservedObject var model: Model
    let panel: Panel
    let open: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var files: [URL] = []
    @State private var shownFile: URL?
    @State private var confirming = false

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
            BookmarkList(model: model, open: open)
        case .reading:
            ReadingList(model: model, open: open)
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
                    Button { if file.pathExtension == "mhtml" { open(file.absoluteString) } else { shownFile = file } } label: {
                        HStack(spacing: 12) {
                            Image(systemName: file.pathExtension == "mhtml" ? "doc.richtext" : "doc").font(.title3).foregroundStyle(.tint)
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
                NavigationLink { DetailsEditor() } label: { Label(L("My Details"), systemImage: "person.text.rectangle") }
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
