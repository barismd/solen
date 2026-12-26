import SwiftUI

/// Bookmarks and their folders are one list; an entry names the folder it is in, and its place among the others there is its place in the list.
extension [Page] {
    func inside(_ folder: UUID?) -> [Page] { filter { $0.folder == folder } }
    /// Among those in the same folder.
    func place(of page: Page) -> Int { inside(page.folder).firstIndex { $0.id == page.id } ?? 0 }

    /// With everything in it.
    func whole(_ id: UUID) -> Set<UUID> {
        var found: Set<UUID> = [id], count = 0
        while count != found.count {
            count = found.count
            for page in self where page.folder.map(found.contains) == true { found.insert(page.id) }
        }
        return found
    }

    /// Adds the entry or moves it there; without a place to the end.
    mutating func put(_ page: Page, at index: Int? = nil) {
        removeAll { $0.id == page.id }
        let others = inside(page.folder)
        if let index, others.indices.contains(index), let place = firstIndex(where: { $0.id == others[index].id }) { insert(page, at: place) } else { append(page) }
    }

    mutating func drop(_ ids: [UUID]) {
        let gone = ids.reduce(into: Set<UUID>()) { $0.formUnion(whole($1)) }
        removeAll { gone.contains($0.id) }
    }

    /// Folders that are already here take what the new ones hold; known addresses are left out.
    mutating func merge(_ pages: [Page]) {
        var known = Set(map(\.address)), names: [UUID: UUID] = [:]
        for var page in pages {
            page.folder = page.folder.flatMap { names[$0] ?? $0 }
            if page.isFolder {
                if let old = first(where: { $0.isFolder && $0.folder == page.folder && $0.title == page.title }) { names[page.id] = old.id } else { append(page) }
            } else if known.insert(page.address).inserted { append(page) }
        }
    }
}

/// The file that all browsers export and import.
enum BookmarkFile {
    static func read(_ text: String) -> [Page] {
        // nil stands for the bookmarks bar of another browser: its content belongs to the top.
        var pages: [Page] = [], open: [UUID?] = []
        for found in text.matches(of: #/(?is)<h3([^>]*)>(.*?)</h3>|<a\s[^>]*?href="([^"]+)"[^>]*>(.*?)</a>|</dl>/#) {
            if let name = found.2 {
                if found.1?.contains("PERSONAL_TOOLBAR_FOLDER") == true { open.append(nil); continue }
                let folder = Page(title: plain(name), address: "", folder: open.last ?? nil)
                pages.append(folder)
                open.append(folder.id)
            } else if let link = found.3 {
                let address = plain(link), title = plain(found.4 ?? "")
                if address.hasPrefix("http") { pages.append(Page(title: title.isEmpty ? address : title, address: address, folder: open.last ?? nil)) }
            } else { _ = open.popLast() }
        }
        return pages
    }

    static func write(_ pages: [Page]) -> URL? {
        func rows(_ folder: UUID?, _ space: String) -> String {
            pages.inside(folder).map { page in
                let date = "ADD_DATE=\"\(Int(page.date.timeIntervalSince1970))\"", name = safe(page.title)
                return space + (page.isFolder ? "<DT><H3 \(date)>\(name)</H3>\n\(space)<DL><p>\n\(rows(page.id, space + "    "))\(space)</DL><p>\n" : "<DT><A HREF=\"\(safe(page.address))\" \(date)>\(name)</A>\n")
            }.joined()
        }
        let text = "<!DOCTYPE NETSCAPE-Bookmark-file-1>\n<META HTTP-EQUIV=\"Content-Type\" CONTENT=\"text/html; charset=UTF-8\">\n<TITLE>Bookmarks</TITLE>\n<H1>Bookmarks</H1>\n<DL><p>\n\(rows(nil, "    "))</DL><p>\n"
        let url = URL.temporaryDirectory.appending(path: "Solen Bookmarks.html")
        return (try? text.write(to: url, atomically: true, encoding: .utf8)).map { url }
    }

    private static let signs = [("&", "&amp;"), ("<", "&lt;"), (">", "&gt;"), ("\"", "&quot;"), ("'", "&#39;")]
    private static func safe(_ text: String) -> String { signs.reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1) } }
    private static func plain(_ text: Substring) -> String { signs.reversed().reduce(String(text.replacing(#/<[^>]*>/#, with: ""))) { $0.replacingOccurrences(of: $1.1, with: $1.0) } }
}

// MARK: Screens

struct BookmarkList: View {
    @ObservedObject var model: Model
    var folder: Page?
    let open: (String) -> Void
    @State private var importing = false
    @State private var edited: Page?

    var body: some View {
        let pages = model.bookmarks.inside(folder?.id)
        List {
            ForEach(pages) { page in
                Group {
                    if page.isFolder {
                        NavigationLink { BookmarkList(model: model, folder: page, open: open) } label: { Label(page.title, systemImage: "folder").badge(model.bookmarks.inside(page.id).count) }
                    } else {
                        Button { open(page.address) } label: { PageRow(page: page) }
                    }
                }
                .contextMenu {
                    Button(L("Edit"), systemImage: "pencil") { edited = page }
                    Button(L("Delete"), systemImage: "trash", role: .destructive) { model.changeBookmarks { $0.drop([page.id]) } }
                }
            }
            .onDelete { places in model.changeBookmarks { $0.drop(places.map { pages[$0].id }) } }
            .onMove { from, to in
                var sorted = pages
                sorted.move(fromOffsets: from, toOffset: to)
                model.changeBookmarks { all in for page in sorted { all.put(page) } }
            }
        }
        .overlay { if pages.isEmpty { ContentUnavailableView(L("No bookmarks yet"), systemImage: "bookmark") } }
        .toolbar {
            // Inside a folder the left side belongs to the way back.
            ToolbarItem(placement: folder == nil ? .topBarLeading : .topBarTrailing) {
                Menu(L("More"), systemImage: "ellipsis") {
                    Button(L("New Folder"), systemImage: "folder.badge.plus") { edited = Page(title: "", address: "", folder: folder?.id) }
                    if folder == nil {
                        Button(L("Import from a File"), systemImage: "square.and.arrow.down") { importing = true }
                        if !pages.isEmpty, let file = BookmarkFile.write(model.bookmarks) { ShareLink(item: file) { Label(L("Export"), systemImage: "square.and.arrow.up") } }
                    }
                }
            }
            ToolbarItem(placement: folder == nil ? .topBarLeading : .topBarTrailing) { EditButton() }
        }
        .sheet(item: $edited) { BookmarkEditor(model: model, page: $0) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.html]) { result in
            guard let file = try? result.get() else { return }
            let allowed = file.startAccessingSecurityScopedResource()
            defer { if allowed { file.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: file) else { return }
            model.changeBookmarks { $0.merge(BookmarkFile.read(String(decoding: data, as: UTF8.self))) }
        }
        .navigationTitle(folder?.title ?? L("Bookmarks"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Name, address and folder of a bookmark, or of a new folder.
struct BookmarkEditor: View {
    let model: Model
    // Not read from the page: its address may be empty while it is typed.
    private let isFolder: Bool
    @State private var page: Page
    @Environment(\.dismiss) private var dismiss

    init(model: Model, page: Page) {
        self.model = model
        isFolder = page.isFolder
        _page = State(initialValue: page)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField(L("Name"), text: $page.title)
                if !isFolder { TextField(L("Address"), text: $page.address).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled() }
                Picker(L("Folder"), selection: $page.folder) {
                    Text(L("Bookmarks")).tag(UUID?.none)
                    ForEach(folders, id: \.0.id) { folder, depth in Text(String(repeating: "   ", count: depth) + folder.title).tag(UUID?.some(folder.id)) }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button(L("Cancel")) { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) { Button(L("Save"), action: save).disabled(page.title.isEmpty) }
            }
            .navigationTitle(L(isFolder ? "Folder" : "Bookmark"))
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }

    /// A folder cannot go into itself.
    private var folders: [(Page, Int)] {
        let own = model.bookmarks.whole(page.id)
        func below(_ folder: UUID?, _ depth: Int) -> [(Page, Int)] {
            model.bookmarks.inside(folder).filter { $0.isFolder && !own.contains($0.id) }.flatMap { [($0, depth)] + below($0.id, depth + 1) }
        }
        return below(nil, 1)
    }

    private func save() {
        let old = model.bookmarks.first { $0.id == page.id }
        // An emptied address would turn the bookmark into a folder.
        if let old, !isFolder { page.address = page.address.isEmpty || page.address == old.address ? old.address : model.address(for: page.address) }
        model.changeBookmarks { all in
            if let old, old.folder == page.folder, let index = all.firstIndex(where: { $0.id == page.id }) { all[index] = page } else { all.put(page) }
        }
        dismiss()
    }
}

/// The content of a folder as a menu, for the start page.
struct BookmarkMenu: View {
    let model: Model
    let folder: UUID
    let open: (String) -> Void
    var body: some View {
        ForEach(model.bookmarks.inside(folder)) { page in
            if page.isFolder { Menu(page.title) { AnyView(BookmarkMenu(model: model, folder: page.id, open: open)) } } else { Button(page.title) { open(page.address) } }
        }
    }
}

struct ReadingList: View {
    @ObservedObject var model: Model
    let open: (String) -> Void

    var body: some View {
        let new = model.reading.filter { $0.read != true }, old = model.reading.filter { $0.read == true }
        List {
            section(L("Unread"), new)
            section(L("Read"), old)
        }
        .overlay { if model.reading.isEmpty { ContentUnavailableView(L("Nothing to read yet"), systemImage: "eyeglasses", description: Text(L("Choose “Add to Reading List” in the menu of a page."))) } }
        .navigationTitle(L("Reading List"))
    }

    @ViewBuilder private func section(_ title: String, _ pages: [Page]) -> some View {
        if !pages.isEmpty {
            Section(title) {
                ForEach(pages) { page in
                    Button { model.changeReading(page) { $0.read = true }; open(page.address) } label: { PageRow(page: page) }
                        .swipeActions(edge: .leading) {
                            Button(L(page.read == true ? "Mark as Unread" : "Mark as Read"), systemImage: page.read == true ? "eyeglasses" : "checkmark") { model.changeReading(page) { $0.read = page.read != true } }.tint(.accentColor)
                        }
                        .swipeActions { Button(L("Delete"), role: .destructive) { model.removeReading(page) } }
                }
            }
        }
    }
}
