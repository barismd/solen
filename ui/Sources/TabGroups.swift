import SwiftUI

/// A named, coloured group of tabs that lie side by side.
struct TabGroup: Codable, Identifiable, Hashable {
    var id = Int.random(in: 1...Int(Int32.max))
    var title = ""
    var color = "blue"
    var collapsed = false
    /// Of private tabs; extensions never hear of it.
    var isPrivate = false

    /// The names that chrome.tabGroups uses.
    static let colors: [(String, Color)] = [
        ("grey", .gray), ("blue", .blue), ("red", .red), ("yellow", .yellow), ("green", .green), ("pink", .pink), ("purple", .purple), ("cyan", .cyan), ("orange", .orange),
    ]
    var tint: Color { Self.colors.first { $0.0 == color }?.1 ?? .gray }
    var shownTitle: String { title.isEmpty ? L("Unnamed Group") : title }

    /// Menus draw symbols in one colour only.
    static func dot(_ color: Color, chosen: Bool = false) -> UIImage {
        let image = UIImage(systemName: chosen ? "checkmark.circle.fill" : "circle.fill") ?? UIImage()
        return image.withTintColor(UIColor(color), renderingMode: .alwaysOriginal)
    }
}

/// Neighbouring tabs of one group, or without one.
struct TabRun: Identifiable {
    let id: String
    let group: TabGroup?
    var tabs: [Tab]
}

extension Model {
    func group(of tab: Tab) -> TabGroup? { tab.group.flatMap { id in groups.first { $0.id == id } } }
    func tabs(of group: TabGroup) -> [Tab] { tabs.filter { $0.group == group.id } }

    var runs: [TabRun] {
        var runs: [TabRun] = [], first = true
        for tab in tabs {
            let group = group(of: tab)
            if !first, let last = runs.last, last.group?.id == group?.id { runs[runs.count - 1].tabs.append(tab) } else {
                // Named after what lies before, so that a closed tab does not rebuild its neighbours.
                runs.append(TabRun(id: group.map { "\($0.id)" } ?? "after " + (runs.last?.id ?? ""), group: group, tabs: [tab]))
            }
            first = false
        }
        return runs
    }

    /// For the overview: first all tabs without a group, then the groups.
    var sections: [TabRun] {
        let runs = runs, loose = runs.filter { $0.group == nil }.flatMap(\.tabs)
        return (loose.isEmpty ? [] : [TabRun(id: "loose", group: nil, tabs: loose)]) + runs.filter { $0.group != nil }
    }

    /// The number of a new group in the colour that is used least.
    func makeGroup(isPrivate: Bool = false) -> Int {
        let used = groups.map(\.color), colors = TabGroup.colors.dropFirst().map(\.0)
        let group = TabGroup(color: colors.min { a, b in used.filter { $0 == a }.count < used.filter { $0 == b }.count } ?? "blue", isPrivate: isPrivate)
        changeGroups { $0.append(group) }
        return group.id
    }

    func change(_ group: TabGroup, _ change: (inout TabGroup) -> Void) {
        changeGroups { groups in if let index = groups.firstIndex(where: { $0.id == group.id }) { change(&groups[index]) } }
    }

    /// The place next to this one that is not hidden in a folded group.
    func nearest(to index: Int, without group: Int? = nil) -> Int? {
        let hidden = Set(groups.filter { $0.collapsed || $0.id == group }.map(\.id))
        return tabs.indices.filter { tabs[$0].group.map { !hidden.contains($0) } ?? true }.min { abs($0 - index) < abs($1 - index) }
    }

    /// Without a group the tabs go behind the one they were in.
    func put(_ chosen: [Tab], in group: Int?) {
        let chosen = chosen.filter { $0.group != group }
        guard !chosen.isEmpty else { return }
        reorder { tabs in
            // Each goes directly behind the old group, so the last one is first.
            for tab in group == nil ? chosen.reversed() : chosen {
                let old = tab.group
                tab.group = group
                if group != nil { tab.pinned = false }
                guard let near = tabs.lastIndex(where: { $0 !== tab && $0.group != nil && $0.group == group ?? old }), let index = tabs.firstIndex(where: { $0 === tab }) else { continue }
                tabs.remove(at: index)
                tabs.insert(tab, at: near + (index < near ? 0 : 1))
            }
        }
    }

    func pin(_ tab: Tab, _ pinned: Bool) {
        reorder { _ in
            tab.pinned = pinned
            if pinned { tab.group = nil }
        }
    }

    /// The dragged tab takes the place of the other one, and joins its group.
    func drop(_ tab: Tab, on target: Tab) {
        reorder { tabs in
            guard let to = tabs.firstIndex(where: { $0 === target }), let from = tabs.firstIndex(where: { $0 === tab }) else { return }
            tab.group = target.group
            tab.pinned = target.pinned
            tabs.insert(tabs.remove(at: from), at: to)
        }
    }

    /// Folds or unfolds the group. The shown tab must stay visible, so another one takes its place.
    func fold(_ group: TabGroup, _ wanted: Bool? = nil) {
        let folded = wanted ?? !group.collapsed
        if folded, current?.group == group.id {
            if let next = nearest(to: tabs.firstIndex { $0 === current } ?? 0, without: group.id) { select(tabs[next]) } else { open("", always: true) }
        }
        change(group) { $0.collapsed = folded }
    }

    func openTab(in group: TabGroup) {
        let tab = add("", isPrivate: group.isPrivate)
        put([tab], in: group.id)
        if group.collapsed { fold(group, false) }
    }

    func duplicate(_ tab: Tab) {
        let copy = add(tab.webKit ? "" : tab.address, isPrivate: tab.isPrivate, at: tabs.firstIndex { $0 === tab }.map { $0 + 1 })
        if tab.webKit, !tab.isPrivate { switchEngine(copy) }
        if tab.webKit { load(tab.address, in: copy) }
        if tab.group != nil, copy.group == nil { put([copy], in: tab.group) }
    }

    func closeOthers(than tab: Tab) {
        select(tab)
        tabs.filter { $0 !== tab && !$0.pinned && $0.isPrivate == tab.isPrivate }.forEach(close)
    }
}
