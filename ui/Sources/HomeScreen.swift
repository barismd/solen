import Network
import SafariServices
import SwiftUI

/// A website as an icon on the home screen. Only Safari may put one there itself; every other app gives iOS a small profile with a
/// web clip, which the user confirms in the Settings app. A tap on the icon opens the website in Solen, also inside LiveContainer.
struct HomeIcon {
    var name: String
    let address: String
    var image: UIImage

    /// The name and the icon the website chose for this purpose.
    @MainActor static func suggested(for tab: Tab) async -> HomeIcon {
        let found = await tab.run("""
        (() => {
          const link = kind => document.querySelector(`link[rel~="${kind}" i]`)?.href ?? '', text = name => document.querySelector(`meta[name="${name}" i]`)?.content ?? '';
          return [text('apple-mobile-web-app-title') || text('application-name'), link('manifest'), link('apple-touch-icon') || link('apple-touch-icon-precomposed')];
        })()
        """) as? [String] ?? ["", "", ""]
        var name = found[0], address = tab.address, icons = [found[2]]
        if let manifest = await Icons.Manifest(found[1]) {
            if name.isEmpty { name = manifest.values["short_name"] as? String ?? manifest.values["name"] as? String ?? "" }
            // The page a website wants to begin with has to be one of its own.
            if let start = manifest.values["start_url"] as? String, let first = URL(string: start, relativeTo: manifest.url)?.absoluteURL, let here = URL(string: address), first.scheme == here.scheme, first.host() == here.host(), first.port == here.port { address = first.absoluteString }
            icons += manifest.icons
        }
        var image: UIImage?
        for icon in icons where image == nil { if let url = URL(string: icon), let data = await Icons.load(url) { image = UIImage(data: data) } }
        return HomeIcon(name: name.isEmpty ? tab.name : name, address: address, image: drawn(image ?? tab.icon, name.isEmpty ? tab.name : name))
    }

    /// iOS shows black where an icon is transparent; small ones get a frame instead of being blown up.
    private static func drawn(_ image: UIImage?, _ name: String) -> UIImage {
        let side = 180.0, format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            let dark = image.map(Icons.isDark) ?? false
            (image == nil ? UIColor(red: 0.07, green: 0.2, blue: 0.23, alpha: 1) : dark ? .white : UIColor(white: 0.96, alpha: 1)).setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            if let image, image.size.width > 0, image.size.height > 0 {
                let part = max(image.size.width, image.size.height) * image.scale >= 100 ? side : side * 0.55, scale = part / max(image.size.width, image.size.height)
                let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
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
        let id = UUID().uuidString, clip: [String: Any] = [
            "PayloadType": "com.apple.webClip.managed", "PayloadVersion": 1, "PayloadIdentifier": "app.solen.icon.\(id).clip", "PayloadUUID": UUID().uuidString, "PayloadDisplayName": name,
            "Label": name, "URL": link, "Icon": picture, "IsRemovable": true, "Precomposed": true, "FullScreen": true, "IgnoreManifestScope": true,
        ]
        let text = String(format: L("Puts “%@” on the Home Screen. It opens in Solen. Removing this profile removes the icon."), name)
        return try? PropertyListSerialization.data(fromPropertyList: [
            "PayloadType": "Configuration", "PayloadVersion": 1, "PayloadIdentifier": "app.solen.icon.\(id)", "PayloadUUID": id, "PayloadDisplayName": name, "PayloadOrganization": "Solen",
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
    let add: (HomeIcon) -> Void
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
                Section(L("How It Works")) {
                    Label(L("Tap Add, then allow the profile."), systemImage: "1.circle")
                    Label(L("Open the Settings app and tap “Profile Downloaded” at the top."), systemImage: "2.circle")
                    Label(L("Tap Install. The icon appears on the Home Screen."), systemImage: "3.circle")
                }
            }
            .navigationTitle(L("Add to Home Screen"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("Add")) { dismiss(); add(icon) }.disabled(icon.name.trimmingCharacters(in: .whitespaces).isEmpty) }
            }
        }
    }
}

extension BrowserController: SFSafariViewControllerDelegate {
    func addToHomeScreen(_ tab: Tab) {
        Task { @MainActor [weak self] in
            let icon = await HomeIcon.suggested(for: tab)
            let sheet = UIHostingController(rootView: HomeIconView(icon: icon) { [weak self] in self?.offer($0) })
            sheet.sheetPresentationController?.detents = [.medium(), .large()]
            self?.presentOnTop(sheet)
        }
    }

    private func offer(_ icon: HomeIcon) {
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
