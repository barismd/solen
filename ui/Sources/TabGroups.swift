import SwiftUI

/// A named, coloured group of tabs that lie side by side.
struct TabGroup: Codable, Identifiable, Hashable {
    var id = Int.random(in: 1...Int(Int32.max))
    var title = ""
    var color = "blue"
    var collapsed = false
    /// Of private tabs; extensions never hear of it.
    var isPrivate = false

    /// Stands for the running apps in the overview.
    static let apps = -1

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
    func tabs(of group: TabGroup) -> [Tab] { group.id == TabGroup.apps ? appTabs : tabs.filter { $0.group == group.id } }

    /// The tabs of one mode as they stand in the strip.
    func runs(private isPrivate: Bool) -> [TabRun] {
        var runs: [TabRun] = []
        for tab in tabs(private: isPrivate) {
            let group = group(of: tab)
            if let last = runs.last, last.group?.id == group?.id { runs[runs.count - 1].tabs.append(tab) } else {
                // Named after what lies before, so that a closed tab does not rebuild its neighbours.
                runs.append(TabRun(id: group.map { "\($0.id)" } ?? "after " + (runs.last?.id ?? ""), group: group, tabs: [tab]))
            }
        }
        return runs
    }

    /// For the overview: first all tabs without a group, then the groups.
    func sections(private isPrivate: Bool) -> [TabRun] {
        let runs = runs(private: isPrivate), loose = runs.filter { $0.group == nil }.flatMap(\.tabs)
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

    /// The place of the same mode next to this one that is not hidden in a folded group.
    func nearest(to index: Int, without group: Int? = nil, private isPrivate: Bool) -> Int? {
        let hidden = Set(groups.filter { $0.collapsed || $0.id == group }.map(\.id))
        return tabs.indices.filter { tabs[$0].isPrivate == isPrivate && tabs[$0].app == nil }.filter { tabs[$0].group.map { !hidden.contains($0) } ?? true }.min { abs($0 - index) < abs($1 - index) }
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

    /// Tabs moved by hand, to a place between two others. `group` is the one they belong to there.
    func place(_ moved: [Tab], in group: Int?, after left: Tab?, before right: Tab?) {
        reorder { tabs in
            for tab in moved {
                tab.group = group
                // Among pinned tabs it becomes one of them, among others it is none.
                if group != nil || tab.isPrivate { tab.pinned = false } else if right?.pinned == true { tab.pinned = true } else if left?.pinned == false { tab.pinned = false }
            }
            tabs.removeAll { tab in moved.contains { $0 === tab } }
            let index = right.flatMap { right in tabs.firstIndex { $0 === right } } ?? left.flatMap { left in tabs.firstIndex { $0 === left } }.map { $0 + 1 } ?? tabs.count
            tabs.insert(contentsOf: moved, at: index)
        }
    }

    /// Folds or unfolds the group. The shown tab must stay visible, so another one takes its place.
    func fold(_ group: TabGroup, _ wanted: Bool? = nil) {
        let folded = wanted ?? !group.collapsed
        if folded, current?.group == group.id {
            if let next = nearest(to: tabs.firstIndex { $0 === current } ?? 0, without: group.id, private: group.isPrivate) { select(tabs[next]) } else { open("", isPrivate: group.isPrivate, always: true) }
        }
        change(group) { $0.collapsed = folded }
    }

    func openTab(in group: TabGroup) {
        let tab = add("", isPrivate: group.isPrivate)
        put([tab], in: group.id)
        if group.collapsed { fold(group, false) }
    }

    func duplicate(_ tab: Tab) {
        let copy = add(tab.address, isPrivate: tab.isPrivate, at: tabs.firstIndex { $0 === tab }.map { $0 + 1 }, past: past(of: tab))
        if tab.group != nil, copy.group == nil { put([copy], in: tab.group) }
    }

    func closeOthers(than tab: Tab) {
        select(tab)
        tabs.filter { $0 !== tab && !$0.pinned && $0.isPrivate == tab.isPrivate && $0.app == nil }.forEach(close)
    }
}
