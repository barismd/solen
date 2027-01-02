import Network
import SafariServices
import SwiftUI

/// A website as an icon on the home screen. Only Safari may put one there itself; every other app gives iOS a small profile with a
/// web clip, which the user confirms in the Settings app. A tap on the icon opens the website in Solen, also inside LiveContainer.
struct HomeIcon {
    var name: String
    let address: String
    var image: UIImage
    /// Nil for a website that is only a page; its icon opens a tab.
    var app: WebApp?

    init(name: String, address: String, image: UIImage, app: WebApp? = nil) { (self.name, self.address, self.image, self.app) = (name, address, image, app) }

    init(_ app: WebApp, _ picture: UIImage?) { self.init(name: app.name, address: app.start, image: picture ?? Self.drawn(nil, app.name), app: app) }

    /// The name and the icon the website chose for this purpose. `found`: its manifest as the engine understood it.
    @MainActor static func suggested(for tab: Tab, _ found: [String: Any]?, _ picture: UIImage?) async -> HomeIcon {
        let maskable = found?["maskable"] as? Bool == true
        if let found, let app = WebApp(found), let picture { return HomeIcon(name: app.name, address: app.start, image: drawn(picture, app.name, whole: maskable), app: app) }
        let own = await tab.run("""
        (() => {
          const link = kind => document.querySelector(`link[rel~="${kind}" i]`)?.href ?? '', text = name => document.querySelector(`meta[name="${name}" i]`)?.content ?? '';
          return [text('apple-mobile-web-app-title') || text('application-name'), link('apple-touch-icon') || link('apple-touch-icon-precomposed')];
        })()
        """) as? [String] ?? ["", ""]
        let names = [own[0], found?["shortName"] as? String ?? "", found?["name"] as? String ?? "", tab.name], name = names.first { !$0.isEmpty } ?? ""
        var image: UIImage?
        if let url = URL(string: own[1]), let data = await Icons.load(url) { image = UIImage(data: data) }
        let drawing = drawn(image ?? picture ?? tab.icon, name, whole: image == nil && picture != nil && maskable)
        return HomeIcon(name: name, address: (found?["start"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? tab.address, image: drawing, app: found.flatMap { WebApp($0) })
    }

    /// iOS shows black where an icon is transparent; small ones get a frame instead of being blown up. `whole`: it is made to be cut at its
    /// edges, so that it fills the square as it is.
    static func drawn(_ image: UIImage?, _ name: String, whole: Bool = false) -> UIImage {
        let side = 180.0, format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            let look = image.map(Icons.look), dark = image.map(Icons.isDark) ?? false
            (image == nil ? UIColor(red: 0.07, green: 0.2, blue: 0.23, alpha: 1) : look?.ground ?? (dark ? .white : UIColor(white: 0.96, alpha: 1))).setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            if whole, let image { image.draw(in: CGRect(x: 0, y: 0, width: side, height: side)) } else if let image, let look, image.size.width > 0, image.size.height > 0 {
                // A sign without a ground gets the room around it that it has on the start page.
                let isSmall = max(image.size.width, image.size.height) * image.scale < 100, part = isSmall ? side * 0.55 : look.fills ? side : side * 0.68 / max(look.extent, 0.5), scale = part / max(image.size.width, image.size.height)
                let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                image.draw(in: CGRect(x: side / 2 - look.middle.x * size.width, y: side / 2 - look.middle.y * size.height, width: size.width, height: size.height))
            } else {
                let letter = NSAttributedString(string: String(name.first ?? "•").uppercased(), attributes: [.font: UIFont.systemFont(ofSize: 96, weight: .semibold), .foregroundColor: UIColor.white]), size = letter.size()
                letter.draw(at: CGPoint(x: (side - size.width) / 2, y: (side - size.height) / 2))
            }
        }
    }

    /// What the icon opens. Inside LiveContainer iOS knows only LiveContainer, which starts Solen and hands the link on.
    private var link: String? {
        var own = URLComponents(string: "solen://open")!
        own.queryItems = [URLQueryItem(name: "url", value: address)]
        // Unlike “&”, a “+” stays as it is, and the reader would take it for a space.
        own.percentEncodedQuery = own.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let text = own.string else { return nil }
        guard FastMode.insideLiveContainer else { return text }
        guard let home = ProcessInfo.processInfo.environment["HOME"] else { return nil }
        var outer = URLComponents(string: FastMode.receiver + "://livecontainer-launch")!
        outer.queryItems = [URLQueryItem(name: "bundle-name", value: Bundle.main.bundleURL.lastPathComponent), URLQueryItem(name: "container-folder-name", value: URL(filePath: home).lastPathComponent), URLQueryItem(name: "open-url", value: Data(text.utf8).base64EncodedString())]
        outer.percentEncodedQuery = outer.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return outer.string
    }

    fileprivate var profile: Data? {
        guard let link, let picture = image.pngData() else { return nil }
        // A profile with the same identifier takes the place of the old one: an app has one icon.
        let id = (app?.key ?? UUID()).uuidString, clip: [String: Any] = [
            "PayloadType": "com.apple.webClip.managed", "PayloadVersion": 1, "PayloadIdentifier": "app.solen.icon.\(id).clip", "PayloadUUID": UUID().uuidString, "PayloadDisplayName": name,
            "Label": name, "URL": link, "Icon": picture, "IsRemovable": true, "Precomposed": true, "FullScreen": true, "IgnoreManifestScope": true,
        ]
        let text = String(format: L("Puts “%@” on the Home Screen. It opens in Solen. Removing this profile removes the icon."), name)
        return try? PropertyListSerialization.data(fromPropertyList: [
            "PayloadType": "Configuration", "PayloadVersion": 1, "PayloadIdentifier": "app.solen.icon.\(id)", "PayloadUUID": UUID().uuidString, "PayloadDisplayName": name, "PayloadOrganization": "Solen",
            "PayloadDescription": text, "PayloadRemovalDisallowed": false, "PayloadContent": [clip],
        ] as [String: Any], format: .xml, options: 0)
    }
}

/// Hands one file to Safari's sheet: only that sheet may pass a profile to iOS, and it takes nothing but web addresses.
/// Only this device can reach it, only under an address nobody can guess, and it ends with the sheet.
private final class ProfileServer {
    private let listener: NWListener, path = "/" + UUID().uuidString + ".mobileconfig", data: Data

    init?(_ data: Data) {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        guard let listener = try? NWListener(using: parameters) else { return nil }
        self.listener = listener
        self.data = data
    }

    /// The address of the file, or nil if it cannot be offered.
    func start(_ done: @escaping (URL?) -> Void) {
        var done: ((URL?) -> Void)? = done
        listener.stateUpdateHandler = { [weak listener, path] state in
            switch state {
            case .ready: done?(listener?.port.flatMap { URL(string: "http://127.0.0.1:\($0.rawValue)\(path)") }); done = nil
            case .failed, .cancelled: done?(nil); done = nil
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: .main)
            self?.read(connection, Data())
        }
        listener.start(queue: .main)
    }

    private func read(_ connection: NWConnection, _ before: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] new, _, ended, error in
            let request = before + (new ?? Data())
            guard let self, error == nil, request.count < 65536 else { return connection.cancel() }
            guard request.range(of: Data("\r\n\r\n".utf8)) != nil else { return ended ? connection.cancel() : self.read(connection, request) }
            let line = String(decoding: request.prefix { $0 != 13 }, as: UTF8.self).split(separator: " "), known = line.count > 1 && line[1] == self.path, head = line.first == "HEAD"
            let type = known ? "200 OK\r\nContent-Type: application/x-apple-aspen-config" : "404 Not Found\r\nContent-Type: text/plain", body = known ? self.data : Data()
            connection.send(content: Data("HTTP/1.1 \(type)\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n".utf8) + (head ? Data() : body), completion: .contentProcessed { _ in connection.cancel() })
        }
    }

    func end() { listener.cancel() }
    deinit { listener.cancel() }
}

struct HomeIconView: View {
    @State var icon: HomeIcon
    /// The second: whether it shall have an icon.
    let add: (HomeIcon, Bool) -> Void
    @State private var wantsIcon = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        Image(uiImage: icon.image).resizable().frame(width: 60, height: 60).clipShape(.rect(cornerRadius: 14))
                        VStack(alignment: .leading, spacing: 4) {
                            TextField(L("Name"), text: $icon.name)
                            Text(icon.address).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
                if icon.app != nil { Section { Toggle(L("Icon on the Home Screen"), isOn: $wantsIcon.animation()) } footer: { Text(L("Opens without tabs and address bar.")) } }
                if wantsIcon { Section(L("How It Works")) {
                    Label(L("Tap Add, then allow the profile."), systemImage: "1.circle")
                    Label(L("Open the Settings app and tap “Profile Downloaded” at the top."), systemImage: "2.circle")
                    Label(L("Tap Install. The icon appears on the Home Screen."), systemImage: "3.circle")
                } }
            }
            .navigationTitle(L("Add to Home Screen"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("Add")) { dismiss(); add(icon, wantsIcon) }.disabled(icon.name.trimmingCharacters(in: .whitespaces).isEmpty) }
            }
        }
    }
}

extension BrowserController: SFSafariViewControllerDelegate {
    /// `done`: whether the website is an app now.
    func addToHomeScreen(_ tab: Tab, _ done: @escaping (Bool) -> Void = { _ in }) {
        let show = { [weak self] (found: [String: Any]?, picture: UIImage?) in
            Task { @MainActor in
                let icon = await HomeIcon.suggested(for: tab, found, picture)
                self?.showHomeIcon(icon, of: tab, done)
            }
            return ()
        }
        guard let describe = tab.page?.describeApp else { return show(nil, nil) }
        describe(show)
    }

    private func showHomeIcon(_ icon: HomeIcon, of tab: Tab, _ done: @escaping (Bool) -> Void) {
        var done: ((Bool) -> Void)? = done
        let answer = { (yes: Bool) in done?(yes); done = nil }
        let sheet = UIHostingController(rootView: HomeIconView(icon: icon) { [weak self] icon, wantsIcon in
            guard let self else { return }
            if var app = icon.app {
                app.name = icon.name
                model.install(app, icon.image)
                tab.page?.appWasInstalled?()
                answer(true)
                if !wantsIcon { showNote(String(format: L("“%@” was added"), app.name), action: (L("Open in App"), { [model] in model.launch(app) })) }
            }
            if wantsIcon { offer(icon) }
        }.onDisappear { answer(false) })
        sheet.sheetPresentationController?.detents = [.medium(), .large()]
        presentOnTop(sheet)
    }

    /// The icon on the Home Screen can only be changed by the user, with a new profile.
    func offerUpdate(of app: WebApp, in page: any SolenTab) {
        page.describeApp? { [weak self] found, picture in
            guard let self, let found, let picture, let new = WebApp(found) else { return }
            ask(app.host, String(format: L("“%@” has a new name or icon."), app.name), accept: L("Update"), of: page) { [weak self] yes, _ in
                guard let self, var now = model.apps.first(where: { $0.id == app.id }) else { return }
                guard yes else { return model.change(app) { $0.refused = new.itsName + new.itsIcon } }
                (now.name, now.itsName, now.itsIcon) = (new.itsName, new.itsName, new.itsIcon)
                let image = HomeIcon.drawn(picture, now.name, whole: found["maskable"] as? Bool == true)
                model.install(now, image)
                offer(HomeIcon(now, image))
            }
        }
    }

    func offer(_ icon: HomeIcon) {
        guard let profile = icon.profile, let server = ProfileServer(profile) else { return showNote(L("The icon could not be created.")) }
        server.start { [weak self] address in
            guard let self, let address else { self?.showNote(L("The icon could not be created.")); return }
            let sheet = SFSafariViewController(url: address)
            sheet.delegate = self
            // The sheet keeps the server for as long as it exists.
            objc_setAssociatedObject(sheet, &ProfileServer.key, server, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            presentOnTop(sheet)
        }
    }

    func safariViewControllerDidFinish(_ controller: SFSafariViewController) { objc_setAssociatedObject(controller, &ProfileServer.key, nil, .OBJC_ASSOCIATION_RETAIN_NONATOMIC) }
}

private extension ProfileServer { static var key = 0 }
