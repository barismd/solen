import UIKit

/// The interface without Chromium, for simulators: every tab is a WebKitTab, the extensions do nothing. Environment: SCENE and LANDSCAPE.
final class DemoEngine: NSObject, SolenEngine {
    weak var ui: (any SolenUI)?
    var version: Int { kSolenUIVersion }
    var engineVersion: String { "Demo" }
    func openTab(_ address: String, private isPrivate: Bool) -> any SolenTab {
        WebKitTab(address: address, isPrivate: isPrivate, ui: ui!)
    }
    func clearBrowsingData(_ completion: @escaping () -> Void) { completion() }

    var hasExtensions = false
    private static let samples: [(String, String, UIColor, String)] = [
        ("Page Darkener", "moon.fill", .systemIndigo, "\"host_permissions\": [\"<all_urls>\"], \"commands\": {\"go\": {\"suggested_key\": \"Alt+Shift+D\", \"description\": \"Switch\"}}"),
        ("Ad Shield", "shield.fill", .systemRed, "\"permissions\": [\"declarativeNetRequest\", \"tabs\"]"),
        ("Clipper", "scissors", .systemTeal, "\"permissions\": [\"notifications\"], \"host_permissions\": [\"https://*.wikipedia.org/*\"]"),
    ]
    private(set) lazy var entries: [[String: Any]] = Self.samples.enumerated().map { index, sample in
        let folder = URL.temporaryDirectory.appending(path: sample.1), size = CGSize(width: 128, height: 128)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? UIGraphicsImageRenderer(size: size).pngData { _ in
            sample.2.setFill()
            UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 28).fill()
            UIImage(systemName: sample.1)?.withTintColor(.white).draw(in: CGRect(x: 30, y: 30, width: 68, height: 68))
        }.write(to: folder.appending(path: "icon.png"))
        let manifest = "{\"action\": {\"default_popup\": \"popup.html\"}, \"options_page\": \"options.html\", \"icons\": {\"128\": \"icon.png\"}, \(sample.3)}"
        return ["id": String(repeating: ["a", "b", "c"][index], count: 32), "name": sample.0, "version": "1.\(index)", "description": "A sample without an engine", "enabled": index < 2, "manifest": manifest, "path": folder.path]
    }
    var extensions: [[String: Any]] { hasExtensions ? entries : [] }
    func openExtensionPage(_ address: String, popup: Bool) -> (any SolenTab)? {
        WebKitTab(address: "data:text/html,<meta name=viewport content='width=device-width'><body style='font:17px system-ui'><h2>Page Darkener</h2><p>A popup of an extension.</p>", isPrivate: false, ui: ui!)
    }
}

@main
final class Demo: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let setup = UISceneConfiguration(name: nil, sessionRole: session.role)
        setup.delegateClass = DemoScene.self
        return setup
    }
}

final class DemoScene: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private let engine = DemoEngine()
    private var browser: SolenBrowser!

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let environment = ProcessInfo.processInfo.environment
        let folder = URL.applicationSupportDirectory.appending(path: "SolenUI")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let shown = environment["PAGE"] ?? "", sites = [("Wikipedia", shown.isEmpty ? "https://en.wikipedia.org/wiki/Blink_(browser_engine)" : shown), ("GitHub", "https://github.com/"), ("MDN Web Docs", "https://developer.mozilla.org/"),
                     ("BBC", "https://www.bbc.com/"), ("OpenStreetMap", "https://www.openstreetmap.org/"), ("Hacker News", "https://news.ycombinator.com/")]
        let pages = sites.map { Page(title: $0.0, address: $0.1) }
        let trips = Page(title: "Trips", address: "")
        var kept = pages + [trips, Page(title: "OpenStreetMap", address: "https://www.openstreetmap.org/#map=6", folder: trips.id)]
        for (name, pages) in [("history", pages), ("bookmarks", kept)] { try? JSONEncoder().encode(pages).write(to: folder.appending(path: name + ".json")) }
        kept = pages.enumerated().map { var page = $1; page.read = $0 > 2; return page }
        try? JSONEncoder().encode(kept).write(to: folder.appending(path: "reading.json"))
        try? JSONEncoder().encode([Page]()).write(to: folder.appending(path: "session.json"))
        try? FileManager.default.removeItem(at: folder.appending(path: "apps.json"))

        browser = SolenBrowser(engine: engine)
        engine.ui = browser
        let window = UIWindow(windowScene: scene)
        window.rootViewController = browser.rootViewController
        window.makeKeyAndVisible()
        self.window = window
        if environment["LANDSCAPE"] == "1" { scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) }

        let model = browser.model, controller = browser.controller
        engine.hasExtensions = ["extensions", "popup", "install", "extensionmenu"].contains(environment["SCENE"])
        switch environment["SCENE"] ?? "start" {
        case "start": browser.start(withAddress: nil)
        case "app":
            // Wikipedia as an app; its links to other websites lead out of it.
            for (name, start, badge) in [("Wikipedia", "https://en.wikipedia.org/wiki/Blink_(browser_engine)", 3), ("MDN", "https://developer.mozilla.org/en-US/", 0)] {
                let scope = URL(string: "/", relativeTo: URL(string: start))!.absoluteString
                guard var app = WebApp(["id": scope, "start": start, "scope": scope, "shortName": name, "display": "standalone", "installable": true, "theme": "#0e3b43", "ground": "#0e3b43"]) else { continue }
                app.badge = badge
                let size = CGSize(width: 180, height: 180)
                model.install(app, UIGraphicsImageRenderer(size: size).image { UIColor.systemTeal.setFill(); $0.fill(CGRect(origin: .zero, size: size)); (name.prefix(1) as NSString).draw(at: CGPoint(x: 62, y: 40), withAttributes: [.font: UIFont.systemFont(ofSize: 90), .foregroundColor: UIColor.white]) })
            }
            browser.start(withAddress: nil)
        case "failure": browser.start(withAddress: nil); after(3) { model.load("https://no-such-site.invalid/", in: model.current!) }
        case "private": browser.start(withAddress: nil); model.open("", isPrivate: true)
        case "edit":
            browser.start(withAddress: nil)
            after(2) { controller.addressBar.beginEditing(); controller.addressBar.type("git") }
        default:
            for site in sites.prefix(3).reversed() { model.open(site.1, always: true) }
        }
        switch environment["SCENE"] {
        case "groups":
            let first = model.makeGroup(), second = model.makeGroup()
            model.change(model.groups[0]) { $0.title = "Reading" }
            model.put(Array(model.tabs.prefix(2)), in: first)
            for site in sites.suffix(2) { model.add(site.1, shown: false) }
            model.put(Array(model.tabs.suffix(2)), in: second)
            after(8) { if environment["LANDSCAPE"] != "1" { controller.showTabs() } }
        case "reading": after(6) { controller.showPanel(.reading) }
        case "tabs":
            // Each page needs to be on screen once to have a picture.
            for (index, tab) in model.tabs.enumerated() { after(Double(index) * 5 + 4) { model.select(tab) } }
            after(20) { controller.showTabs() }
        case "reader": after(6) { controller.toggleReader(model.current!) }
        case "site":
            for (name, value) in [("camera", SolenPermission.allowed), ("notifications", .denied)] { model.setPermission(name, "https://en.wikipedia.org", false, value) }
            after(6) { controller.showSite(model.current!) }
        case "downloads":
            for (number, state) in ["running", "paused", "failed"].enumerated() { browser.downloadDidChange(["id": state, "name": "Archive \(number + 1).zip", "state": state, "received": 31_400_000 * (number + 1), "total": 120_000_000]) }
            after(6) { controller.showPanel(.downloads) }
        case "notices":
            browser.didShowNotification("p1", origin: "https://en.wikipedia.org/", title: "Your watchlist", text: "Three pages that you follow were changed.", persistent: true)
            browser.didShowNotification("n2", origin: "https://www.example.com/", title: "New message", text: "", persistent: false)
        case "menu": after(6) { controller.showPageMenu() }
        case "clear": after(6) { controller.showClearing() }
        case "small": after(6) { model.current!.page!.runScript?("scrollTo(0, 400); let n = 0; const t = setInterval(() => { scrollBy(0, 30); if (++n > 20) clearInterval(t); }, 50)") { _ in } }
        case "bookmarks": after(6) { controller.showPanel(.bookmarks) }
        case "settings": after(6) { controller.showPanel(.settings) }
        case "welcome": after(6) { UserDefaults.standard.removeObject(forKey: "SolenWelcomed"); controller.greet() }
        case "fast": after(6) { controller.showFastMode(first: true) }
        case "adding":
            after(8) { [engine] in
                engine.hasExtensions = true
                model.extensions.refresh()
                if let one = model.extensions.list.first(where: { $0.name == "Page Darkener" }) { model.extensions.setPinned(one, true); controller.showNote(String(format: L("“%@” was added"), one.name)) }
            }
        case "extensions", "popup", "install", "extensionmenu":
            let extensions = model.extensions
            extensions.refresh()
            guard let one = extensions.list.first(where: { $0.name == "Page Darkener" }) else { return }
            extensions.set("badge", "12", one, nil)
            extensions.setPinned(one, true)
            controller.downloaded = environment["SCENE"] == "popup"
            after(6) {
                switch environment["SCENE"] {
                case "popup": extensions.click(one)
                case "extensionmenu": controller.showExtensionMenu()
                case "install": controller.askInstall(Question(title: String(format: L("Add “%@”?"), one.name), accept: L("Add Extension"), image: one.icon, powers: Powers(one.manifest))) { _ in }
                default: controller.showPanel(.extensions)
                }
            }
        default: break
        }
    }

    private func after(_ seconds: Double, _ action: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: action) }
}
