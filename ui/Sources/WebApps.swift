import SwiftUI

/// An installed website: its manifest as it was when the user added it. It runs in a tab of its own without tabs and address bar.
struct WebApp: Codable, Identifiable, Hashable {
    struct Shortcut: Codable, Hashable { var name, address: String }
    /// The one of the manifest.
    let id: String
    /// Names the picture and the profile of the icon, so that a new profile takes the place of the old one.
    var key = UUID()
    var name, start, scope, display: String
    /// Earlier start addresses: an icon on the Home Screen keeps the one it was made with.
    var starts: [String] = []
    /// What the website calls itself and its icon. The user may have chosen another name.
    var itsName = "", itsIcon = ""
    /// A new name and icon that the user did not want.
    var refused: String?
    var orientation = "", launch = "", theme: String?, ground: String?
    var shortcuts: [Shortcut] = []
    var checked = Date()
    /// Of navigator.setAppBadge(): 0 is a dot.
    var badge: Int?
    /// How often it was told how to leave it.
    var told = 0

    init?(_ found: [String: Any], name: String? = nil) {
        func text(_ key: String) -> String { found[key] as? String ?? "" }
        guard found["installable"] as? Bool == true, !text("id").isEmpty, !text("start").isEmpty, !text("scope").isEmpty else { return nil }
        id = text("id")
        itsName = text("shortName").isEmpty ? text("name") : text("shortName")
        self.name = name ?? itsName
        (start, scope, display) = (text("start"), text("scope"), text("display"))
        take(found)
    }

    /// Everything that may change without asking: what the user sees on the Home Screen stays.
    mutating func take(_ found: [String: Any]) {
        func text(_ key: String) -> String { found[key] as? String ?? "" }
        if start != text("start") { starts = [start] + starts.filter { $0 != text("start") }.prefix(4) }
        (start, scope, display, orientation, launch, itsIcon) = (text("start"), text("scope"), text("display"), text("orientation"), text("launch"), itsIcon.isEmpty ? text("icon") : itsIcon)
        (theme, ground) = (found["theme"] as? String, found["ground"] as? String)
        shortcuts = (found["shortcuts"] as? [[String: String]] ?? []).compactMap { one in one["name"].flatMap { name in one["address"].map { Shortcut(name: name, address: $0) } } }
        checked = .now
    }

    /// As in Chromium: the scope ends where the manifest says, also within a name.
    func contains(_ address: String) -> Bool { address.hasPrefix(scope) }
    func isStart(_ address: String) -> Bool { address == start || starts.contains(address) }
    var host: String { URL(string: start)?.host() ?? start }

    var orientations: UIInterfaceOrientationMask {
        switch orientation {
        case "portrait": [.portrait, .portraitUpsideDown]
        case "portrait-primary": .portrait
        case "portrait-secondary": .portraitUpsideDown
        case "landscape": .landscape
        case "landscape-primary": .landscapeRight
        case "landscape-secondary": .landscapeLeft
        default: .all
        }
    }
}

extension UIColor {
    /// #rrggbb
    convenience init?(web text: String?) {
        guard let text, text.count == 7, text.hasPrefix("#"), let number = Int(text.dropFirst(), radix: 16) else { return nil }
        self.init(red: CGFloat(number >> 16) / 255, green: CGFloat(number >> 8 & 255) / 255, blue: CGFloat(number & 255) / 255, alpha: 1)
    }
}

extension Model {
    func app(of tab: Tab?) -> WebApp? { tab?.app.flatMap { id in apps.first { $0.id == id } } }
    /// The one with the longest scope that holds this address.
    func app(for address: String) -> WebApp? { apps.filter { $0.contains(address) || $0.isStart(address) }.max { $0.scope.count < $1.scope.count } }
    var appTabs: [Tab] { tabs.filter { $0.app != nil } }

    // MARK: Pictures

    private var appPictures: URL { folder.appending(path: "apps") }
    private func picturePlace(_ app: WebApp) -> URL { appPictures.appending(path: app.key.uuidString + ".png") }
    func picture(of app: WebApp) -> UIImage? {
        if let known = knownPictures[app.key] { return known }
        let image = UIImage(contentsOfFile: picturePlace(app).path)
        knownPictures[app.key] = image
        return image
    }
    /// Those of apps that are gone go, too.
    func tidyPictures() {
        let names = Set(apps.map { $0.key.uuidString + ".png" })
        for name in (try? FileManager.default.contentsOfDirectory(atPath: appPictures.path)) ?? [] where !names.contains(name) { try? FileManager.default.removeItem(at: appPictures.appending(path: name)) }
    }

    // MARK: The list

    func install(_ app: WebApp, _ picture: UIImage) {
        var app = app
        if let old = apps.first(where: { $0.id == app.id }) { (app.key, app.starts, app.told, app.badge) = (old.key, old.starts + (old.isStart(app.start) ? [] : [old.start]), old.told, old.badge) }
        try? FileManager.default.createDirectory(at: appPictures, withIntermediateDirectories: true)
        try? picture.pngData()?.write(to: picturePlace(app), options: .atomic)
        knownPictures[app.key] = picture
        if let index = apps.firstIndex(where: { $0.id == app.id }) { apps[index] = app } else { apps.append(app) }
    }

    /// What the website stored stays, as with a bookmark.
    func remove(_ app: WebApp) {
        appTabs.filter { $0.app == app.id }.forEach(close)
        apps.removeAll { $0.id == app.id }
        knownPictures[app.key] = nil
        tidyPictures()
    }

    func change(_ app: WebApp, _ change: (inout WebApp) -> Void) {
        if let index = apps.firstIndex(where: { $0.id == app.id }) { change(&apps[index]) }
    }

    func setBadge(_ number: Int?, for address: String) {
        if let app = app(for: address), app.badge != number { change(app) { $0.badge = number } }
    }

    // MARK: Running

    /// From its icon, the list, a shortcut, a notification or another app. Its start address only brings it to the front, as on Android.
    func launch(_ app: WebApp, at address: String? = nil) {
        let target = address.flatMap { app.isStart($0) ? nil : $0 }
        guard target == nil || app.launch != "navigate-new", let tab = tabs.last(where: { $0.app == app.id && $0.opener == nil }) else { return begin(app, at: target ?? app.start) }
        select(tab)
        guard let target, let page = tab.page else { return }
        if app.launch == "focus-existing", app.contains(tab.address) { page.launch?(withAddress: target, loads: false) } else {
            page.launch?(withAddress: target, loads: true)
            page.load(target)
        }
    }

    private func begin(_ app: WebApp, at address: String) {
        extensions.newWindow("app") { add(address, app: app.id) }.page?.launch?(withAddress: address, loads: true)
    }

    /// Goes on with this page among the other tabs.
    func openInTab(_ tab: Tab) {
        let address = tab.address, opener = tab.opener
        if opener != nil { close(tab) } else { returnToApp(tab) }
        add(address)
    }

    /// Back from a page that is not part of the app.
    func returnToApp(_ tab: Tab) {
        guard tab.opener == nil, let app = app(of: tab), let page = tab.page else { return close(tab) }
        if let back = page.pagesBehind?(true).firstIndex(where: { $0.count > 1 && app.contains($0[1]) }) { page.go?(by: -(back + 1)) } else { page.load(app.start) }
    }

    /// The website was opened and its manifest read. True if it has a new name or icon, about which the user has to be asked.
    func found(_ app: WebApp, _ description: [String: Any]) -> Bool {
        guard app.checked.timeIntervalSinceNow < -86400, let now = WebApp(description) else { return false }
        change(app) { $0.take(description) }
        return (now.itsName != app.itsName || now.itsIcon != app.itsIcon) && app.refused != now.itsName + now.itsIcon
    }
}

/// An app with its icon and its badge, as on the Home Screen.
struct AppIcon: View {
    @ObservedObject var model: Model
    let app: WebApp
    var size = 56.0

    var body: some View {
        Group {
            if let image = model.picture(of: app) { Image(uiImage: image).resizable().frame(width: size, height: size).clipShape(.rect(cornerRadius: size / 4.4)) } else { Icon(image: nil, name: app.name, size: size) }
        }
        .overlay(alignment: .topTrailing) {
            if let badge = app.badge {
                Text(badge == 0 ? "" : badge > 99 ? "99+" : "\(badge)").font(.caption2.bold()).foregroundStyle(.white).padding(.horizontal, 5)
                    .frame(minWidth: badge == 0 ? 12 : 20, minHeight: badge == 0 ? 12 : 20).background(.red, in: .capsule).offset(x: 6, y: -6)
            }
        }
        .accessibilityHidden(true)
    }
}

/// What can be done with an app, for a held tile and for a row.
struct AppMenu: View {
    let model: Model, app: WebApp
    let open: (String?) -> Void
    /// Makes the icon for the Home Screen again.
    let addIcon: () -> Void
    let remove: () -> Void

    var body: some View {
        ForEach(app.shortcuts, id: \.self) { shortcut in Button(shortcut.name, systemImage: "arrow.up.forward") { open(shortcut.address) } }
        Button(L("Open in Tab"), systemImage: "plus.square.on.square") { model.open(app.start, always: true) }
        Button(L("Add to Home Screen"), systemImage: "plus.app", action: addIcon)
        if let url = URL(string: app.start) { ShareLink(L("Share"), item: url) }
        Button(L("Remove"), systemImage: "trash", role: .destructive, action: remove)
    }
}

struct AppList: View {
    @ObservedObject var model: Model
    let close: () -> Void
    @State private var removing: WebApp?

    var body: some View {
        List(model.apps) { app in
            Button { close(); model.launch(app) } label: {
                HStack(spacing: 14) {
                    AppIcon(model: model, app: app, size: 44)
                    VStack(alignment: .leading, spacing: 2) { Text(app.name).lineLimit(1); Text(app.host).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .foregroundStyle(.primary)
            .contextMenu { AppMenu(model: model, app: app, open: { close(); model.launch(app, at: $0) }, addIcon: { model.addIcon(app) }, remove: { removing = app }) }
            .swipeActions { Button(L("Remove"), role: .destructive) { removing = app } }
        }
        .overlay { if model.apps.isEmpty { Nothing(L("Apps"), "square.grid.2x2", L("Websites that you add to the Home Screen appear here.")) } }
        .modifier(AppRemoval(model: model, app: $removing))
        .navigationTitle(L("Apps"))
    }
}

/// Solen cannot take the icon away, so it says who can.
struct AppRemoval: ViewModifier {
    let model: Model
    @Binding var app: WebApp?

    func body(content: Content) -> some View {
        content.alert(app?.name ?? "", isPresented: Binding(get: { app != nil }, set: { if !$0 { app = nil } }), presenting: app) { app in
            Button(L("Remove"), role: .destructive) { model.remove(app) }
            Button(L("Cancel"), role: .cancel) {}
        } message: { _ in Text(L("The icon stays on the Home Screen until you remove it there.")) }
    }
}
