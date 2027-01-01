import SwiftUI

/// A notification of a website or an extension. iOS shows it once and forgets it; this one waits until somebody looked at it.
struct Notice: Codable, Identifiable, Equatable {
    /// The one of the engine, or the extension's id and its own name for it.
    let id: String
    var origin: String
    var title: String
    var text: String
    var date = Date.now
    /// Of a service worker: the website hears of a tap even without an open page.
    var persistent = false
    /// The part of the id that belongs to an extension.
    var own: String?
    var unread = true
}

extension Model {
    /// iOS keeps about as many for an app.
    private static let mostNotices = 100
    var hasUnread: Bool { notices.contains(where: \.unread) }

    /// One with the same id takes the place of the older one, as on the screen.
    func add(_ notice: Notice) { notices = Array(([notice] + notices.filter { $0.id != notice.id }).prefix(Self.mostNotices)) }

    /// `seen`: the user dealt with it. Otherwise its website or extension took it back.
    func endNotice(_ id: String, seen: Bool) {
        guard let index = notices.firstIndex(where: { $0.id == id }) else { return }
        if seen { notices[index].unread = false } else { notices.remove(at: index) }
    }

    func readNotices() { if hasUnread { notices = notices.map { var one = $0; one.unread = false; return one } } }
    func removeNotices(where gone: (Notice) -> Bool) { if notices.contains(where: gone) { notices.removeAll(where: gone) } }

    /// As a tap on the notification itself. A website that is gone is opened, as in Chrome.
    func open(_ notice: Notice) {
        endNotice(notice.id, seen: true)
        if let own = notice.own { return extensions.send("notifications.onClicked", [own], to: notice.origin, gesture: true) }
        guard let tell = engine.openNotification else { return openLink(notice.origin) }
        tell(notice.id, notice.origin, notice.persistent) { [weak self] answered in if !answered { self?.openLink(notice.origin) } }
    }
}

struct NoticeList: View {
    @ObservedObject var model: Model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            ForEach(model.notices) { notice in
                Button { dismiss(); model.open(notice) } label: { row(notice) }
                    .swipeActions { Button(L("Delete"), role: .destructive) { model.removeNotices { $0.id == notice.id } } }
            }
        }
        .overlay { if model.notices.isEmpty { ContentUnavailableView(L("No notifications"), systemImage: "bell", description: Text(L("What websites and extensions send you while Solen is running appears here."))) } }
        .toolbar { ToolbarItem(placement: .topBarLeading) { if !model.notices.isEmpty { Button(L("Clear")) { model.removeNotices { _ in true } } } } }
        .navigationTitle(L("Notifications"))
    }

    private func row(_ notice: Notice) -> some View {
        let sender = notice.own == nil ? nil : model.extensions.list.first { $0.id == notice.origin }
        let name = sender?.name ?? URL(string: notice.origin)?.host() ?? notice.origin
        return HStack(alignment: .top, spacing: 12) {
            Icon(image: sender?.icon ?? Icons.image(for: notice.origin), name: name, size: 30, tiled: sender == nil ? nil : false)
            VStack(alignment: .leading, spacing: 2) {
                Text(notice.title).fontWeight(notice.unread ? .semibold : .regular).lineLimit(2).foregroundStyle(Color.primary)
                if !notice.text.isEmpty { Text(notice.text).font(.subheadline).lineLimit(4).foregroundStyle(Color.primary) }
                Text(name + " · " + notice.date.formatted(.relative(presentation: .named))).font(.caption).lineLimit(1).foregroundStyle(Color.secondary)
            }
            Spacer(minLength: 0)
            if notice.unread { Circle().fill(.tint).frame(width: 9, height: 9).padding(.top, 6).accessibilityLabel(L("Unread")) }
        }
    }
}
