import SwiftUI

/// What can be removed, as in Chrome: chosen one by one and for a stretch of time.
enum Stored: String, CaseIterable, Identifiable {
    case history, sites, cache, tabs, downloads, permissions, passwords, details
    var id: String { rawValue }

    /// Solen does not know when these were stored, so they go completely or not at all.
    var hasNoDate: Bool { [.permissions, .passwords, .details].contains(self) }

    var title: String {
        switch self {
        case .history: L("Browsing History")
        case .sites: L("Cookies and Website Data")
        case .cache: L("Cached Images and Files")
        case .tabs: L("Open Tabs")
        case .downloads: L("Downloaded Files")
        case .permissions: L("Website Settings")
        case .passwords: L("Passwords")
        case .details: L("My Details")
        }
    }

    var symbol: String {
        switch self {
        case .history: "clock"
        case .sites: "globe"
        case .cache: "photo.on.rectangle"
        case .tabs: "square.on.square"
        case .downloads: "arrow.down.circle"
        case .permissions: "slider.horizontal.3"
        case .passwords: "key"
        case .details: "person.text.rectangle"
        }
    }
}

extension Model {
    private func downloads(since date: Date) -> [URL] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isDirectoryKey]
        let all = FileManager.default.enumerator(at: DownloadFolder.url, includingPropertiesForKeys: keys, options: .skipsHiddenFiles)?.compactMap { $0 as? URL } ?? []
        return all.filter { file in
            guard let values = try? file.resourceValues(forKeys: Set(keys)), values.isDirectory != true, file.pathExtension != "crdownload" else { return false }
            return values.contentModificationDate ?? .distantPast >= date
        }
    }

    private func normalTabs(since date: Date) -> [Tab] { tabs.filter { !$0.isPrivate && !$0.address.isEmpty && $0.lastAccessed >= date.timeIntervalSince1970 * 1000 } }

    /// A line that says how much there is.
    func amount(of kind: Stored, since date: Date) -> String {
        func count(_ number: Int, _ one: String, _ many: String) -> String { number == 0 ? L("None") : String(format: L(number == 1 ? one : many), number) }
        return switch kind {
        case .history: count(history.filter { $0.date >= date }.count, "%d page", "%d pages")
        case .sites: L("Signs you out of most websites")
        case .cache: L("Some websites open more slowly the next time")
        case .tabs: count(normalTabs(since: date).count, "%d tab", "%d tabs")
        case .downloads: count(downloads(since: date).count, "%d file", "%d files")
        case .permissions: L("Permissions and zoom of websites")
        case .passwords: count(Passwords.all().count, "%d password", "%d passwords")
        case .details: Details.saved == Details() ? L("None") : L("Name, address and more")
        }
    }

    /// `date`: only what is newer; nil removes everything of these kinds.
    @MainActor func clear(_ kinds: Set<Stored>, since date: Date?) async {
        let from = date ?? .distantPast
        if kinds.contains(.history) {
            removeHistory { $0.date >= from }
            forgetPasts(since: from)
            removeNotices { $0.date >= from }
            forgetClosed { $0.date >= from }
            if date == nil { Icons.clear() }
        }
        if kinds.contains(.downloads) { downloads(since: from).forEach { try? FileManager.default.removeItem(at: $0) } }
        if date == nil {
            if kinds.contains(.permissions) { permissions = [:]; Tab.forgetZooms() }
            if kinds.contains(.passwords) { Passwords.remove(Passwords.all()) }
            if kinds.contains(.details) { Details.saved = Details() }
        }
        if kinds.contains(.tabs) {
            let before = Set(recentlyClosed.map(\.id))
            normalTabs(since: from).forEach(close)
            forgetClosed { date == nil || !before.contains($0.id) }
        }
        let sites = kinds.contains(.sites), cache = kinds.contains(.cache)
        guard sites || cache else { return }
        // Compiled code of websites, which the engine keeps between two starts (app/launcher.c).
        if cache, let home = ProcessInfo.processInfo.environment["HOME"] { try? FileManager.default.removeItem(atPath: home + "/Library/Caches/solen-code-archive") }
        await withCheckedContinuation { done in
            if sites, cache, date == nil { engine.clearBrowsingData { done.resume() } } else if let remove = engine.removeSiteData {
                remove((sites ? ["cacheStorage", "cookies", "fileSystems", "indexedDB", "localStorage", "serviceWorkers"] : []) + (cache ? ["cache"] : []), date, [], false) { done.resume() }
            } else if let clear = engine.clearBrowsingData(since:host:completion:) { clear(date, nil) { done.resume() } } else { done.resume() }
        }
    }
}

struct ClearData: View {
    @ObservedObject var model: Model
    /// Whether it stands alone in a sheet.
    var alone = false
    @Environment(\.dismiss) private var dismiss
    @AppStorage("clearRange") private var range = 3600.0
    @AppStorage("clearKinds") private var saved = "history sites cache"
    @State private var confirming = false
    @State private var working = false
    @State private var done = false

    private static let ranges: [(Double, String)] = [(3600, "Last Hour"), (86400, "Last 24 Hours"), (604_800, "Last 7 Days"), (2_419_200, "Last 4 Weeks"), (0, "All Time")]
    private var start: Date? { range == 0 ? nil : Date(timeIntervalSinceNow: -range) }
    private var chosen: Set<Stored> { Set(saved.split(separator: " ").compactMap { Stored(rawValue: String($0)) }) }
    /// Those that this stretch of time allows.
    private var kinds: Set<Stored> { chosen.filter { range == 0 || !$0.hasNoDate } }

    private func clear() {
        working = true
        Task {
            await model.clear(kinds, since: start)
            (working, done) = (false, true)
            try? await Task.sleep(for: .seconds(0.7))
            dismiss()
        }
    }

    var body: some View {
        Form {
            Section {
                Picker(L("Time Range"), selection: $range) { ForEach(Self.ranges, id: \.0) { Text(L($0.1)).tag($0.0) } }
            }
            Section {
                ForEach(Stored.allCases) { kind in
                    let off = range != 0 && kind.hasNoDate
                    Toggle(isOn: Binding(get: { !off && chosen.contains(kind) }, set: { on in
                        saved = (on ? chosen.union([kind]) : chosen.subtracting([kind])).map(\.rawValue).sorted().joined(separator: " ")
                    })) {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(kind.title)
                                Text(off ? L("Only with “All Time”") : model.amount(of: kind, since: start ?? .distantPast)).font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: { Image(systemName: kind.symbol) }
                    }
                    .disabled(off)
                }
            }
            Section {
                // Only what nobody can get back needs a second question: the list above says all the rest.
                Button(role: .destructive) { if kinds.isDisjoint(with: [.passwords, .details, .downloads, .tabs]) { clear() } else { confirming = true } } label: {
                    HStack { Text(L("Clear Data")); Spacer(); if working { ProgressView() } else if done { Image(systemName: "checkmark") } }
                }
                .disabled(kinds.isEmpty || working)
                .confirmationDialog(L("This cannot be undone."), isPresented: $confirming, titleVisibility: .visible) {
                    Button(L("Clear Data"), role: .destructive, action: clear)
                }
            } footer: { Text(L("Data of private tabs is never kept. Installed extensions and bookmarks stay.")) }
        }
        .navigationTitle(L("Clear Data"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if alone { ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } } } }
    }
}
