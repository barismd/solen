import SwiftUI
import UniformTypeIdentifiers

struct TabStrip: View {
    @ObservedObject var model: Model
    var body: some View {
        HStack(spacing: 4) {
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(model.runs) { run in
                            if let group = run.group { GroupName(model: model, group: group).padding(.leading, 4) }
                            if run.group?.collapsed != true {
                                ForEach(run.tabs) { tab in StripItem(model: model, tab: tab, selected: model.current === tab, color: run.group?.tint).id(tab.id) }
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .animation(.snappy, value: model.groups)
                }
                .onChange(of: model.current?.id) { _, id in withAnimation { reader.scrollTo(id) } }
                .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { reader.scrollTo(model.current?.id) } }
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
    let color: Color?
    var body: some View {
        HStack(spacing: 8) {
            if tab.isPrivate { Image(systemName: "hand.raised.fill").font(.caption2) } else { Icon(image: tab.icon, name: tab.name, size: 18) }
            if !tab.pinned {
                Text(tab.name).font(.footnote.weight(selected ? .medium : .regular)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                TabSound(tab: tab)
                Button(L("Close Tab"), systemImage: "xmark") { model.close(tab) }.labelStyle(.iconOnly).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(selected ? Color.primary : Color.secondary)
        .padding(.horizontal, 10)
        .frame(width: tab.pinned ? 38 : 190, height: 34)
        .background(selected ? AnyShapeStyle(color?.opacity(0.35) ?? Color(.secondarySystemFill)) : AnyShapeStyle(color?.opacity(0.12) ?? .clear), in: .capsule)
        .contentShape(.capsule)
        .onTapGesture { model.select(tab) }
        .movable(tab, in: model)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tab.name)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

private struct TabSound: View {
    @ObservedObject var tab: Tab
    var body: some View {
        if tab.muted { Image(systemName: "speaker.slash.fill").font(.caption2) } else if tab.playing { Image(systemName: "speaker.wave.2.fill").font(.caption2) }
    }
}

/// The coloured name in front of the tabs of a group. A tap folds them.
private struct GroupName: View {
    let model: Model
    let group: TabGroup
    @State private var renaming = false
    @State private var name = ""
    var body: some View {
        Button { model.fold(group) } label: {
            HStack(spacing: 5) {
                if group.title.isEmpty { Circle().frame(width: 10, height: 10) } else { Text(group.title).lineLimit(1) }
                if group.collapsed { Text(model.tabs(of: group).count, format: .number).monospacedDigit().opacity(0.8) }
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(group.collapsed ? Color.white : group.tint)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(group.tint.opacity(group.collapsed ? 0.85 : 0.2), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("Group") + " " + group.title)
        .contextMenu {
            Button(L("Rename"), systemImage: "pencil") { name = group.title; renaming = true }
            Menu(L("Color"), systemImage: "paintpalette") {
                ForEach(TabGroup.colors, id: \.0) { color, tint in
                    Button { model.change(group) { $0.color = color } } label: { Label { Text(L(color.capitalized)) } icon: { Image(uiImage: TabGroup.dot(tint, chosen: color == group.color)) } }
                }
            }
            Button(L("New Tab in Group"), systemImage: "plus") { model.openTab(in: group) }
            Button(L("Ungroup"), systemImage: "rectangle.3.group") { model.put(model.tabs(of: group), in: nil) }
            Button(L("Close Group"), systemImage: "xmark", role: .destructive) { model.tabs(of: group).forEach(model.close) }
        }
        .alert(L("Group Name"), isPresented: $renaming) {
            TextField(L("Name"), text: $name)
            Button(L("Cancel"), role: .cancel) {}
            Button(L("Save")) { model.change(group) { $0.title = name } }
        }
    }
}

/// What a long press on a tab offers, in the strip and in the overview.
private struct TabMenu: View {
    let model: Model
    let tab: Tab
    var body: some View {
        Button(L("Duplicate"), systemImage: "plus.square.on.square") { model.duplicate(tab) }
        if !tab.isPrivate { Button(L(tab.pinned ? "Unpin" : "Pin"), systemImage: tab.pinned ? "pin.slash" : "pin") { model.pin(tab, !tab.pinned) } }
        if tab.canMute { Button(L(tab.muted ? "Unmute" : "Mute"), systemImage: tab.muted ? "speaker.wave.2" : "speaker.slash") { tab.setMuted(!tab.muted) } }
        if !tab.isPrivate, !tab.address.isEmpty { Button(L("Add to Reading List"), systemImage: "eyeglasses") { model.addReading(tab.name, tab.address) } }
        Divider()
        Menu(L("Add to Group"), systemImage: "rectangle.3.group") {
            Button(L("New Group"), systemImage: "plus") { model.put([tab], in: model.makeGroup(isPrivate: tab.isPrivate)) }
            ForEach(model.groups.filter { $0.id != tab.group && $0.isPrivate == tab.isPrivate }) { group in
                Button { model.put([tab], in: group.id) } label: { Label { Text(group.shownTitle) } icon: { Image(uiImage: TabGroup.dot(group.tint)) } }
            }
        }
        if tab.group != nil { Button(L("Remove from Group"), systemImage: "rectangle.badge.minus") { model.put([tab], in: nil) } }
        Divider()
        Button(L("Close Other Tabs"), systemImage: "xmark.square", role: .destructive) { model.closeOthers(than: tab) }
        Button(L("Close Tab"), systemImage: "xmark", role: .destructive) { model.close(tab) }
    }
}

private struct Movable: ViewModifier {
    private static let kind = UTType(importedAs: "com.solen.tab", conformingTo: .data)
    let tab: Tab
    let model: Model
    func body(content: Content) -> some View {
        content
            .contextMenu { TabMenu(model: model, tab: tab) }
            .onDrag {
                model.dragged = tab
                // Other apps get the link; only this one sees the tab.
                let provider = URL(string: tab.address).map { NSItemProvider(object: $0 as NSURL) } ?? NSItemProvider()
                provider.registerDataRepresentation(forTypeIdentifier: Self.kind.identifier, visibility: .ownProcess) { done in done(Data(), nil); return nil }
                return provider
            }
            .onDrop(of: [Self.kind], isTargeted: nil) { _ in
                guard let dragged = model.dragged, dragged !== tab, dragged.isPrivate == tab.isPrivate else { return false }
                withAnimation(.snappy) { model.drop(dragged, on: tab) }
                model.dragged = nil
                return true
            }
    }
}

private extension View {
    func movable(_ tab: Tab, in model: Model) -> some View { modifier(Movable(tab: tab, model: model)) }
}

// MARK: Overview

struct TabGrid: View {
    @ObservedObject var model: Model
    @Environment(\.horizontalSizeClass) private var width
    @State private var search = ""
    let close: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: width == .regular ? 230 : 158, maximum: 320), spacing: 16)], alignment: .leading, spacing: 16) {
                    if search.isEmpty {
                        ForEach(model.sections) { run in
                            Section {
                                if run.group?.collapsed != true { ForEach(run.tabs, content: card) }
                            } header: {
                                if let group = run.group { GroupName(model: model, group: group) }
                            }
                        }
                    } else {
                        ForEach(model.tabs.filter { $0.name.localizedCaseInsensitiveContains(search) || $0.address.localizedCaseInsensitiveContains(search) }, content: card)
                    }
                }
                .padding(16)
                .animation(.snappy, value: model.tabs.map(\.id))
                .animation(.snappy, value: model.groups)
            }
            .searchable(text: $search, prompt: L("Search Tabs"))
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

    private func card(_ tab: Tab) -> some View {
        TabCard(model: model, tab: tab, selected: model.current === tab) { model.select(tab); close() }.movable(tab, in: model)
    }
}

private struct TabCard: View {
    let model: Model
    @ObservedObject var tab: Tab
    let selected: Bool
    let select: () -> Void
    var body: some View {
        let color = model.group(of: tab)?.tint
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Icon(image: tab.icon, name: tab.name, size: 20)
                Text(tab.name).font(.footnote.weight(.medium)).lineLimit(1)
                Spacer(minLength: 0)
                TabSound(tab: tab)
                if tab.pinned { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.secondary).frame(width: 32, height: 32) } else {
                    Button(L("Close Tab"), systemImage: "xmark") { model.close(tab) }
                        .labelStyle(.iconOnly).font(.footnote).foregroundStyle(.secondary).frame(width: 32, height: 32)
                }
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
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(selected ? AnyShapeStyle(color ?? .accentColor) : color.map { AnyShapeStyle($0.opacity(0.5)) } ?? AnyShapeStyle(.separator), lineWidth: selected ? 3 : color == nil ? 1 : 2) }
        .contentShape(.rect(cornerRadius: 16))
        .onTapGesture(perform: select)
        .accessibilityElement(children: .contain)
    }
}
