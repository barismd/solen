import QuickLook
import SwiftUI
import UniformTypeIdentifiers

// MARK: Suggestions

struct Suggestions: View {
    var found = Found()
    private var pages: [Page] { found.pages }
    var searches: [String] = []
    let open: (String) -> Void
    let show: (UUID) -> Void
    let search: (String) -> Void
    /// Those of an extension that the user may delete.
    var deletable: Set<UUID> = []
    let delete: (Page) -> Void
    /// Before anything is typed, on an iPhone, where the list covers the page.
    var start: StartPage?
    /// They grow with the size of the text.
    private static func row(_ height: CGFloat) -> CGFloat { max(height, UIFontMetrics(forTextStyle: .body).scaledValue(for: height)) }
    var height: CGFloat { CGFloat(searches.count) * Self.row(44) + CGFloat(pages.count) * Self.row(58) }
    var body: some View { if let start, pages.isEmpty, searches.isEmpty { start } else { list } }

    private var list: some View {
        List {
            rows(found.leads ? Array(pages.prefix(1)) : [])
            ForEach(searches, id: \.self) { text in
                Button { search(text) } label: {
                    HStack(spacing: 12) { Image(systemName: "magnifyingglass").foregroundStyle(.secondary).frame(width: 30); Text(text).lineLimit(1).foregroundStyle(Color.primary) }.frame(height: Self.row(44))
                }
            }
            .listRowBackground(Color.clear).listRowInsets(.init(top: 0, leading: 16, bottom: 0, trailing: 16))
            rows(found.leads ? Array(pages.dropFirst()) : pages)
        }
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 0)
        .scrollContentBackground(.hidden)
        .background(.thickMaterial)
    }

    private func rows(_ pages: [Page]) -> some View {
        ForEach(pages) { page in
            let isOpen = found.tabs.contains(page.id)
            Button { if isOpen { show(page.id) } else { open(page.address) } } label: { PageRow(page: page, note: isOpen ? L("Switch to Tab") : nil).frame(height: Self.row(58)) }
                .swipeActions { if deletable.contains(page.id) { Button(L("Delete"), role: .destructive) { delete(page) } } }
        }
        .listRowBackground(Color.clear).listRowInsets(.init(top: 0, leading: 16, bottom: 0, trailing: 16))
    }
}

struct PageRow: View {
    let page: Page
    /// In place of the address.
    var note: String?
    var body: some View {
        HStack(spacing: 12) {
            Icon(image: Icons.image(for: page.address), name: page.title, size: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(page.title).lineLimit(1).foregroundStyle(Color.primary)
                if let note { HStack(spacing: 4) { Image(systemName: "square.on.square").imageScale(.small); Text(note) }.font(.caption).lineLimit(1).foregroundStyle(.tint) } else {
                    Text(page.address.removingPercentEncoding ?? page.address).font(.caption).lineLimit(1).foregroundStyle(Color.secondary)
                }
            }
        }
    }
}

// MARK: Panels

enum Panel: String {
    case bookmarks, reading, history, downloads, apps, notifications, extensions, settings

    /// The one that takes the place of a page of Chrome, such as chrome://extensions/?id=….
    init?(chrome address: String) {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespaces)), url.scheme?.lowercased() == "chrome", let host = url.host()?.lowercased() else { return nil }
        self.init(rawValue: host)
    }
}

/// The pages of one day, each once, with the time of the last visit.
private struct Day: Identifiable {
    struct Visit: Identifiable {
        let page: Page
        var all: Set<UUID>
        var id: UUID { page.id }
    }
    let id: Date
    var visits: [Visit] = []

    var name: String {
        let words = DateFormatter()
        (words.dateStyle, words.timeStyle, words.doesRelativeDateFormatting) = (.full, .none, true)
        let text = words.string(from: id)
        return text.prefix(1).localizedUppercase + text.dropFirst()
    }

    /// `pages`: the newest first.
    static func sorted(_ pages: [Page]) -> [Day] {
        var days: [Day] = [], places: [String: Int] = [:], range = Date.distantFuture ..< Date.distantFuture
        for page in pages {
            if !range.contains(page.date) {
                let start = Calendar.current.startOfDay(for: page.date)
                range = start ..< (Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400))
                days.append(Day(id: start))
                places = [:]
            }
            if let place = places[page.address] { days[days.count - 1].visits[place].all.insert(page.id) } else {
                places[page.address] = days[days.count - 1].visits.count
                days[days.count - 1].visits.append(Visit(page: page, all: [page.id]))
            }
        }
        return days
    }
}

struct PanelView: View {
    @ObservedObject var model: Model
    let panel: Panel
    let open: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var files: [URL] = []
    @State private var shownFile: URL?
    @State private var clearing = false
    /// Kept, because a year has many visits.
    @State private var days: [Day] = []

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
            List {
                ForEach(days) { day in
                    Section(day.name) {
                        ForEach(day.visits) { visit in
                            Button { open(visit.page.address) } label: {
                                HStack { PageRow(page: visit.page); Spacer(minLength: 8); Text(visit.page.date, format: .dateTime.hour().minute()).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                            }
                            .swipeActions { Button(L("Delete"), role: .destructive) { model.removeHistory { visit.all.contains($0.id) } } }
                        }
                    }
                }
            }
            .searchable(text: $search)
            .overlay { if days.isEmpty { Nothing(L("Nothing here"), "clock") } }
            .onAppear { days = Day.sorted(found) }
            .whenChanged(search) { days = Day.sorted(found(for: $0)) }
            .onReceive(model.$history.dropFirst()) { _ in DispatchQueue.main.async { days = Day.sorted(found) } }
            .toolbar { ToolbarItem(placement: .topBarLeading) { Button(L("Clear…")) { clearing = true } } }
            .sheet(isPresented: $clearing) { NavigationStack { ClearData(model: model, alone: true) } }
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
            .overlay { if files.isEmpty, model.transfers.isEmpty { Nothing(L("No downloads"), "arrow.down.circle") } }
            .onAppear(perform: readFiles)
            .whenChanged(model.transfers.map(\.id)) { _ in readFiles() }
            .quickLookPreview($shownFile, in: files)
            .navigationTitle(L("Downloads"))
        case .apps: AppList(model: model) { dismiss() }
        case .notifications: NoticeList(model: model)
        case .extensions: ExtensionList(extensions: model.extensions)
        case .settings:
            Form {
                Section {
                    supportLink("Buy Me a Coffee", "cup.and.saucer.fill", .orange, "https://buymeacoffee.com/barismd")
                    supportLink("GitHub Sponsors", "heart.fill", .pink, "https://github.com/sponsors/barismd")
                } header: { Text(L("Support Solen")) } footer: { Text(L("Free, without ads or tracking. Your support keeps it going.")) }
                NavigationLink { SearchEngineList(model: model) } label: { LabeledContent { Text(model.searchEngine.name) } label: { Label(L("Search Engine"), systemImage: "magnifyingglass") } }
                Toggle(isOn: Binding(get: { model.asksSearchEngine }, set: { model.asksSearchEngine = $0; model.objectWillChange.send() })) {
                    Label { VStack(alignment: .leading, spacing: 2) { Text(L("Search Suggestions")); Text(L("What you type goes to the search engine, except in private tabs.")).font(.caption).foregroundStyle(.secondary) } } icon: { Image(systemName: "text.magnifyingglass") }
                }
                NavigationLink { PasswordList() } label: { Label(L("Passwords"), systemImage: "key") }
                NavigationLink { DetailsEditor() } label: { Label(L("My Details"), systemImage: "person.text.rectangle") }
                Section { NavigationLink { ClearData(model: model) } label: { Label(L("Clear Data"), systemImage: "trash") } }
                FastModeSettings()
                Section {
                    LabeledContent("Solen", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                    LabeledContent("Chromium", value: model.engine.engineVersion)
                    NavigationLink(L("Licenses")) { Licences { dismiss(); model.open($0, always: true) } }
                    LabeledContent(L("Memory Available"), value: Int64(os_proc_available_memory()).formatted(.byteCount(style: .memory)))
                    if let more = ProcessInfo.processInfo.environment["SOLEN_INCREASED_MEMORY"] { LabeledContent(L("Increased Memory Limit"), value: more == "1" ? L("On") : L("Off")) }
                } footer: {
                    if ProcessInfo.processInfo.environment["SOLEN_INCREASED_MEMORY"] == "0" { Text(L("Sign the app with the “Increased Memory Limit” permission to open heavier pages. Inside LiveContainer, LiveContainer needs it.")) }
                }
            }
            .navigationTitle(L("Settings"))
        }
    }

    /// Opens in the default browser: that is where people have their ways to pay.
    private func supportLink(_ name: String, _ picture: String, _ colour: Color, _ address: String) -> some View {
        Button { if let url = URL(string: address) { UIApplication.shared.open(url) } } label: {
            HStack {
                Label { Text(name).foregroundStyle(Color.primary) } icon: { Image(systemName: picture).foregroundStyle(colour) }
                Spacer()
                Image(systemName: "arrow.up.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
        }
        .accessibilityHint(L("Opens in your default browser"))
    }

    private var found: [Page] { found(for: search) }
    private func found(for search: String) -> [Page] {
        search.isEmpty ? model.history : model.history.filter { $0.title.localizedCaseInsensitiveContains(search) || $0.address.localizedCaseInsensitiveContains(search) }
    }

    private func readFiles() {
        // Extensions may put files into folders of their own.
        let all = FileManager.default.enumerator(at: DownloadFolder.url, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey, .isDirectoryKey], options: .skipsHiddenFiles)?.compactMap { $0 as? URL } ?? []
        files = all.filter { $0.pathExtension != "crdownload" && (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory != true }.sorted { date(of: $0) > date(of: $1) }
    }

    private func date(of file: URL) -> Date { (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }

    private func details(of file: URL) -> String {
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        return size.formatted(.byteCount(style: .file)) + " · " + date(of: file).formatted(date: .abbreviated, time: .shortened)
    }
}

extension View {
    /// Lets the user choose a file. It can be read until `take` returns.
    func choosesFile(_ shown: Binding<Bool>, _ types: [UTType], _ take: @escaping (URL) -> Void) -> some View { modifier(ChoosesFile(shown: shown, types: types, take: take)) }
}

/// Not `fileImporter`: that opens a file where it is, and for this iOS compares the name of the app with the one in its signature. An app
/// that was signed with the certificate of someone else has two names, and then a tap on a file does nothing. A copy needs no permission.
/// Nor in a `sheet`: the picker closes itself, and SwiftUI then does not notice that the sheet is gone.
private struct ChoosesFile: ViewModifier {
    @Binding var shown: Bool
    let types: [UTType], take: (URL) -> Void
    func body(content: Content) -> some View { content.background(FilePicker(shown: $shown, types: types, take: take).frame(width: 0, height: 0).accessibilityHidden(true)) }
}

private struct FilePicker: UIViewControllerRepresentable {
    @Binding var shown: Bool
    let types: [UTType], take: (URL) -> Void

    func makeCoordinator() -> Answer { Answer(self) }
    func makeUIViewController(context: Context) -> UIViewController { UIViewController() }
    func updateUIViewController(_ place: UIViewController, context: Context) {
        context.coordinator.parent = self
        if shown { DispatchQueue.main.async { context.coordinator.open(from: place) } }
    }

    final class Answer: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
        var parent: FilePicker
        private var isOpen = false
        init(_ parent: FilePicker) { self.parent = parent }

        func open(from place: UIViewController) {
            guard parent.shown, !isOpen, place.view.window != nil else { return }
            isOpen = true
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: parent.types, asCopy: parent.types != [.folder])
            picker.delegate = self
            picker.presentationController?.delegate = self
            place.present(picker, animated: true)
        }

        private func close(_ file: URL? = nil) {
            guard isOpen else { return }
            isOpen = false
            parent.shown = false
            if let file { read(file) }
        }

        private func read(_ file: URL) {
            // LiveContainer opens where the file is, whatever was asked for, and lets folders be chosen everywhere. Only what iOS copied for Solen goes.
            let isCopy = !file.hasDirectoryPath && file.resolvingSymlinksInPath().path.hasPrefix(URL.temporaryDirectory.resolvingSymlinksInPath().path), open = file.startAccessingSecurityScopedResource()
            defer { if open { file.stopAccessingSecurityScopedResource() }; if isCopy { try? FileManager.default.removeItem(at: file) } }
            parent.take(file)
        }

        // What follows may open something itself, so it waits until the picker is gone.
        func documentPicker(_ picker: UIDocumentPickerViewController, didPickDocumentsAt files: [URL]) {
            if picker.transitionCoordinator?.animate(alongsideTransition: nil, completion: { _ in self.close(files.first) }) == true { return }
            if picker.presentingViewController == nil { close(files.first) } else { picker.dismiss(animated: true) { self.close(files.first) } }
        }
        func documentPickerWasCancelled(_ picker: UIDocumentPickerViewController) { close() }
        func presentationControllerDidDismiss(_ presentation: UIPresentationController) { close() }
    }
}
